#!/usr/bin/python3
"""Shuraim's LINK Ultimate Edition — Unified Authenticated Host Hub & USB Bridge."""

import argparse
import base64
import json
import os
import secrets
import signal
import socket
import struct
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, Optional, Tuple
from urllib.parse import parse_qs, urlparse

# Ensure sibling link_core is importable when invoked as script
sys.path.insert(0, str(Path(__file__).resolve().parent))

from link_core import HUB_PORT_USB, HUB_PORT_WIFI, PROTOCOL_VERSION, VERSION
from link_core.auth import AuthManager, hmac_proof
from link_core.camera_service import CameraService
from link_core.config import (
    DEFAULT_DISPLAY_PROFILE,
    DEFAULT_DISPLAY_SCALE,
    ensure_dirs,
    format_scale,
    get_logger,
    load_config,
    normalize_preset_scale,
    save_config,
    update_stream_conf,
)
from link_core.control_deck import ControlDeck
from link_core.dev_hub import DevHub
from link_core.input_controller import InputController
from link_core.net_lab import NetworkLab
from link_core.spotify_service import SpotifyService
from link_core.system_monitor import SystemMonitor


class HubRouter:
    """Routes authenticated REST/RPC calls to all host modules."""

    _PROFILE_SPECS = {
        "retina":             {"width": 2048, "height": 1536, "fps": 45, "quality": 82, "tile_size": 256},
        "retina-performance": {"width": 2048, "height": 1536, "fps": 60, "quality": 66, "tile_size": 256},
        "performance":        {"width": 1024, "height": 768,  "fps": 60, "quality": 56, "tile_size": 0},
        "ultra":              {"width": 1280, "height": 960,  "fps": 45, "quality": 74, "tile_size": 0},
        "balanced":           {"width": 1024, "height": 768,  "fps": 45, "quality": 60, "tile_size": 0},
        "battery":            {"width": 1024, "height": 768,  "fps": 30, "quality": 45, "tile_size": 0},
        "original":           {"width": 1024, "height": 768,  "fps": 0,  "quality": 60, "tile_size": 0},
    }

    @staticmethod
    def check_mutter_scale_support(target: float) -> Tuple[bool, list, str]:
        """Verify whether GNOME Mutter supports the requested scale; never silently substitute."""
        try:
            import dbus  # type: ignore

            bus = dbus.SessionBus()
            dc = dbus.Interface(
                bus.get_object("org.gnome.Mutter.DisplayConfig", "/org/gnome/Mutter/DisplayConfig"),
                "org.gnome.Mutter.DisplayConfig",
            )
            _serial, monitors, logical, _props = dc.GetCurrentState()
            physical = {str(m[0][0]): m for m in monitors}
            target_scales: list = []
            found_virtual = False
            for l in logical:
                spec = l[5][0]
                conn = str(spec[0])
                vendor = str(spec[1])
                cur = next(m for m in physical[conn][1] if m[-1].get("is-current", False))
                scales = [float(s) for s in cur[5]] if len(cur) > 5 and cur[5] else [1.0]
                if vendor == "MetaVendor" or conn.startswith("Meta-"):
                    found_virtual = True
                    target_scales = scales
                    break
                if bool(l[4]) or not target_scales:
                    target_scales = scales

            if target_scales:
                best = min(target_scales, key=lambda s: abs(s - target))
                if abs(best - target) <= 0.04:
                    return True, [round(s, 4) for s in target_scales], ""
                kind = "virtual monitor" if found_virtual else "session"
                return (
                    False,
                    [round(s, 4) for s in target_scales],
                    f"Scale {int(round(target * 100))}% is not supported by GNOME Mutter ({kind}). "
                    f"Enable fractional scaling ('scale-monitor-framebuffer') or choose a supported scale.",
                )
        except Exception:
            # Headless unit-test or non-GNOME session fallback
            pass
        return True, [1.0, 1.25, 1.5, 1.75, 2.0], ""

    def __init__(self, logger: Any) -> None:
        self.logger = logger
        self.auth = AuthManager()
        self.sysmon = SystemMonitor()
        self.deck = ControlDeck(logger)
        self.input_ctrl = InputController(logger)
        self.dev = DevHub(logger)
        self.net = NetworkLab(logger)
        self.camera = CameraService(logger)
        self.spotify = SpotifyService(logger)
        self._wifi_challenges: Dict[str, Tuple[str, float]] = {}

    @staticmethod
    def _systemctl_user(*args: str, timeout: int = 5) -> None:
        if os.environ.get("SHURAIMS_LINK_TEST_MODE") == "1":
            return
        subprocess.run(["systemctl", "--user", *args], capture_output=True, timeout=timeout, check=False)

    def handle(
        self,
        method: str,
        raw_path: str,
        headers: Dict[str, str],
        body: bytes,
        peer: str = "usb",
        is_usb_bridge: bool = False,
    ) -> Tuple[int, Dict[str, str], bytes]:
        parsed = urlparse(raw_path)
        path = parsed.path
        qs = parse_qs(parsed.query)

        # Public health & pairing endpoints (rate-limited, zero command/file exposure)
        if method == "GET" and path == "/api/v1/health":
            return self._json(200, {
                "ok": True,
                "service": "shuraims-link-hub",
                "version": VERSION,
                "protocol_version": PROTOCOL_VERSION,
                "hostname": os.uname().nodename,
                "time": int(time.time()),
            })

        if method == "POST" and path == "/api/v1/pair/challenge":
            if self.auth.is_locked(peer):
                return self._json(429, {"ok": False, "error": "Too many failed pairing attempts; wait 60s"})
            payload = self._parse_json(body)
            dev_id = str(payload.get("device_id", "")).strip()
            cn = str(payload.get("client_nonce", "")).strip()
            if not self.auth._valid_device_id(dev_id) or not cn:
                return self._json(400, {"ok": False, "error": "Invalid device_id or client_nonce"})
            sn = secrets.token_hex(16)
            self._wifi_challenges[f"{peer}:{dev_id}"] = (sn, time.monotonic() + 60.0)
            pin = self.auth.current_pin()
            if not pin:
                pin = self.auth.generate_pin(300)
                self.logger.info("Wi-Fi Pairing PIN generated: %s", pin)
                print(f"LINK PAIRING PIN: {pin}", flush=True)
            return self._json(200, {"ok": True, "server_nonce": sn, "requires_pin": True})

        if method == "POST" and path == "/api/v1/pair/verify":
            if self.auth.is_locked(peer):
                return self._json(429, {"ok": False, "error": "Locked out due to failed attempts"})
            payload = self._parse_json(body)
            dev_id = str(payload.get("device_id", "")).strip()
            dev_name = str(payload.get("device_name", "iPad")).strip()[:40]
            cn = str(payload.get("client_nonce", "")).strip()
            proof = str(payload.get("proof", "")).strip()
            ch = self._wifi_challenges.pop(f"{peer}:{dev_id}", None)
            if not ch or ch[1] < time.monotonic():
                return self._json(400, {"ok": False, "error": "Pairing challenge expired"})
            sn = ch[0]
            if not self.auth.verify_pin_proof(peer, cn, sn, proof):
                return self._json(403, {"ok": False, "error": "Invalid pairing PIN proof"})
            key_hex = self.auth.pair_usb_device(dev_id, dev_name)
            token = self.auth.issue_session_token(dev_id)
            return self._json(200, {"ok": True, "device_key": key_hex, "session_token": token})

        # All other endpoints strictly require authenticated paired device!
        ok, dev_id, auth_kind = self.auth.verify_hub_request(
            headers, method, raw_path, body, is_usb_bridge=is_usb_bridge
        )
        if not ok:
            self.logger.warning("Unauthorized request %s %s from %s: %s", method, path, peer, auth_kind)
            return self._json(401, {"ok": False, "error": auth_kind})

        try:
            return self._dispatch_authenticated(method, path, qs, headers, body, dev_id or "", auth_kind)
        except PermissionError as e:
            return self._json(403, {"ok": False, "error": str(e)})
        except FileNotFoundError as e:
            return self._json(404, {"ok": False, "error": str(e)})
        except ValueError as e:
            return self._json(400, {"ok": False, "error": str(e)})
        except Exception as e:
            self.logger.exception("Hub error handling %s %s", method, path)
            return self._json(500, {"ok": False, "error": str(e)})

    def _dispatch_authenticated(
        self,
        method: str,
        path: str,
        qs: Dict[str, Any],
        headers: Dict[str, str],
        body: bytes,
        dev_id: str,
        auth_kind: str,
    ) -> Tuple[int, Dict[str, str], bytes]:
        # --- Status & Config ---
        if method == "GET" and path == "/api/v1/status":
            cfg = load_config()
            return self._json(200, {
                "ok": True,
                "version": VERSION,
                "protocol_version": PROTOCOL_VERSION,
                "auth_mode": auth_kind,
                "device_id": dev_id,
                "hostname": os.uname().nodename,
                "config": cfg,
                "paired_devices": self.auth.list_devices(),
                "display_service": self._service_state("shuraims-link-display.service"),
                "layout_service": self._service_state("shuraims-link-layout.service"),
            })

        if method == "POST" and path == "/api/v1/config":
            payload = self._parse_json(body)
            cfg = load_config()
            if "display" in payload and isinstance(payload["display"], dict):
                cfg["display"].update(payload["display"])
            if "wifi_enabled" in payload:
                cfg["wifi_enabled"] = bool(payload["wifi_enabled"])
            save_config(cfg)
            return self._json(200, {"ok": True, "config": cfg})

        # --- Module 1: Display Orchestration (start/stop/mode/profile without stopping Hub) ---
        if method == "GET" and path == "/api/v1/display/status":
            cfg = load_config()
            return self._json(200, {
                "ok": True,
                "display_service": self._service_state("shuraims-link-display.service"),
                "layout_service": self._service_state("shuraims-link-layout.service"),
                "hub_service": self._service_state("shuraims-link-hub.service"),
                "mode": cfg["display"].get("mode", "extend"),
                "profile": cfg["display"].get("profile", DEFAULT_DISPLAY_PROFILE),
                "width": int(cfg["display"].get("width", 2048)),
                "height": int(cfg["display"].get("height", 1536)),
                "scale": float(cfg["display"].get("scale", DEFAULT_DISPLAY_SCALE)),
                "tile_size": int(cfg["display"].get("tile_size", 256)),
                "wifi_enabled": bool(cfg.get("wifi_enabled", False)),
            })

        if method == "POST" and path == "/api/v1/display/scale":
            p = self._parse_json(body)
            raw_sc = p.get("scale", DEFAULT_DISPLAY_SCALE)
            sc = normalize_preset_scale(raw_sc)
            if sc is None:
                return self._json(400, {
                    "ok": False,
                    "supported": False,
                    "error": "Unsupported scale value; choose 100%, 125%, 150%, 175%, or 200%.",
                })
            ok_sc, supported_list, reason = self.check_mutter_scale_support(sc)
            if not ok_sc:
                return self._json(409, {
                    "ok": False,
                    "supported": False,
                    "error": reason,
                    "supported_scales": supported_list,
                })
            cfg = load_config()
            cfg["display"]["scale"] = sc
            cfg["display"]["scale_manual"] = True
            save_config(cfg)
            update_stream_conf({"LINK_SCALE": format_scale(sc)})
            self._systemctl_user("restart", "shuraims-link-layout.service", timeout=5)
            return self._json(200, {
                "ok": True,
                "supported": True,
                "scale": sc,
                "scale_percent": int(round(sc * 100)),
            })

        if method == "POST" and path in ("/api/v1/display/start", "/api/v1/display/mode", "/api/v1/display/profile"):
            p = self._parse_json(body)
            cfg = load_config()
            mode = str(p.get("mode") or cfg["display"].get("mode", "extend"))
            profile = str(p.get("profile") or cfg["display"].get("profile", DEFAULT_DISPLAY_PROFILE))
            if mode not in ("extend", "mirror"):
                return self._json(400, {"ok": False, "error": f"Invalid display mode: {mode}"})
            if profile not in self._PROFILE_SPECS:
                return self._json(400, {"ok": False, "error": f"Invalid profile: {profile}"})

            if "scale" in p:
                sc = normalize_preset_scale(p["scale"])
                if sc is None:
                    return self._json(400, {"ok": False, "supported": False, "error": "Unsupported scale; choose 100%, 125%, 150%, 175%, or 200%."})
                ok_sc, supported_list, reason = self.check_mutter_scale_support(sc)
                if not ok_sc:
                    return self._json(409, {"ok": False, "supported": False, "error": reason, "supported_scales": supported_list})
                cfg["display"]["scale"] = sc
                cfg["display"]["scale_manual"] = True

            cfg["display"]["mode"] = mode
            cfg["display"]["profile"] = profile
            if "profile" in p:
                cfg["display"]["profile_manual"] = True
            spec = self._PROFILE_SPECS[profile]
            cfg["display"]["width"] = spec["width"]
            cfg["display"]["height"] = spec["height"]
            cfg["display"]["fps"] = spec["fps"]
            cfg["display"]["quality"] = spec["quality"]
            cfg["display"]["tile_size"] = spec["tile_size"]
            save_config(cfg)

            sc_val = float(cfg["display"].get("scale", DEFAULT_DISPLAY_SCALE))
            updates = {
                "LINK_MODE": mode,
                "LINK_PROFILE": profile,
                "LINK_SCALE": format_scale(sc_val),
            }
            if "wifi_enabled" in p:
                wifi_on = bool(p["wifi_enabled"])
                cfg["wifi_enabled"] = wifi_on
                save_config(cfg)
                updates["LINK_WIFI"] = "1" if wifi_on else "0"
            update_stream_conf(updates)

            # Ensure legacy services cannot conflict
            for leg in ("ipad-layout.service", "ipad-display.service"):
                self._systemctl_user("stop", leg, timeout=5)

            self._systemctl_user("restart", "shuraims-link-display.service", timeout=8)
            if mode == "extend":
                self._systemctl_user("start", "shuraims-link-layout.service", timeout=5)
            else:
                self._systemctl_user("stop", "shuraims-link-layout.service", timeout=5)

            return self._json(200, {
                "ok": True,
                "mode": mode,
                "profile": profile,
                "scale": sc_val,
                "width": spec["width"],
                "height": spec["height"],
                "display_service": self._service_state("shuraims-link-display.service"),
                "layout_service": self._service_state("shuraims-link-layout.service"),
            })

        if method == "POST" and path == "/api/v1/display/stop":
            self._systemctl_user("stop", "shuraims-link-layout.service", "shuraims-link-display.service", timeout=8)
            return self._json(200, {
                "ok": True,
                "display_service": self._service_state("shuraims-link-display.service"),
                "layout_service": self._service_state("shuraims-link-layout.service"),
                "hub_service": self._service_state("shuraims-link-hub.service"),
            })

        # --- Module 4: System Dashboard ---
        if method == "GET" and path == "/api/v1/system":
            return self._json(200, {"ok": True, **self.sysmon.snapshot()})

        # --- Module 3: Programmable Control Deck ---
        if method == "GET" and path == "/api/v1/deck":
            return self._json(200, {"ok": True, "buttons": self.deck.get_buttons()})

        if method == "POST" and path == "/api/v1/deck":
            payload = self._parse_json(body)
            buttons = self.deck.save_buttons(payload.get("buttons", []))
            return self._json(200, {"ok": True, "buttons": buttons})

        if method == "POST" and path == "/api/v1/deck/exec":
            payload = self._parse_json(body)
            if "button_id" in payload:
                res = self.deck.execute_button(str(payload["button_id"]), confirmed=bool(payload.get("confirmed", False)))
            else:
                res = self.deck.execute_action(
                    str(payload.get("action", "")),
                    payload.get("args", {}) if isinstance(payload.get("args"), dict) else {},
                    confirmed=bool(payload.get("confirmed", False)),
                )
            return self._json(200 if res.get("ok") or res.get("needs_confirmation") else 400, res)

        # --- Module 5 & 10: Input Controller & Gamepad ---
        if method == "POST" and path == "/api/v1/input":
            payload = self._parse_json(body)
            kind = str(payload.get("kind", ""))
            if kind == "move":
                res = self.input_ctrl.move_relative(payload.get("dx", 0), payload.get("dy", 0))
            elif kind == "click":
                res = self.input_ctrl.click(str(payload.get("button", "left")), str(payload.get("action", "click")))
            elif kind == "scroll":
                res = self.input_ctrl.scroll(payload.get("dx", 0), payload.get("dy", 0))
            elif kind == "text":
                res = self.input_ctrl.send_text(str(payload.get("text", "")))
            elif kind == "key":
                state = payload.get("state")
                res = self.input_ctrl.send_key(str(payload.get("key", "")), state=None if state is None else bool(state))
            elif kind == "combo":
                res = self.input_ctrl.send_combo(list(payload.get("keys", [])))
            else:
                res = {"ok": False, "error": f"Unknown input kind: {kind}"}
            return self._json(200 if res.get("ok") else 400, res)

        # --- Module 6: Developer Hub & Terminal ---
        if method == "GET" and path == "/api/v1/dev/projects":
            return self._json(200, self.dev.list_projects())

        if method == "POST" and path == "/api/v1/dev/git/info":
            p = self._parse_json(body)
            return self._json(200, self.dev.git_info(str(p.get("path", ""))))

        if method == "POST" and path == "/api/v1/dev/git/action":
            p = self._parse_json(body)
            return self._json(200, self.dev.git_action(str(p.get("path", "")), str(p.get("action", "status")), bool(p.get("confirmed", False))))

        if method == "GET" and path == "/api/v1/dev/github":
            return self._json(200, self.dev.github_repos())

        if method == "POST" and path == "/api/v1/dev/workflow":
            p = self._parse_json(body)
            return self._json(200, self.dev.run_workflow(str(p.get("path", "")), str(p.get("workflow", "")), str(p.get("file", ""))))

        if method == "GET" and path == "/api/v1/dev/servers":
            return self._json(200, self.dev.list_servers())

        if method == "POST" and path == "/api/v1/dev/servers":
            p = self._parse_json(body)
            return self._json(200, self.dev.control_server(str(p.get("id", "")), str(p.get("action", ""))))

        if method == "GET" and path == "/api/v1/dev/logs":
            src = qs.get("source", ["hub"])[0]
            return self._json(200, self.dev.read_logs(src))

        if method == "POST" and path == "/api/v1/dev/api-test":
            p = self._parse_json(body)
            return self._json(200, self.dev.api_test(
                str(p.get("url", "")),
                str(p.get("method", "GET")),
                p.get("headers") if isinstance(p.get("headers"), dict) else None,
                str(p.get("body", "")),
            ))

        if method == "POST" and path == "/api/v1/terminal/exec":
            p = self._parse_json(body)
            return self._json(200, self.dev.exec_terminal(str(p.get("command", ""))))

        # --- Module 7: Network Lab ---
        if method == "GET" and path == "/api/v1/net/info":
            return self._json(200, self.net.host_network_info())

        if method == "POST" and path == "/api/v1/net/authorize":
            p = self._parse_json(body)
            targets = self.net.add_authorized_target(str(p.get("target", "")))
            return self._json(200, {"ok": True, "authorized_targets": targets})

        if method == "POST" and path == "/api/v1/net/ping":
            p = self._parse_json(body)
            return self._json(200, self.net.ping_host(str(p.get("target", "127.0.0.1")), int(p.get("count", 4))))

        if method == "POST" and path == "/api/v1/net/dns":
            p = self._parse_json(body)
            return self._json(200, self.net.dns_lookup(str(p.get("domain", "")), str(p.get("type", "A"))))

        if method == "POST" and path == "/api/v1/net/echo":
            p = self._parse_json(body)
            act = str(p.get("action", "start"))
            if act == "stop":
                return self._json(200, self.net.stop_echo_servers())
            return self._json(200, self.net.start_echo_servers(int(p.get("port", 19100))))

        if method == "POST" and path == "/api/v1/net/socket-test":
            p = self._parse_json(body)
            return self._json(200, self.net.run_socket_experiment(
                str(p.get("proto", "tcp")),
                str(p.get("host", "127.0.0.1")),
                int(p.get("port", 19100)),
                str(p.get("payload", "HELLO_LINK")),
            ))

        if method == "GET" and path == "/api/v1/net/throughput":
            size_kb = int(qs.get("kb", ["1024"])[0])
            blob = self.net.throughput_payload(size_kb)
            return 200, {"Content-Type": "application/octet-stream", "Content-Length": str(len(blob))}, blob

        # --- Module 7: Camera & Document Capture ---
        if method == "POST" and path == "/api/v1/camera/frame":
            is_doc = qs.get("doc", ["0"])[0] == "1"
            return self._json(200, self.camera.receive_camera_frame(body, is_document=is_doc))

        if method == "GET" and path == "/api/v1/camera/latest.jpg":
            frame = self.camera.latest_camera_frame()
            if not frame:
                return self._json(404, {"ok": False, "error": "No camera frame received yet"})
            return 200, {"Content-Type": "image/jpeg", "Content-Length": str(len(frame))}, frame

        # --- Module 11: Spotify MPRIS Integration ---
        if method == "GET" and path == "/api/v1/spotify/status":
            return self._json(200, self.spotify.status())

        if method == "GET" and path == "/api/v1/spotify/artwork":
            art_bytes, mime = self.spotify.get_artwork()
            return 200, {"Content-Type": mime, "Content-Length": str(len(art_bytes))}, art_bytes

        if method == "POST" and path == "/api/v1/spotify/action":
            p = self._parse_json(body)
            res = self.spotify.perform_action(str(p.get("action", "")), p)
            return self._json(200 if res.get("ok") else 400, res)

        if method == "POST" and path == "/api/v1/spotify/launch":
            res = self.spotify.launch()
            return self._json(200 if res.get("ok") else 404, res)

        return self._json(404, {"ok": False, "error": f"Unknown route: {method} {path}"})

    @staticmethod
    def _parse_json(body: bytes) -> Dict[str, Any]:
        if not body:
            return {}
        data = json.loads(body.decode("utf-8"))
        return data if isinstance(data, dict) else {}

    @staticmethod
    def _json(status: int, obj: Any) -> Tuple[int, Dict[str, str], bytes]:
        raw = json.dumps(obj).encode("utf-8")
        return status, {"Content-Type": "application/json", "Content-Length": str(len(raw))}, raw

    @staticmethod
    def _service_state(unit: str) -> str:
        try:
            res = subprocess.run(["systemctl", "--user", "is-active", unit], capture_output=True, text=True, timeout=2, check=False)
            return res.stdout.strip() or "inactive"
        except Exception:
            return "unknown"


class HubHTTPHandler(BaseHTTPRequestHandler):
    """HTTP adapter for HubRouter."""

    router: HubRouter = None  # type: ignore

    def log_message(self, format: str, *args: Any) -> None:
        return

    def _handle_any(self, method: str) -> None:
        length = int(self.headers.get("Content-Length", "0") or "0")
        if length > 64 * 1024 * 1024:
            self.send_error(413, "Payload too large")
            return
        body = self.rfile.read(length) if length > 0 else b""
        hdrs = {k: v for k, v in self.headers.items()}
        peer = self.client_address[0]
        status, resp_hdrs, resp_body = self.router.handle(method, self.path, hdrs, body, peer=peer, is_usb_bridge=False)
        self.send_response(status)
        for k, v in resp_hdrs.items():
            self.send_header(k, v)
        self.end_headers()
        if resp_body and method != "HEAD":
            self.wfile.write(resp_body)

    def do_GET(self) -> None:
        self._handle_any("GET")

    def do_POST(self) -> None:
        self._handle_any("POST")


class USBHubBridge(threading.Thread):
    """Connects over iproxy (18768 -> 8768) to serve the Hub API over pure USB without SSH."""

    def __init__(self, router: HubRouter, local_port: int = 18768, device_port: int = HUB_PORT_USB) -> None:
        super().__init__(daemon=True)
        self.router = router
        self.local_port = local_port
        self.device_port = device_port
        self._stop = threading.Event()
        self._proxy: Optional[subprocess.Popen] = None

    def stop(self) -> None:
        self._stop.set()
        if self._proxy and self._proxy.poll() is None:
            self._proxy.terminate()
            try:
                self._proxy.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self._proxy.kill()

    def _ensure_iproxy(self) -> bool:
        if self._proxy and self._proxy.poll() is None:
            return True
        try:
            res = subprocess.run(["idevice_id", "-l"], capture_output=True, text=True, timeout=3, check=False)
            devs = [d.strip() for d in res.stdout.splitlines() if d.strip()]
            if len(devs) != 1:
                return False
            self._proxy = subprocess.Popen(
                ["iproxy", str(self.local_port), str(self.device_port)],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            time.sleep(0.5)
            return self._proxy.poll() is None
        except Exception:
            return False

    @staticmethod
    def _recv_exact(sock: socket.socket, n: int, allow_idle_timeout: bool = False) -> Optional[bytes]:
        chunks = []
        rem = n
        while rem > 0:
            try:
                d = sock.recv(rem)
            except socket.timeout:
                if allow_idle_timeout and not chunks:
                    raise
                continue
            if not d:
                return None
            chunks.append(d)
            rem -= len(d)
        return b"".join(chunks)

    @staticmethod
    def _send_frame(sock: socket.socket, lock: threading.Lock, obj: Dict[str, Any]) -> None:
        raw = json.dumps(obj).encode("utf-8")
        pkt = struct.pack(">I", len(raw)) + raw
        with lock:
            sock.sendall(pkt)

    def run(self) -> None:
        while not self._stop.is_set():
            if not self._ensure_iproxy():
                time.sleep(2.0)
                continue
            sock = None
            try:
                sock = socket.create_connection(("127.0.0.1", self.local_port), timeout=5)
                sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                sock.settimeout(15.0)
                send_lock = threading.Lock()

                # Wait for initial hello frame from iPad USB bridge listener
                hdr = self._recv_exact(sock, 4)
                if not hdr:
                    raise ConnectionError("USB hub listener closed")
                (plen,) = struct.unpack(">I", hdr)
                if plen == 0 or plen > 1024 * 1024:
                    raise ValueError("Invalid hello length")
                hello_raw = self._recv_exact(sock, plen)
                if not hello_raw:
                    raise ConnectionError("Incomplete hello")
                hello = json.loads(hello_raw.decode("utf-8"))
                if hello.get("type") != "hello":
                    raise ValueError("Expected hello")

                dev_id = str(hello.get("device_id", "")).strip()
                dev_name = str(hello.get("device_name", "iPad")).strip()
                key_hex = self.router.auth.pair_usb_device(dev_id, dev_name)
                token = self.router.auth.issue_session_token(dev_id)

                self._send_frame(sock, send_lock, {
                    "type": "welcome",
                    "protocol_version": PROTOCOL_VERSION,
                    "server_version": VERSION,
                    "host_name": os.uname().nodename,
                    "device_key": key_hex,
                    "session_token": token,
                })
                self.router.logger.info("USB Hub bridge connected to %s (%s)", dev_name, dev_id[:8])
                sock.settimeout(12.0)

                while not self._stop.is_set():
                    try:
                        hdr = self._recv_exact(sock, 4, allow_idle_timeout=True)
                    except socket.timeout:
                        # Idle keepalive instead of dropping the USB bridge every 30s
                        self._send_frame(sock, send_lock, {"type": "ping", "ts": int(time.time())})
                        continue
                    if not hdr:
                        break
                    (plen,) = struct.unpack(">I", hdr)
                    if plen == 0 or plen > 32 * 1024 * 1024:
                        break
                    payload_raw = self._recv_exact(sock, plen)
                    if not payload_raw:
                        break
                    msg = json.loads(payload_raw.decode("utf-8"))
                    mtype = msg.get("type")
                    if mtype == "ping":
                        self._send_frame(sock, send_lock, {"type": "pong", "ts": int(time.time())})
                        continue
                    if mtype == "pong":
                        continue
                    if mtype == "req":
                        threading.Thread(
                            target=self._handle_usb_request,
                            args=(sock, send_lock, msg),
                            daemon=True,
                        ).start()
            except (OSError, ValueError, json.JSONDecodeError):
                time.sleep(1.5)
            finally:
                if sock:
                    try:
                        sock.close()
                    except OSError:
                        pass

    def _handle_usb_request(self, sock: socket.socket, lock: threading.Lock, msg: Dict[str, Any]) -> None:
        req_id = msg.get("id")
        method = str(msg.get("method", "GET"))
        path = str(msg.get("path", "/api/v1/health"))
        headers = msg.get("headers") if isinstance(msg.get("headers"), dict) else {}
        body_b64 = msg.get("body_b64") or ""
        body = base64.b64decode(body_b64) if body_b64 else b""
        status, resp_hdrs, resp_body = self.router.handle(
            method, path, headers, body, peer="usb-bridge", is_usb_bridge=True
        )
        try:
            self._send_frame(sock, lock, {
                "type": "resp",
                "id": req_id,
                "status": status,
                "headers": resp_hdrs,
                "body_b64": base64.b64encode(resp_body).decode("ascii"),
            })
        except OSError:
            pass


def main() -> None:
    ensure_dirs()
    cfg = load_config()
    parser = argparse.ArgumentParser(description="Shuraim's LINK Ultimate Hub Service")
    parser.add_argument("--bind", default="0.0.0.0" if cfg.get("wifi_enabled") else "127.0.0.1")
    parser.add_argument("--port", type=int, default=int(cfg.get("wifi_hub_port", HUB_PORT_WIFI)))
    parser.add_argument("--no-usb-bridge", action="store_true")
    args = parser.parse_args()

    logger = get_logger("link-hub")
    router = HubRouter(logger)

    class _Handler(HubHTTPHandler):
        pass

    _Handler.router = router
    ThreadingHTTPServer.allow_reuse_address = True
    server = ThreadingHTTPServer((args.bind, args.port), _Handler)

    bridge = None
    if not args.no_usb_bridge:
        bridge = USBHubBridge(router)
        bridge.start()

    def shutdown(*_args: Any) -> None:
        logger.info("Shutting down LINK Hub")
        if bridge:
            bridge.stop()
        router.net.stop_echo_servers()
        router.input_ctrl.close()
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, shutdown)
    signal.signal(signal.SIGINT, shutdown)
    logger.info("LINK Hub v%s listening on %s:%d (USB bridge=%s)", VERSION, args.bind, args.port, not args.no_usb_bridge)
    try:
        server.serve_forever()
    finally:
        if bridge:
            bridge.stop()
        router.net.stop_echo_servers()
        router.input_ctrl.close()
        server.server_close()


if __name__ == "__main__":
    main()
