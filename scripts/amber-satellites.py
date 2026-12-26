"""Run on Amber's user bus. Read only satellite counts, never coordinates."""
import ctypes as c
import time

gio = c.CDLL("libgio-2.0.so.0")
ptr, string, integer = c.c_void_p, c.c_char_p, c.c_int


def bind(name, result, *args):
    func = getattr(gio, name)
    func.restype = result
    func.argtypes = args
    return func


bus = bind("g_bus_get_sync", ptr, integer, ptr, ptr)(2, None, None)
if not bus:
    raise SystemExit("No user bus")
call_sync = bind("g_dbus_connection_call_sync", ptr, ptr, string, string,
                 string, string, ptr, ptr, integer, integer, ptr, ptr)
unref = bind("g_variant_unref", None, ptr)
child = bind("g_variant_get_child_value", ptr, ptr, c.c_size_t)
number = bind("g_variant_get_int32", integer, ptr)


def call(method, count=0):
    interface = b"org.freedesktop.Geoclue"
    if method == b"GetSatellite":
        interface += b".Satellite"
    reply = call_sync(bus, b"org.freedesktop.Geoclue.Providers.Hybris",
                      b"/org/freedesktop/Geoclue/Providers/Hybris",
                      interface, method, None, None, 0, 5000, None, None)
    if not reply:
        raise RuntimeError(method)
    values = []
    for i in range(count):
        item = child(reply, i)
        values.append(number(item))
        unref(item)
    unref(reply)
    return values


call(b"AddReference")
try:
    for sample in range(31):
        status, = call(b"GetStatus", 1)
        stamp, used, visible = call(b"GetSatellite", 3)
        print(f"status={status} timestamp={stamp} visible={visible} used={used}", flush=True)
        if sample < 30:
            time.sleep(2)
finally:
    call(b"RemoveReference")
