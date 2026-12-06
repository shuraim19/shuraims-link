"""Linux Wayland Input Controller via GNOME Mutter RemoteDesktop D-Bus (Module 5 & Gamepad)."""

import threading
import time
from typing import Any, Dict, List, Optional

# Evdev button codes used by Mutter RemoteDesktop NotifyPointerButton
BTN_LEFT = 272
BTN_RIGHT = 273
BTN_MIDDLE = 274

# Common X11 Keysyms for Mutter NotifyKeyboardKeysym
KEYSYMS: Dict[str, int] = {
    "backspace": 0xFF08,
    "tab": 0xFF09,
    "return": 0xFF0D,
    "enter": 0xFF0D,
    "escape": 0xFF1B,
    "esc": 0xFF1B,
    "delete": 0xFFFF,
    "home": 0xFF50,
    "left": 0xFF51,
    "up": 0xFF52,
    "right": 0xFF53,
    "down": 0xFF54,
    "pageup": 0xFF55,
    "pagedown": 0xFF56,
    "end": 0xFF57,
    "space": 0x0020,
    "ctrl": 0xFFE3,
    "control": 0xFFE3,
    "shift": 0xFFE1,
    "alt": 0xFFE9,
    "super": 0xFFEB,
    "meta": 0xFFEB,
    "f1": 0xFFBE,
    "f2": 0xFFBF,
    "f3": 0xFFC0,
    "f4": 0xFFC1,
    "f5": 0xFFC2,
    "f6": 0xFFC3,
    "f7": 0xFFC4,
    "f8": 0xFFC5,
    "f9": 0xFFC6,
    "f10": 0xFFC7,
    "f11": 0xFFC8,
    "f12": 0xFFC9,
}


class InputController:
    """Thread-safe Mutter RemoteDesktop input injector (pointer, scroll, keyboard)."""

    def __init__(self, logger: Any) -> None:
        self._logger = logger
        self._lock = threading.Lock()
        self._rd = None
        self._bus = None

    def _ensure_session(self) -> Any:
        if self._rd is not None:
            return self._rd
        import dbus
        if self._bus is None:
            self._bus = dbus.SessionBus()
        r = "org.gnome.Mutter.RemoteDesktop"
        rm = dbus.Interface(self._bus.get_object(r, "/org/gnome/Mutter/RemoteDesktop"), r)
        rp = rm.CreateSession()
        robj = self._bus.get_object(r, rp)
        rd = dbus.Interface(robj, r + ".Session")
        rd.Start()
        self._rd = rd
        self._logger.info("Mutter RemoteDesktop input session started")
        return self._rd

    def close(self) -> None:
        with self._lock:
            if self._rd is not None:
                try:
                    self._rd.Stop()
                except Exception:
                    pass
                self._rd = None

    def _call(self, fn_name: str, *args: Any) -> Dict[str, Any]:
        import dbus
        with self._lock:
            for attempt in range(2):
                try:
                    rd = self._ensure_session()
                    getattr(rd, fn_name)(*args)
                    return {"ok": True}
                except dbus.DBusException as e:
                    self._rd = None
                    if attempt == 1:
                        return {"ok": False, "error": str(e)}
                except Exception as e:
                    return {"ok": False, "error": str(e)}
        return {"ok": False, "error": "Input injection failed"}

    def move_relative(self, dx: float, dy: float) -> Dict[str, Any]:
        import dbus
        dx = max(-2000.0, min(2000.0, float(dx)))
        dy = max(-2000.0, min(2000.0, float(dy)))
        return self._call("NotifyPointerMotionRelative", dbus.Double(dx), dbus.Double(dy))

    def click(self, button: str = "left", action: str = "click") -> Dict[str, Any]:
        import dbus
        code = {"left": BTN_LEFT, "right": BTN_RIGHT, "middle": BTN_MIDDLE}.get(button, BTN_LEFT)
        if action == "down":
            return self._call("NotifyPointerButton", dbus.Int32(code), dbus.Boolean(True))
        if action == "up":
            return self._call("NotifyPointerButton", dbus.Int32(code), dbus.Boolean(False))
        r1 = self._call("NotifyPointerButton", dbus.Int32(code), dbus.Boolean(True))
        if not r1.get("ok"):
            return r1
        time.sleep(0.015)
        return self._call("NotifyPointerButton", dbus.Int32(code), dbus.Boolean(False))

    def scroll(self, dx: float, dy: float) -> Dict[str, Any]:
        import dbus
        dx = max(-500.0, min(500.0, float(dx)))
        dy = max(-500.0, min(500.0, float(dy)))
        return self._call("NotifyPointerAxis", dbus.Double(dx), dbus.Double(dy), dbus.UInt32(0))

    def send_text(self, text: str) -> Dict[str, Any]:
        import dbus
        if not isinstance(text, str) or len(text) > 512:
            return {"ok": False, "error": "Invalid text payload"}
        for ch in text:
            if ch == "\n":
                keysym = KEYSYMS["return"]
            elif ch == "\t":
                keysym = KEYSYMS["tab"]
            else:
                cp = ord(ch)
                keysym = cp if 0x20 <= cp <= 0x7E else (0x01000000 | cp)
            res = self._call("NotifyKeyboardKeysym", dbus.UInt32(keysym), dbus.Boolean(True))
            if not res.get("ok"):
                return res
            self._call("NotifyKeyboardKeysym", dbus.UInt32(keysym), dbus.Boolean(False))
        return {"ok": True}

    def send_key(self, key: str, state: Optional[bool] = None) -> Dict[str, Any]:
        import dbus
        k = key.strip().lower()
        if k in KEYSYMS:
            ks = KEYSYMS[k]
        elif len(k) == 1:
            ks = ord(k)
        else:
            return {"ok": False, "error": f"Unknown key: {key}"}
        if state is None:
            res = self._call("NotifyKeyboardKeysym", dbus.UInt32(ks), dbus.Boolean(True))
            if not res.get("ok"):
                return res
            return self._call("NotifyKeyboardKeysym", dbus.UInt32(ks), dbus.Boolean(False))
        return self._call("NotifyKeyboardKeysym", dbus.UInt32(ks), dbus.Boolean(bool(state)))

    def send_combo(self, keys: List[str]) -> Dict[str, Any]:
        import dbus
        syms: List[int] = []
        for raw in keys:
            k = raw.strip().lower()
            if k in KEYSYMS:
                syms.append(KEYSYMS[k])
            elif len(k) == 1:
                syms.append(ord(k))
            else:
                return {"ok": False, "error": f"Unknown key in combo: {raw}"}
        if not syms:
            return {"ok": False, "error": "Empty combo"}
        for ks in syms:
            res = self._call("NotifyKeyboardKeysym", dbus.UInt32(ks), dbus.Boolean(True))
            if not res.get("ok"):
                return res
        time.sleep(0.02)
        for ks in reversed(syms):
            self._call("NotifyKeyboardKeysym", dbus.UInt32(ks), dbus.Boolean(False))
        return {"ok": True}
