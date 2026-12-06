#!/usr/bin/python3
import dbus
import json
import os
import time
from pathlib import Path

NAME = "org.gnome.Mutter.DisplayConfig"
PATH = "/org/gnome/Mutter/DisplayConfig"


def desired_virtual_scale() -> float:
    """Read desired UI scale (1.0, 1.25, 1.5, 1.75, 2.0) from stream.conf / config.json."""
    conf_dir = Path(os.environ.get("SHURAIMS_LINK_CONFIG_DIR", Path.home() / ".config" / "shuraims-link"))
    stream_conf = conf_dir / "stream.conf"
    if stream_conf.exists():
        for line in stream_conf.read_text(encoding="utf-8", errors="ignore").splitlines():
            if line.startswith("LINK_SCALE="):
                try:
                    sc = float(line.split("=", 1)[1].strip())
                    if sc > 10.0:
                        sc /= 100.0
                    return max(1.0, min(2.0, sc))
                except ValueError:
                    pass
    cfg_json = conf_dir / "config.json"
    if cfg_json.exists():
        try:
            data = json.loads(cfg_json.read_text(encoding="utf-8"))
            val = data.get("display", {}).get("scale")
            if val is not None:
                sc = float(val)
                if sc > 10.0:
                    sc /= 100.0
                return max(1.0, min(2.0, sc))
        except Exception:
            pass
    return 0.0


def match_supported_scale(mode_tuple, target: float):
    """Return (matched_scale, is_supported) checking Mutter's advertised scales within fractional tolerance."""
    supported = [float(s) for s in mode_tuple[5]] if len(mode_tuple) > 5 and mode_tuple[5] else [1.0]
    best = min(supported, key=lambda s: abs(s - target))
    # Mutter aligns logical integer dimensions (e.g. 2048/1640 = 1.24878 for 1.25); 0.04 rejects 1.0 vs 1.25.
    return best, abs(best - target) <= 0.04, supported


def arrange():
    bus = dbus.SessionBus()
    config = dbus.Interface(bus.get_object(NAME, PATH), NAME)
    serial, monitors, logical, props = config.GetCurrentState()

    if len(logical) != 2 or any(len(l[5]) != 1 for l in logical):
        return

    physical = {str(m[0][0]): m for m in monitors}
    ipad = None
    laptop = None

    for l in logical:
        spec = l[5][0]
        connector = str(spec[0])
        if str(spec[1]) == "MetaVendor" or connector.startswith("Meta-"):
            ipad = l
        else:
            laptop = l

    if ipad is None or laptop is None:
        return

    def mode_for(l):
        connector = str(l[5][0][0])
        return next(m for m in physical[connector][1]
                    if m[-1].get("is-current", False))

    im = mode_for(ipad)
    phys_w = int(im[2] if int(ipad[3]) % 2 else im[1])
    cur_scale = float(ipad[2])

    req_scale = desired_virtual_scale()
    target_scale = cur_scale
    desired_target = req_scale if req_scale > 0.0 else (1.25 if (phys_w >= 2048 and abs(cur_scale - 1.0) < 0.05) else 0.0)
    if desired_target > 0.0:
        best, ok, supported = match_supported_scale(im, desired_target)
        if ok:
            target_scale = best
        else:
            print(
                f"Layout limitation: requested scale {desired_target * 100:.0f}% is not supported by Mutter "
                f"(supported: {[round(s, 3) for s in supported]}); keeping {cur_scale:.2f}x.",
                flush=True,
            )

    logical_w = phys_w
    if int(props.get("layout-mode", 1)) == 1:
        logical_w = round(phys_w / target_scale)

    scale_ok = abs(cur_scale - target_scale) < 0.02
    if (scale_ok and ipad[0] == 0 and ipad[1] == 0
        and laptop[0] == logical_w and laptop[1] == 0
        and laptop[4] and not ipad[4]):
        return

    def entry(l, x, primary, scale_override=None):
        connector = str(l[5][0][0])
        sc = float(scale_override if scale_override is not None else l[2])
        return (
            dbus.Int32(x), dbus.Int32(0),
            dbus.Double(sc), dbus.UInt32(l[3]),
            dbus.Boolean(primary),
            [(connector, str(mode_for(l)[0]),
              dbus.Dictionary({}, signature="sv"))]
        )

    layout = dbus.Array([
        entry(ipad, 0, False, target_scale),
        entry(laptop, logical_w, True, None)
    ], signature="(iiduba(ssa{sv}))")

    options = dbus.Dictionary({}, signature="sv")
    if props.get("supports-changing-layout-mode", False):
        options["layout-mode"] = dbus.UInt32(props.get("layout-mode", 1))

    config.ApplyMonitorsConfig(serial, 0, layout, options)
    config.ApplyMonitorsConfig(serial, 1, layout, options)
    print(f"iPad positioned on the left (phys={phys_w}, scale={target_scale:.2f}).", flush=True)


if __name__ == "__main__":
    while True:
        try:
            arrange()
        except Exception as e:
            print("Layout:", e, flush=True)
        time.sleep(2)
