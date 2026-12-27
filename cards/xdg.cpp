// SPDX-License-Identifier: MIT
// Waydroid HWC only implements closing an individual task on xdg_toplevel.
// QtCompositor 5.6 predates stable xdg-shell. Handle its fullscreen subset
// on the private Android display, leaving buffer and input handling to Qt.
#include <QtCompositor>
#include <QPointer>
#include "xdg-server.h"

namespace {
using Surface = QPointer<QWaylandSurface>;

Surface *surfaceOf(wl_resource *r) {
    return static_cast<Surface *>(wl_resource_get_user_data(r));
}

void release(wl_resource *r) {
    auto s = surfaceOf(r);
    if (*s && (*s)->property("xdg").value<void *>() == r)
        (*s)->setProperty("xdg",QVariant());
    delete s;
}

void destroy(wl_client *, wl_resource *r) { wl_resource_destroy(r); }
void ignore(wl_client *, wl_resource *) {}
void serial(wl_client *, wl_resource *, uint32_t) {}

void toplevel(wl_client *c, wl_resource *r, uint32_t id) {
    auto s = *surfaceOf(r);
    if (!s || s->property("xdg").isValid()) {
        wl_resource_post_error(r,XDG_SURFACE_ERROR_ALREADY_CONSTRUCTED,"Invalid Waydroid role");
        return;
    }
    static const struct xdg_toplevel_interface ops = [] {
        struct xdg_toplevel_interface f = {};
        f.destroy = destroy;
        f.set_title = [](wl_client *,wl_resource *t,const char *title) {
            if (auto s = *surfaceOf(t)) s->setProperty("androidTitle",QString::fromUtf8(title));
        };
        f.set_app_id = [](wl_client *,wl_resource *t,const char *name) {
            if (auto s = *surfaceOf(t)) {
                QString app = QString::fromUtf8(name);
                if (app.startsWith("waydroid.")) s->setProperty("androidPackage",app.mid(9));
            }
        };
        f.set_maximized = f.unset_maximized = f.set_minimized = ignore;
        return f;
    }();
    auto t = wl_resource_create(c,&xdg_toplevel_interface,1,id);
    if (!t) return wl_client_post_no_memory(c);
    wl_resource_set_implementation(t,&ops,new Surface(s),release);
    s->setProperty("xdg",QVariant::fromValue(static_cast<void *>(t)));
    s->compositor()->createView(s);
    QObject::connect(s.data(),&QWaylandSurface::configure,s.data(),&QWaylandSurface::setMapped);
    wl_array states;
    wl_array_init(&states);
    xdg_toplevel_send_configure(t,0,0,&states);
    xdg_surface_send_configure(r,wl_display_next_serial(s->compositor()->waylandDisplay()));
}

void getSurface(wl_client *c, wl_resource *, uint32_t id, wl_resource *surface) {
    static const struct xdg_surface_interface ops = {
        destroy, toplevel, nullptr,
        [](wl_client *,wl_resource *,int32_t,int32_t,int32_t,int32_t) {}, serial
    };
    auto r = wl_resource_create(c,&xdg_surface_interface,1,id);
    if (!r) return wl_client_post_no_memory(c);
    wl_resource_set_implementation(r,&ops,new Surface(QWaylandSurface::fromResource(surface)),release);
}
}

void enableAndroidShell(wl_display *display) {
    wl_global_create(display,&xdg_wm_base_interface,1,nullptr,
        [](wl_client *c,void *,uint32_t,uint32_t id) {
            static const struct xdg_wm_base_interface ops = {destroy,nullptr,getSurface,serial};
            auto r = wl_resource_create(c,&xdg_wm_base_interface,1,id);
            if (!r) return wl_client_post_no_memory(c);
            wl_resource_set_implementation(r,&ops,nullptr,nullptr);
        });
}

void closeAndroidTask(QWaylandSurface *s) {
    if (!s) return;
    auto t = static_cast<wl_resource *>(s->property("xdg").value<void *>());
    if (t) {
        xdg_toplevel_send_close(t);
        wl_client_flush(wl_resource_get_client(t));
    }
}
