"""Programmable Control Deck (Module 3): authenticated, restricted non-root actions."""

import os
import shlex
import shutil
import subprocess
import time
from pathlib import Path
from typing import Any, Dict, List, Optional

from .config import CONFIG_DIR, DEFAULT_SHARED_DIR, load_json, save_json

DECK_FILE = CONFIG_DIR / "deck.json"


def default_deck_buttons() -> List[Dict[str, Any]]:
    """Return sensible default programmable Control Deck buttons."""
    return [
        {"id": "term", "label": "Terminal", "icon": "terminal", "category": "System", "action": "open_terminal", "args": {}, "confirm": False},
        {"id": "code", "label": "VS Code", "icon": "code", "category": "Apps", "action": "launch_app", "args": {"app": "code"}, "confirm": False},
        {"id": "browser", "label": "Chrome", "icon": "globe", "category": "Apps", "action": "launch_app", "args": {"app": "google-chrome"}, "confirm": False},
        {"id": "files", "label": "Shared Dir", "icon": "folder", "category": "Apps", "action": "open_path", "args": {"path": str(DEFAULT_SHARED_DIR)}, "confirm": False},
        {"id": "git_st", "label": "Git Status", "icon": "git", "category": "Dev", "action": "git_status", "args": {"repo": str(Path.home() / "Projects" / "shuraims-link")}, "confirm": False},
        {"id": "git_pull", "label": "Git Pull", "icon": "download", "category": "Dev", "action": "git_pull", "args": {"repo": str(Path.home() / "Projects" / "shuraims-link")}, "confirm": True},
        {"id": "git_push", "label": "Git Push", "icon": "upload", "category": "Dev", "action": "git_push", "args": {"repo": str(Path.home() / "Projects" / "shuraims-link")}, "confirm": True},
        {"id": "shot", "label": "Screenshot", "icon": "camera", "category": "System", "action": "screenshot", "args": {}, "confirm": False},
        {"id": "vol_down", "label": "Vol -", "icon": "vol_down", "category": "Media", "action": "volume_delta", "args": {"delta": -5}, "confirm": False},
        {"id": "vol_up", "label": "Vol +", "icon": "vol_up", "category": "Media", "action": "volume_delta", "args": {"delta": 5}, "confirm": False},
        {"id": "vol_mute", "label": "Mute", "icon": "mute", "category": "Media", "action": "volume_mute", "args": {}, "confirm": False},
        {"id": "bright_down", "label": "Bright -", "icon": "dim", "category": "System", "action": "brightness_delta", "args": {"delta": -10}, "confirm": False},
        {"id": "bright_up", "label": "Bright +", "icon": "bright", "category": "System", "action": "brightness_delta", "args": {"delta": 10}, "confirm": False},
        {"id": "media_pp", "label": "Play/Pause", "icon": "play", "category": "Media", "action": "media_cmd", "args": {"cmd": "PlayPause"}, "confirm": False},
        {"id": "media_next", "label": "Next Track", "icon": "next", "category": "Media", "action": "media_cmd", "args": {"cmd": "Next"}, "confirm": False},
        {"id": "lock", "label": "Lock Screen", "icon": "lock", "category": "Power", "action": "lock_screen", "args": {}, "confirm": True},
        {"id": "reboot", "label": "Restart", "icon": "reboot", "category": "Power", "action": "system_reboot", "args": {}, "confirm": True},
        {"id": "shutdown", "label": "Shut Down", "icon": "power", "category": "Power", "action": "system_shutdown", "args": {}, "confirm": True},
    ]


ALLOWED_LAUNCH_APPS = {
    "code": ["code"],
    "google-chrome": ["google-chrome"],
    "firefox": ["firefox"],
    "nautilus": ["nautilus"],
    "gnome-terminal": ["gnome-terminal"],
    "gnome-system-monitor": ["gnome-system-monitor"],
    "gnome-control-center": ["gnome-control-center"],
}

# Explicit allowlist for custom approved commands (no raw arbitrary shell strings without registration)
ALLOWED_CUSTOM_PREFIXES = (
    "python3 ",
    "pytest",
    "npm run ",
    "make",
    "git status",
    "ls ",
    "uname",
    "uptime",
)


class ControlDeck:
    """Manages programmable deck buttons and restricted non-root execution."""

    def __init__(self, logger: Any) -> None:
        self._logger = logger

    def get_buttons(self) -> List[Dict[str, Any]]:
        data = load_json(DECK_FILE, None)
        if isinstance(data, list) and data:
            return data
        defaults = default_deck_buttons()
        save_json(DECK_FILE, defaults, mode=0o600)
        return defaults

    def save_buttons(self, buttons: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
        cleaned: List[Dict[str, Any]] = []
        for idx, b in enumerate(buttons):
            if not isinstance(b, dict):
                continue
            bid = str(b.get("id") or f"btn_{idx}").strip()[:40]
            label = str(b.get("label") or "Button").strip()[:40]
            icon = str(b.get("icon") or "bolt").strip()[:24]
            cat = str(b.get("category") or "Custom").strip()[:24]
            action = str(b.get("action") or "").strip()
            args = b.get("args") if isinstance(b.get("args"), dict) else {}
            confirm = bool(b.get("confirm", action in ("git_pull", "git_push", "lock_screen", "system_reboot", "system_shutdown", "approved_cmd")))
            cleaned.append({
                "id": bid,
                "label": label,
                "icon": icon,
                "category": cat,
                "action": action,
                "args": args,
                "confirm": confirm,
            })
        save_json(DECK_FILE, cleaned, mode=0o600)
        return cleaned

    def execute_button(self, button_id: str, confirmed: bool = False) -> Dict[str, Any]:
        buttons = self.get_buttons()
        btn = next((b for b in buttons if b["id"] == button_id), None)
        if not btn:
            return {"ok": False, "error": f"Unknown button id: {button_id}"}
        if btn.get("confirm") and not confirmed:
            return {
                "ok": False,
                "needs_confirmation": True,
                "button_id": button_id,
                "label": btn["label"],
                "message": f"Confirm action '{btn['label']}'?",
            }
        return self.execute_action(btn["action"], btn.get("args", {}), confirmed=confirmed)

    def execute_action(self, action: str, args: Dict[str, Any], confirmed: bool = False) -> Dict[str, Any]:
        self._logger.info("ControlDeck action=%s confirmed=%s", action, confirmed)

        if action == "open_terminal":
            cwd = str(args.get("cwd") or Path.home())
            if not Path(cwd).is_dir():
                cwd = str(Path.home())
            term = shutil.which("gnome-terminal") or shutil.which("x-terminal-emulator")
            if not term:
                return {"ok": False, "error": "No terminal emulator found"}
            subprocess.Popen([term, f"--working-directory={cwd}"], start_new_session=True)
            return {"ok": True, "output": f"Opened terminal in {cwd}"}

        if action == "launch_app":
            app = str(args.get("app", "")).strip()
            if app not in ALLOWED_LAUNCH_APPS:
                return {"ok": False, "error": f"App '{app}' is not in the approved launcher list"}
            cmd = ALLOWED_LAUNCH_APPS[app]
            exe = shutil.which(cmd[0])
            if not exe:
                return {"ok": False, "error": f"Application '{cmd[0]}' is not installed"}
            subprocess.Popen([exe] + cmd[1:], start_new_session=True)
            return {"ok": True, "output": f"Launched {app}"}

        if action == "open_path":
            raw_path = str(args.get("path") or DEFAULT_SHARED_DIR)
            resolved = Path(raw_path).expanduser().resolve()
            home_resolved = Path.home().resolve()
            if home_resolved not in resolved.parents and resolved != home_resolved:
                return {"ok": False, "error": "Path must be inside home directory"}
            subprocess.Popen(["xdg-open", str(resolved)], start_new_session=True)
            return {"ok": True, "output": f"Opened {resolved}"}

        if action in ("git_status", "git_pull", "git_push"):
            if action in ("git_pull", "git_push") and not confirmed:
                return {"ok": False, "needs_confirmation": True, "message": f"Confirm {action}?"}
            repo = Path(str(args.get("repo") or Path.home() / "Projects" / "shuraims-link")).expanduser().resolve()
            if not (repo / ".git").exists():
                return {"ok": False, "error": f"Not a git repository: {repo}"}
            sub = {"git_status": ["status", "-sb"], "git_pull": ["pull"], "git_push": ["push"]}[action]
            res = subprocess.run(["git", "-C", str(repo)] + sub, capture_output=True, text=True, timeout=20, check=False)
            return {"ok": res.returncode == 0, "returncode": res.returncode, "output": (res.stdout + res.stderr).strip()}

        if action == "screenshot":
            out_dir = DEFAULT_SHARED_DIR / "Screenshots"
            out_dir.mkdir(parents=True, exist_ok=True)
            out_file = out_dir / f"screen_{int(time.time())}.png"
            try:
                import dbus
                bus = dbus.SessionBus()
                sc = dbus.Interface(
                    bus.get_object("org.gnome.Shell.Screenshot", "/org/gnome/Shell/Screenshot"),
                    "org.gnome.Shell.Screenshot",
                )
                success, filename = sc.Screenshot(False, False, str(out_file))
                if success:
                    return {"ok": True, "output": f"Saved {filename}", "path": str(filename)}
            except Exception as e:
                if shutil.which("gnome-screenshot"):
                    res = subprocess.run(["gnome-screenshot", "-f", str(out_file)], capture_output=True, text=True, timeout=10, check=False)
                    if res.returncode == 0:
                        return {"ok": True, "output": f"Saved {out_file}", "path": str(out_file)}
                return {"ok": False, "error": f"Screenshot failed: {e}"}
            return {"ok": False, "error": "Screenshot returned false"}

        if action == "volume_delta":
            delta = int(args.get("delta", 5))
            sign = f"+{delta}%" if delta >= 0 else f"{delta}%"
            res = subprocess.run(["pactl", "set-sink-volume", "@DEFAULT_SINK@", sign], capture_output=True, text=True, timeout=3, check=False)
            return {"ok": res.returncode == 0, "output": f"Volume {sign}", "error": res.stderr.strip()}

        if action == "volume_mute":
            res = subprocess.run(["pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"], capture_output=True, text=True, timeout=3, check=False)
            return {"ok": res.returncode == 0, "output": "Toggled mute", "error": res.stderr.strip()}

        if action == "brightness_delta":
            delta = int(args.get("delta", 10))
            try:
                import dbus
                bus = dbus.SessionBus()
                obj = bus.get_object("org.gnome.SettingsDaemon.Power", "/org/gnome/SettingsDaemon/Power")
                props = dbus.Interface(obj, "org.freedesktop.DBus.Properties")
                cur = int(props.Get("org.gnome.SettingsDaemon.Power.Screen", "Brightness"))
                nxt = max(5, min(100, cur + delta))
                props.Set("org.gnome.SettingsDaemon.Power.Screen", "Brightness", dbus.Int32(nxt))
                return {"ok": True, "output": f"Brightness {nxt}%", "brightness": nxt}
            except Exception as e:
                return {"ok": False, "error": f"Brightness control unavailable: {e}"}

        if action == "media_cmd":
            cmd = str(args.get("cmd", "PlayPause"))
            if cmd not in ("PlayPause", "Play", "Pause", "Next", "Previous", "Stop"):
                return {"ok": False, "error": "Invalid MPRIS command"}
            return self._mpris_call(cmd)

        if action == "lock_screen":
            if not confirmed:
                return {"ok": False, "needs_confirmation": True, "message": "Confirm lock screen?"}
            try:
                import dbus
                bus = dbus.SessionBus()
                ss = dbus.Interface(bus.get_object("org.gnome.ScreenSaver", "/org/gnome/ScreenSaver"), "org.gnome.ScreenSaver")
                ss.Lock()
                return {"ok": True, "output": "Screen locked"}
            except Exception:
                res = subprocess.run(["loginctl", "lock-session"], capture_output=True, text=True, timeout=5, check=False)
                return {"ok": res.returncode == 0, "output": "Screen locked" if res.returncode == 0 else res.stderr.strip()}

        if action in ("system_reboot", "system_shutdown"):
            if not confirmed:
                return {"ok": False, "needs_confirmation": True, "message": f"Explicit confirmation required for {action}"}
            sub = "reboot" if action == "system_reboot" else "poweroff"
            res = subprocess.run(["systemctl", sub], capture_output=True, text=True, timeout=5, check=False)
            return {"ok": res.returncode == 0, "output": f"Initiated {sub}" if res.returncode == 0 else res.stderr.strip()}

        if action == "approved_cmd":
            if not confirmed:
                return {"ok": False, "needs_confirmation": True, "message": "Confirm running approved command?"}
            raw_cmd = str(args.get("command", "")).strip()
            if not raw_cmd or any(bad in raw_cmd for bad in (";", "&&", "||", "|", "`", "$(", ">", "<")):
                return {"ok": False, "error": "Shell metacharacters are not allowed in Control Deck commands"}
            if not any(raw_cmd == p.strip() or raw_cmd.startswith(p) for p in ALLOWED_CUSTOM_PREFIXES):
                return {"ok": False, "error": "Command prefix is not in the approved non-root allowlist"}
            cwd = str(args.get("cwd") or Path.home())
            argv = shlex.split(raw_cmd)
            res = subprocess.run(argv, cwd=cwd, capture_output=True, text=True, timeout=15, check=False)
            return {"ok": res.returncode == 0, "returncode": res.returncode, "output": (res.stdout + res.stderr).strip()[:4000]}

        return {"ok": False, "error": f"Unsupported action: {action}"}

    @staticmethod
    def _mpris_call(method_name: str) -> Dict[str, Any]:
        try:
            import dbus
            bus = dbus.SessionBus()
            players = [n for n in bus.list_names() if n.startswith("org.mpris.MediaPlayer2.")]
            if not players:
                return {"ok": False, "error": "No active MPRIS2 media player running"}
            player = dbus.Interface(bus.get_object(players[0], "/org/mpris/MediaPlayer2"), "org.mpris.MediaPlayer2.Player")
            getattr(player, method_name)()
            return {"ok": True, "output": f"{method_name} sent to {players[0].split('.')[-1]}"}
        except Exception as e:
            return {"ok": False, "error": str(e)}
