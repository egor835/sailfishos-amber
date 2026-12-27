// SPDX-License-Identifier: MIT
#include <QtQuick>
#include <QtDBus>
#include <QtCompositor>
Q_DECLARE_OPAQUE_POINTER(QQuickCloseEvent*)
void enableAndroidShell(wl_display *);
void closeAndroidTask(QWaylandSurface *);

static const QString service = "org.amber.Cards";
static const QString wd = "/usr/bin/waydroid";
static const QString data = QDir::homePath() + "/.local/share/";

class Installer : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool russian READ russian CONSTANT)
    QString path;
    QProcess process;
public:
    bool russian() const { return QLocale::system().language() == QLocale::Russian; }
    QString failure() const {
        return russian() ? QStringLiteral("Ошибка установки") : QStringLiteral("Installation failed");
    }
    Installer(const QString &file) : path(file) {
        using Finished = void(QProcess::*)(int,QProcess::ExitStatus);
        connect(&process,static_cast<Finished>(&QProcess::finished),this,[this](int code,QProcess::ExitStatus status) {
            const auto error = QString::fromUtf8(process.readAllStandardError()).trimmed();
            if (status == QProcess::NormalExit && !code)
                emit done(russian() ? QStringLiteral("Приложение установлено") : QStringLiteral("App installed"));
            else
                emit done(error.isEmpty() ? failure() : error.section('\n',-1));
        });
        connect(&process,static_cast<void(QProcess::*)(QProcess::ProcessError)>(&QProcess::error),
                this,[this] { emit done(failure()); });
    }
    Q_INVOKABLE void install() {
        process.start(QDir::homePath()+"/.local/bin/amber-apps", {"install",path});
    }
signals:
    void done(const QString &result);
};

class Cover : public QQuickPaintedItem {
    QImage icon;
    QString label;
public:
    Cover(QQuickWindow *window, const QString &pkg) : QQuickPaintedItem(window->contentItem()) {
        setSize(window->size());
        icon.load(data + "waydroid/data/icons/" + pkg + ".png");
        label = window->title();
    }
    void paint(QPainter *p) override {
        p->fillRect(boundingRect(), QColor("#192d40"));
        int side = width() / 3;
        p->drawImage(QRectF(side, height()/2-side*.7, side, side), icon);
        QFont font;
        font.setPixelSize(width()/11);
        p->setFont(font);
        p->setPen(Qt::white);
        p->drawText(QRectF(0,height()/2+side*.4,width(),side), Qt::AlignHCenter,
                    QFontMetrics(font).elidedText(label,Qt::ElideRight,width()*.94));
    }
};

// Waydroid's single-window mode keeps a separate wl_surface per Android
// task. Keyboard focus on that surface brings the task back to the front.
class Cards : public QObject, public QWaylandQuickCompositor {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.amber.Cards")
    QMap<QString,QQuickWindow*> windows;
    QMap<QString,QPointer<QWaylandSurfaceItem>> views;
    QQuickWindow output;
    QPointer<QWaylandSurface> syncing;
    QProcess session, command;
    QTimer boot;
    QString selected, running;
    bool ready = false;
    int tries = 0;

    // Qt 5.6 replaces (and deletes) a surface's QSGTexture on output sync.
    // A different window's scene graph can still hold the previous texture.
    // Route the QuickSurface sync connection to just the card being drawn.
    void leaveOutput(QWaylandSurface *s) {
        QWaylandSurfaceLeaveEvent leave(primaryOutput());
        QCoreApplication::sendEvent(s,&leave);
    }
    void syncCard(QWaylandSurfaceItem *view) {
        auto s = view ? view->surface() : nullptr;
        if (syncing != s) {
            if (syncing) leaveOutput(syncing);
            syncing = s;
            if (s) {
                QWaylandSurfaceEnterEvent enter(primaryOutput());
                QCoreApplication::sendEvent(s,&enter);
                view->update();
            }
        }
        emit output.beforeSynchronizing();
    }

    void attach(const QString &pkg) {
        auto display = views.value(pkg);
        auto w = windows.value(pkg);
        if (!display || !w) return;
        display->setParentItem(w->contentItem());
        display->setSize(w->size());
        display->setZ(1);
        display->setTouchEventsEnabled(true);
        bool active = w->isActive() && selected == pkg;
        if (active) display->takeFocus();
        display->setVisible(active);
        w->update();
    }
    void select(const QString &pkg) {
        selected = pkg;
        if (views.value(pkg)) {
            attach(pkg);
            return;
        }
        if (ready && running != pkg && command.state() == QProcess::NotRunning) {
            running = pkg;
            qInfo() << "Opening" << pkg;
            command.start(wd, {"app","launch",pkg});
        }
    }
    void surfaceCreated(QWaylandSurface *s) override {
        // Qt has already connected this surface to the shared hidden output.
        leaveOutput(s);
        connect(s,&QWaylandSurface::surfaceDestroyed,this,[this,s] {
            if (syncing == s) {
                leaveOutput(s);
                syncing.clear();
            }
            auto input = defaultInputDevice();
            if (input->keyboardFocus() == s) input->setKeyboardFocus(nullptr);
            for (auto v : s->views()) {
                auto item = static_cast<QWaylandSurfaceItem *>(v);
                if (input->mouseFocus() == v) input->setMouseFocus(nullptr,QPointF());
                item->setParentItem(nullptr);
                item->deleteLater();
            }
            for (auto &view : views)
                if (view && view->surface() == s) view.clear();
        });
        connect(s,&QWaylandSurface::redraw,this,[this] {
            if (auto w = windows.value(selected)) w->update();
        });
        connect(s, &QWaylandSurface::mapped, this, [this,s] {
            if (s->views().isEmpty() || s->size().width() < 2) return;
            QString pkg = s->property("androidPackage").toString();
            if (!windows.contains(pkg)) pkg = running.isEmpty() ? selected : running;
            if (pkg.isEmpty()) return;
            auto display = static_cast<QWaylandSurfaceItem*>(s->views().first());
            if (views.value(pkg) && views.value(pkg) != display)
                views.value(pkg)->setParentItem(nullptr);
            views[pkg] = display;
            qInfo() << "Android surface" << s->size() << s->property("androidPackage") << pkg;
            if (running == pkg) running.clear();
            attach(pkg);
            if (selected != pkg && !selected.isEmpty()) select(selected);
        });
        connect(s,&QWaylandSurface::unmapped,this,[this,s] {
            for (auto &view : views)
                if (view && view->surface() == s) {
                    view->setParentItem(nullptr);
                    view.clear();
                }
        });
    }
public:
    Cards(const QByteArray &socket) :
        QWaylandQuickCompositor(socket.constData(), DefaultExtensions | SubSurfaceExtension) {
        output.resize(QGuiApplication::primaryScreen()->size());
        createOutput(&output,"Amber","Android");
        setOutputGeometry(QRect(QPoint(),output.size()));
        enableAndroidShell(waylandDisplay());
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("WAYLAND_DISPLAY",socket);
        session.setProcessEnvironment(env);
        session.setProcessChannelMode(QProcess::ForwardedChannels);
        using Finished = void(QProcess::*)(int,QProcess::ExitStatus);
        connect(&session,static_cast<Finished>(&QProcess::finished),this,[] { qApp->quit(); });
        connect(&command,static_cast<Finished>(&QProcess::finished),this,[this] {
            if (!ready) {
                if (command.readAllStandardOutput().trimmed() != "1") {
                    if (++tries > 70) qApp->quit();
                    else boot.start(1000);
                    return;
                }
                ready = true;
                QProcess::startDetached(QDir::homePath() + "/.local/bin/amber-apps", {"sync"});
            }
            if (!selected.isEmpty()) select(selected);
        });
        boot.setSingleShot(true);
        connect(&boot,&QTimer::timeout,this,[this] {
            command.start(wd,{"prop","get","sys.boot_completed"});
        });
        session.start(wd,{"session","start"});
        boot.start(2000);
    }
    ~Cards() {
        for (auto &view : views) if (view) view->setParentItem(nullptr);
        if (session.state() == QProcess::Running) {
            session.terminate();
            session.waitForFinished(6000);
        }
        qDeleteAll(windows);
    }
public slots:
    // Lipstick passes X-Maemo-Fixed-Args as a single string array.
    void Launch(const QStringList &args) {
        if (args.size() != 1) return;
        const QString pkg = args.first();
        if (!QRegularExpression("^[a-zA-Z][a-zA-Z0-9_]*(\\.[a-zA-Z0-9_]+)+$").match(pkg).hasMatch()) return;
        QFile desktop(data + "applications/amber-android-" + pkg + ".desktop");
        if (!desktop.open(QIODevice::ReadOnly)) return;
        const auto lines = QString::fromUtf8(desktop.readAll()).split('\n');
        if (!lines.contains("X-Amber-Waydroid=true")) return;
        for (const auto &line : lines) {
            if (!line.startsWith("Name=")) continue;
            QString label = line.mid(5);
            const QString suffix = QString::fromUtf8(" · Android");
            if (label.endsWith(suffix)) label.chop(suffix.size());
            Open(pkg, label);
            return;
        }
    }
    void Close(const QString &pkg) {
        if (auto w = windows.value(pkg)) w->close();
    }
private:
    void Open(const QString &pkg, const QString &label) {
        auto &w = windows[pkg];
        if (!w) {
            w = new QQuickWindow;
            w->resize(output.size());
            w->setTitle(label);
            new Cover(w,pkg);
            // Qt 5.6 imports Android buffers on the output's sync signal.
            // The real GL context belongs to the currently rendering card.
            connect(w,&QQuickWindow::beforeSynchronizing,this,[this,w,pkg] {
                if (windows.value(pkg) == w && selected == pkg) syncCard(views.value(pkg));
            },Qt::DirectConnection);
            connect(w,&QQuickWindow::afterRendering,this,[this] {
                sendFrameCallbacks(surfaces());
            },Qt::QueuedConnection);
            connect(w,&QWindow::activeChanged,this,[this,pkg,w] {
                if (w->isActive()) select(pkg);
                else if (views.value(pkg)) views.value(pkg)->setVisible(false);
            });
            connect(w,&QQuickWindow::closing,this,[this,pkg,w] {
                if (auto view = views.take(pkg)) {
                    view->setParentItem(nullptr);
                    closeAndroidTask(view->surface());
                }
                windows.remove(pkg);
                if (selected == pkg) selected.clear();
                if (running == pkg) running.clear();
                w->deleteLater();
            });
        }
        w->showFullScreen();
        select(pkg);
        // Lipstick may defer activation while the launcher is visible.
        // Restore the Android task even before activeChanged arrives.
        if (!w->isActive() && views.value(pkg)) views.value(pkg)->takeFocus();
        w->raise();
        w->requestActivate();
    }
};

int main(int argc, char **argv) {
    qputenv("QSG_RENDER_LOOP","basic");
    QCoreApplication::setAttribute(Qt::AA_ShareOpenGLContexts);
    QGuiApplication app(argc,argv);
    if (argc == 3 && app.arguments()[1] == "--install") {
        QString path = app.arguments()[2];
        if (path.startsWith("file:")) path = QUrl(path).toLocalFile();
        Installer installer(path);
        QQuickView view;
        view.setResizeMode(QQuickView::SizeRootObjectToView);
        view.rootContext()->setContextProperty("installer",&installer);
        view.rootContext()->setContextProperty("apkName",QFileInfo(path).fileName());
        QObject::connect(view.engine(),&QQmlEngine::quit,&app,&QCoreApplication::quit);
        view.setSource(QUrl::fromLocalFile(data+"amber-cards/Install.qml"));
        if (view.status() == QQuickView::Error) return 1;
        view.showFullScreen();
        return app.exec();
    }
    if (argc != 1) return 2;
    app.setQuitOnLastWindowClosed(false);
    auto bus = QDBusConnection::sessionBus();
    if (!bus.registerService(service)) return 1;
    if (bus.interface()->isServiceRegistered("id.waydro.Session")) {
        qWarning() << "Waydroid session already running";
        return 1;
    }
    QDir runtime(QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation));
    for (int i=1;i<1000;i++) {
        auto name = QByteArray("../../display/wayland-") + QByteArray::number(i);
        if (runtime.exists(name)) continue;
        Cards cards(name);
        bus.registerObject("/", &cards, QDBusConnection::ExportAllSlots);
        return app.exec();
    }
    return 1;
}
#include "main.moc"
