#!/usr/bin/python3
import dbus
import time

NAME = "org.gnome.Mutter.DisplayConfig"
PATH = "/org/gnome/Mutter/DisplayConfig"

def arrange():
    bus = dbus.SessionBus()
    config = dbus.Interface(bus.get_object(NAME, PATH), NAME)
    serial, monitors, logical, props = config.GetCurrentState()

    # Only change the layout when exactly two displays are active.
    if len(logical) != 2 or any(len(l[5]) != 1 for l in logical):
        return

    physical = {str(m[0][0]): m for m in monitors}
    ipad = None
    laptop = None

    for l in logical:
        spec = l[5][0]
        connector = str(spec[0])
        monitor = physical[connector]

        if str(spec[1]) == "MetaVendor" or connector.startswith("Meta-"):
            ipad = l
        else:
            laptop = l

    if ipad is None or laptop is None:
        return

    def mode(l):
        connector = str(l[5][0][0])
        return next(m for m in physical[connector][1]
                    if m[-1].get("is-current", False))

    im = mode(ipad)
    width = int(im[2] if int(ipad[3]) % 2 else im[1])

    if int(props.get("layout-mode", 1)) == 1:
        width = round(width / float(ipad[2]))

    # Already arranged correctly.
    if (ipad[0] == 0 and ipad[1] == 0
        and laptop[0] == width and laptop[1] == 0
        and laptop[4] and not ipad[4]):
        return

    def entry(l, x, primary):
        connector = str(l[5][0][0])
        return (
            dbus.Int32(x), dbus.Int32(0),
            dbus.Double(l[2]), dbus.UInt32(l[3]),
            dbus.Boolean(primary),
            [(connector, str(mode(l)[0]),
              dbus.Dictionary({}, signature="sv"))]
        )

    layout = dbus.Array([
        entry(ipad, 0, False),
        entry(laptop, width, True)
    ], signature="(iiduba(ssa{sv}))")

    options = dbus.Dictionary({}, signature="sv")
    if props.get("supports-changing-layout-mode", False):
        options["layout-mode"] = dbus.UInt32(props.get("layout-mode", 1))

    config.ApplyMonitorsConfig(serial, 0, layout, options)
    config.ApplyMonitorsConfig(serial, 1, layout, options)
    print("iPad positioned on the left.", flush=True)

while True:
    try:
        arrange()
    except Exception as e:
        print("Layout:", e, flush=True)
    time.sleep(3)
