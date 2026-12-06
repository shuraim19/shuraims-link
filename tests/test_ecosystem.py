#!/usr/bin/env python3
"""Unit, regression, and integration tests for LINK by Shuraim v0.5.1 (Spotify & Cursor Responsiveness)."""

import json
import os
import secrets
import sys
import tempfile
import time
import unittest
from pathlib import Path

TMP_ROOT = Path(tempfile.mkdtemp(prefix="shuraims-link-test-"))
os.environ["SHURAIMS_LINK_CONFIG_DIR"] = str(TMP_ROOT / "config")
os.environ["SHURAIMS_LINK_STATE_DIR"] = str(TMP_ROOT / "state")
os.environ["SHURAIMS_LINK_SHARED_DIR"] = str(TMP_ROOT / "shared")
os.environ["SHURAIMS_LINK_TEST_MODE"] = "1"

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "host"))

from link_core.auth import AuthManager, sign_http_request  # noqa: E402
from link_core.config import get_logger  # noqa: E402
from link_core.control_deck import ControlDeck  # noqa: E402
from link_core.dev_hub import DevHub  # noqa: E402
from link_core.net_lab import NetworkLab  # noqa: E402
from link_core.system_monitor import SystemMonitor  # noqa: E402
from link_hub import HubRouter  # noqa: E402


class TestEcosystem(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.logger = get_logger("test-link")
        cls.router = HubRouter(cls.logger)
        cls.dev_id = secrets.token_hex(16)
        cls.key_hex = cls.router.auth.pair_usb_device(cls.dev_id, "Test-iPad")

    def _signed_headers(self, method: str, path: str, body: bytes = b"") -> dict:
        ts = str(int(time.time()))
        nonce = secrets.token_hex(8)
        sig = sign_http_request(self.key_hex, method, path, ts, nonce, body)
        return {
            "X-Link-Device": self.dev_id,
            "X-Link-Timestamp": ts,
            "X-Link-Nonce": nonce,
            "X-Link-Signature": sig,
        }

    def test_01_auth_pairing_hmac_and_replay_protection(self) -> None:
        auth = AuthManager()
        dev_id = secrets.token_hex(16)
        key_hex = auth.pair_usb_device(dev_id, "Test-iPad")
        self.assertEqual(len(key_hex), 64)

        ts = str(int(time.time()))
        nonce = secrets.token_hex(8)
        body = b'{"hello":"world"}'
        sig = sign_http_request(key_hex, "POST", "/api/v1/system", ts, nonce, body)
        hdrs = {
            "X-Link-Device": dev_id,
            "X-Link-Timestamp": ts,
            "X-Link-Nonce": nonce,
            "X-Link-Signature": sig,
        }
        ok, authed_id, _ = auth.verify_hub_request(hdrs, "POST", "/api/v1/system", body)
        self.assertTrue(ok)
        self.assertEqual(authed_id, dev_id)

        ok2, _, err2 = auth.verify_hub_request(hdrs, "POST", "/api/v1/system", body)
        self.assertFalse(ok2)
        self.assertIn("Replay", err2)

        ok3, _, _ = auth.verify_hub_request({}, "GET", "/api/v1/system", b"")
        self.assertFalse(ok3)

    def test_02_pin_lockout(self) -> None:
        auth = AuthManager()
        pin = auth.generate_pin()
        self.assertEqual(len(pin), 4)
        peer = "192.168.1.99"
        for _ in range(5):
            self.assertFalse(auth.verify_pin_proof(peer, "cn", "sn", "badproof"))
        self.assertTrue(auth.is_locked(peer))

    def test_03_system_monitor_and_dashboard_regression(self) -> None:
        mon = SystemMonitor()
        _ = mon.snapshot()
        time.sleep(0.15)
        st, _, body = self.router.handle("GET", "/api/v1/system", self._signed_headers("GET", "/api/v1/system"), b"")
        self.assertEqual(st, 200)
        s2 = json.loads(body.decode("utf-8"))
        self.assertTrue(s2["ok"])
        self.assertEqual(s2["memory"]["status"], "ok")
        self.assertGreater(s2["memory"]["total_bytes"], 0)
        self.assertIn("cores", s2["cpu"])
        # Unavailable GPU utilization must be explicit None (rendered as N/A on Dashboard)
        if s2["gpu"]["status"] == "partial":
            self.assertIsNone(s2["gpu"]["utilization_percent"])

        # Verify SystemMonitor gracefully handles unavailable/missing paths without throwing
        orig_gpu = mon._gpu_metrics
        try:
            mon._gpu_metrics = lambda: {"status": "unavailable"}
            snap = mon.snapshot()
            self.assertEqual(snap["gpu"]["status"], "unavailable")
        finally:
            mon._gpu_metrics = orig_gpu

    def test_04_control_deck_security_and_confirmation(self) -> None:
        deck = ControlDeck(self.logger)
        res = deck.execute_button("shutdown", confirmed=False)
        self.assertFalse(res["ok"])
        self.assertTrue(res.get("needs_confirmation"))

        inj = deck.execute_action("approved_cmd", {"command": "uptime; rm -rf /"}, confirmed=True)
        self.assertFalse(inj["ok"])

        ok_cmd = deck.execute_action("approved_cmd", {"command": "uname -s"}, confirmed=True)
        self.assertTrue(ok_cmd["ok"])
        self.assertIn("Linux", ok_cmd["output"])

    def test_05_net_lab_echo_and_allowlist(self) -> None:
        net = NetworkLab(self.logger)
        blocked = net.ping_host("8.8.8.8")
        self.assertFalse(blocked["ok"])

        started = net.start_echo_servers(port=19123)
        self.assertTrue(started["ok"])
        try:
            tcp_res = net.run_socket_experiment("tcp", "127.0.0.1", 19123, "PING_TCP")
            self.assertTrue(tcp_res["ok"])
            self.assertEqual(tcp_res["reply"], "TCP_ECHO:PING_TCP")

            udp_res = net.run_socket_experiment("udp", "127.0.0.1", 19123, "PING_UDP")
            self.assertTrue(udp_res["ok"])
            self.assertEqual(udp_res["reply"], "UDP_ECHO:PING_UDP")
        finally:
            net.stop_echo_servers()

    def test_06_dev_hub_c_compile_and_sudo_block(self) -> None:
        dev = DevHub(self.logger)
        sudo_res = dev.exec_terminal("sudo id")
        self.assertFalse(sudo_res["ok"])
        self.assertIn("disabled", sudo_res["output"])

        proj_dir = Path.home() / ".cache" / "shuraims-link-c-test"
        proj_dir.mkdir(parents=True, exist_ok=True)
        c_file = proj_dir / "hello.c"
        c_file.write_text('#include <stdio.h>\nint main(){printf("LINK_C_OK\\n");return 0;}\n', encoding="utf-8")
        try:
            res = dev.run_workflow(str(proj_dir), "c_compile", "hello.c")
            self.assertTrue(res["ok"], res)
            self.assertIn("LINK_C_OK", res["output"])
        finally:
            c_file.unlink(missing_ok=True)
            try:
                proj_dir.rmdir()
            except OSError:
                pass

    def test_07_retained_endpoints_and_display_status(self) -> None:
        st, _, _ = self.router.handle("GET", "/api/v1/system", {}, b"")
        self.assertEqual(st, 401)

        st2, _, body2 = self.router.handle("GET", "/api/v1/status", self._signed_headers("GET", "/api/v1/status"), b"", is_usb_bridge=True)
        self.assertEqual(st2, 200)
        parsed = json.loads(body2.decode("utf-8"))
        self.assertEqual(parsed["version"], "0.5.1")
        self.assertEqual(parsed["protocol_version"], 2)

        st3, _, body3 = self.router.handle("GET", "/api/v1/display/status", self._signed_headers("GET", "/api/v1/display/status"), b"")
        self.assertEqual(st3, 200)
        disp = json.loads(body3.decode("utf-8"))
        self.assertIn(disp["mode"], ("extend", "mirror"))

    def test_08_removed_modules_not_accessible(self) -> None:
        for removed_path in ("/api/v1/files/list", "/api/v1/files/download?path=x", "/api/v1/media/status"):
            st, _, _ = self.router.handle("GET", removed_path, self._signed_headers("GET", removed_path), b"")
            self.assertEqual(st, 404, f"Expected 404 for removed route {removed_path}")

        for removed_post in ("/api/v1/files/upload?path=x", "/api/v1/media/control"):
            st, _, _ = self.router.handle("POST", removed_post, self._signed_headers("POST", removed_post, b"{}"), b"{}")
            self.assertEqual(st, 404, f"Expected 404 for removed route {removed_post}")

        # Removed gamepad input must be rejected
        gp_body = b'{"kind":"gamepad","control":"a","pressed":true}'
        st_gp, _, _ = self.router.handle("POST", "/api/v1/input", self._signed_headers("POST", "/api/v1/input", gp_body), gp_body)
        self.assertEqual(st_gp, 400)

    def test_09_dashboard_malformed_and_null_telemetry(self) -> None:
        mon = SystemMonitor()
        orig_gpu = mon._gpu_metrics
        orig_bats = mon._battery_metrics
        orig_dock = mon._docker_status
        orig_temps = mon._temperatures
        try:
            mon._gpu_metrics = lambda: {"status": "unavailable", "utilization_percent": None}
            mon._battery_metrics = lambda: {"status": "ok", "batteries": [{"percent": None, "state": None}]}
            mon._docker_status = lambda: {"status": "unavailable", "containers": None}
            mon._temperatures = lambda: {"status": "ok", "package_c": None}
            snap = mon.snapshot()
            encoded = json.dumps(snap)
            decoded = json.loads(encoded)
            self.assertEqual(decoded["gpu"]["status"], "unavailable")
            self.assertIsNone(decoded["gpu"]["utilization_percent"])
            self.assertIsNone(decoded["temperatures"]["package_c"])
            self.assertIsNone(decoded["docker"]["containers"])
        finally:
            mon._gpu_metrics = orig_gpu
            mon._battery_metrics = orig_bats
            mon._docker_status = orig_dock
            mon._temperatures = orig_temps

    def test_10_performance_profile_and_thermal_metrics(self) -> None:
        import importlib.util
        spec = importlib.util.spec_from_file_location("ipad_display", str(REPO_ROOT / "host" / "ipad-display.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        for prof_name in ("performance", "ultra", "balanced", "battery", "original"):
            self.assertIn(prof_name, mod.PROFILES)
        self.assertEqual(mod.PROFILES["performance"]["width"], 1024)
        self.assertEqual(mod.PROFILES["performance"]["height"], 768)
        self.assertTrue(mod.PROFILES["performance"]["adaptive"])
        self.assertLessEqual(mod.PROFILES["performance"]["quality"], 60)
        # Thermal reader returns float in reasonable C range or None without crashing
        temp_c = mod.read_cpu_pkg_temp_c()
        if temp_c is not None:
            self.assertGreater(temp_c, 10.0)
            self.assertLess(temp_c, 120.0)
        # Hub rejects unknown display profile cleanly with 400
        bad_prof = b'{"profile":"nonexistent"}'
        st_bad, _, _ = self.router.handle("POST", "/api/v1/display/profile", self._signed_headers("POST", "/api/v1/display/profile", bad_prof), bad_prof)
        self.assertEqual(st_bad, 400)

    def test_11_retina_tile_encoder_protocol_and_scale(self) -> None:
        import importlib.util, struct, zlib
        spec = importlib.util.spec_from_file_location("ipad_display", str(REPO_ROOT / "host" / "ipad-display.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)

        for rname in ("retina", "retina-performance"):
            self.assertIn(rname, mod.PROFILES)
            self.assertEqual(mod.PROFILES[rname]["width"], 2048)
            self.assertEqual(mod.PROFILES[rname]["height"], 1536)
            self.assertTrue(mod.PROFILES[rname]["tile"])

        # Test TileEncoder keyframe -> static skip -> incremental lossless Zlib tile update -> full-screen switch
        W, H = 2048, 1536
        for tsz in (128, 256, 512):
            enc = mod.TileEncoder(W, H, tile_size=tsz, subsampling=0)
            frame0 = bytearray(W * H * 4)
            # First frame is always a full JPEG keyframe (is_tile=False)
            res0 = enc.encode_frame(bytes(frame0), quality=80)
            self.assertIsNotNone(res0)
            self.assertFalse(res0[0])
            self.assertEqual(res0[1][:2], b"\xff\xd8")

            # Identical frame emits None (zero bandwidth idle)
            self.assertIsNone(enc.encode_frame(bytes(frame0), quality=80))

            # Modify a small crisp text block inside tile (0, 0)
            frame1 = bytearray(frame0)
            for y in range(16, 48):
                for x in range(16, 112):
                    off = (y * W + x) * 4
                    frame1[off] = 242; frame1[off + 1] = 248; frame1[off + 2] = 250
            res1 = enc.encode_frame(bytes(frame1), quality=80)
            self.assertIsNotNone(res1)
            is_tile, payload = res1
            self.assertTrue(is_tile)
            seq, flags, count = struct.unpack(">IHH", payload[:8])
            self.assertGreaterEqual(count, 1)
            tx, ty, tw, th, codec, _res, dlen = struct.unpack(">HHHHBBI", payload[8:22])
            self.assertEqual((tx, ty, tw, th), (0, 0, tsz, tsz))
            self.assertEqual(codec, 1) # Zlib lossless for crisp low-complexity text
            raw_tile = zlib.decompress(payload[22:22 + dlen])
            self.assertEqual(len(raw_tile), tsz * tsz * 4)

        # Hub scale endpoint validation
        sc_body = b'{"scale":150}'
        st_sc, _, body_sc = self.router.handle("POST", "/api/v1/display/scale", self._signed_headers("POST", "/api/v1/display/scale", sc_body), sc_body)
        self.assertEqual(st_sc, 200)
        self.assertEqual(json.loads(body_sc.decode("utf-8"))["scale"], 1.5)

    def test_12_v041_retina_defaults_migration_and_scales(self) -> None:
        from unittest import mock
        from link_core.config import CONFIG_DIR, format_scale, load_config, save_config, update_stream_conf

        cfg_path = CONFIG_DIR / "config.json"
        sc_path = CONFIG_DIR / "stream.conf"
        orig_cfg = cfg_path.read_text(encoding="utf-8") if cfg_path.is_file() else None
        orig_sc = sc_path.read_text(encoding="utf-8") if sc_path.is_file() else None
        try:
            # 1. Legacy v0.4.0/v0.2 config without v041_migrated upgrades implicit balanced/2.0 -> retina/1.25
            legacy = {
                "display": {"profile": "balanced", "mode": "extend", "width": 1024, "height": 768, "scale": 2.0}
            }
            cfg_path.write_text(json.dumps(legacy), encoding="utf-8")
            sc_path.write_text("LINK_PROFILE=balanced\nLINK_SCALE=2.0\n", encoding="utf-8")
            migrated = load_config()
            self.assertTrue(migrated["v041_migrated"])
            self.assertEqual(migrated["display"]["profile"], "retina")
            self.assertEqual(migrated["display"]["width"], 2048)
            self.assertEqual(migrated["display"]["height"], 1536)
            self.assertEqual(migrated["display"]["scale"], 1.25)

            # 2. Manual overrides persist cleanly across subsequent load_config() reloads
            migrated["display"]["profile"] = "balanced"
            migrated["display"]["profile_manual"] = True
            migrated["display"]["scale"] = 1.75
            migrated["display"]["scale_manual"] = True
            save_config(migrated)
            update_stream_conf({"LINK_PROFILE": "balanced", "LINK_SCALE": format_scale(1.75)})
            reloaded = load_config()
            self.assertEqual(reloaded["display"]["profile"], "balanced")
            self.assertEqual(reloaded["display"]["scale"], 1.75)

            # 3. Supported scaling presets 100/125/150/175/200 and unsupported rejection without silent fallback
            with mock.patch.object(HubRouter, "check_mutter_scale_support", return_value=(True, [1.0, 1.25, 1.5, 1.75, 2.0], "")):
                for pct, expected in ((100, 1.0), (125, 1.25), (150, 1.5), (175, 1.75), (200, 2.0)):
                    b = json.dumps({"scale": pct}).encode("utf-8")
                    st, _, out = self.router.handle("POST", "/api/v1/display/scale", self._signed_headers("POST", "/api/v1/display/scale", b), b)
                    self.assertEqual(st, 200)
                    self.assertEqual(json.loads(out.decode("utf-8"))["scale"], expected)

            b_bad = b'{"scale":133}'
            st_bad, _, _ = self.router.handle("POST", "/api/v1/display/scale", self._signed_headers("POST", "/api/v1/display/scale", b_bad), b_bad)
            self.assertEqual(st_bad, 400)

            with mock.patch.object(HubRouter, "check_mutter_scale_support", return_value=(False, [1.0, 2.0], "Scale 125% is not supported by Mutter")):
                b_125 = b'{"scale":125}'
                st_unsup, _, body_unsup = self.router.handle("POST", "/api/v1/display/scale", self._signed_headers("POST", "/api/v1/display/scale", b_125), b_125)
                self.assertEqual(st_unsup, 409)
                parsed_u = json.loads(body_unsup.decode("utf-8"))
                self.assertFalse(parsed_u["ok"])
                self.assertIn("not supported", parsed_u["error"])

            # 4. SystemMonitor reports display metrics (physical, logical, scale, stream res)
            snap = SystemMonitor().snapshot()
            self.assertIn("display", snap)
            self.assertIn("stream_width", snap["display"])
            self.assertIn("virtual_logical_width", snap["display"])
            self.assertIn("configured_scale", snap["display"])

            # 5. GNOME dock extension reserves per-monitor struts ONLY for Meta-* virtual monitor and yields on fullscreen
            ext_js = (REPO_ROOT / "extensions" / "ipad-dock@local" / "extension.js").read_text(encoding="utf-8")
            self.assertIn("affectsStruts: true", ext_js)
            self.assertIn("get_monitor_for_connector", ext_js)
            self.assertIn("Meta-", ext_js)
            self.assertIn("virtualMon.inFullscreen", ext_js)
            self.assertIn("_clearStrut", ext_js)
        finally:
            if orig_cfg is not None:
                cfg_path.write_text(orig_cfg, encoding="utf-8")
            else:
                cfg_path.unlink(missing_ok=True)
            if orig_sc is not None:
                sc_path.write_text(orig_sc, encoding="utf-8")
            else:
                sc_path.unlink(missing_ok=True)

    def test_13_tile_sync_resync_and_nul_byte_c_diff(self) -> None:
        import argparse, importlib.util, struct
        spec = importlib.util.spec_from_file_location("ipad_display", str(REPO_ROOT / "host" / "ipad-display.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)

        W, H = 2048, 1536
        enc = mod.TileEncoder(W, H, tile_size=256, subsampling=0)
        # All-zero BGRx initial frame followed by single change after NUL-heavy frame tests c_char_p binary safety
        f0 = bytearray(W * H * 4)
        res0 = enc.encode_frame(bytes(f0), quality=82)
        self.assertIsNotNone(res0)
        self.assertFalse(res0[0])  # Full keyframe first
        self.assertEqual(enc.seq, 0)

        # Sequential incremental tile batch numbers (1, 2) for dropped-tile gap detection
        f1 = bytearray(f0)
        f1[100] = 200
        res1 = enc.encode_frame(bytes(f1), quality=82)
        self.assertTrue(res1[0])
        self.assertEqual(struct.unpack(">I", res1[1][:4])[0], 1)

        f2 = bytearray(f1)
        f2[2048 * 4 * 300 + 500] = 180
        res2 = enc.encode_frame(bytes(f2), quality=82)
        self.assertTrue(res2[0])
        self.assertEqual(struct.unpack(">I", res2[1][:4])[0], 2)

        # Simulated stationary-desktop req_sync must set resync_requested and re-emit a full keyframe from TileEncoder snapshot
        args = argparse.Namespace(
            quality=None, fps=None, width=None, height=None,
            profile="retina", mode="extend", tile_size=256,
            force_codec="auto", adaptive=None, wifi=False,
            wifi_port=8765, benchmark=0.0,
        )
        eng = mod.DisplayEngine(args)
        eng.tile_encoder.encode_frame(bytes(f2), quality=82)
        self.assertTrue(eng.tile_encoder.has_snapshot())
        self.assertIsNone(eng.tile_encoder.encode_frame(bytes(f2), quality=82))
        eng.handle_control_line("req_sync")
        self.assertTrue(eng.resync_requested)
        res_sync = eng.tile_encoder.encode_snapshot_keyframe(quality=82)
        self.assertIsNotNone(res_sync)
        self.assertFalse(res_sync[0])  # Full keyframe guaranteed on stationary screen!
        self.assertEqual(eng.tile_encoder.seq, 0)

        # Verify iOS StreamClient & IPSGLCanvas base-frame synchronization & dual-core guards
        sc_src = (REPO_ROOT / "ios" / "StreamClient.m").read_text(encoding="utf-8")
        gl_src = (REPO_ROOT / "ios" / "IPSGLCanvas.m").read_text(encoding="utf-8")
        self.assertIn("_lastAcceptedTileWireSeq", sc_src)
        self.assertIn("_wireHasKeyframe", sc_src)
        self.assertIn("requestResyncThrottled", sc_src)
        self.assertIn("_hasValidBaseFrame", gl_src)
        self.assertIn("_completedCommits", sc_src)
        self.assertIn("dispatch_group_notify", sc_src)

    def test_14_v050_lz4_solid_keyframe_and_parallel_encode(self) -> None:
        import ctypes, importlib.util, shutil, struct, subprocess
        spec = importlib.util.spec_from_file_location("ipad_display", str(REPO_ROOT / "host" / "ipad-display.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)

        W, H = 2048, 1536
        enc = mod.TileEncoder(
            W, H, tile_size=256, subsampling=2,
            supports_lz4=True, supports_solid=True, supports_kf_tiles=True,
        )
        # Compile IPSLZ4.c on Linux to verify bit-identical wire compatibility with iOS LZ4 decoder
        lz4_so = TMP_ROOT / "libipslz4.so"
        if shutil.which("gcc"):
            subprocess.run(
                ["gcc", "-O3", "-shared", "-fPIC", str(REPO_ROOT / "ios" / "IPSLZ4.c"), "-o", str(lz4_so)],
                check=True,
            )
            lz4_lib = ctypes.CDLL(str(lz4_so))
            lz4_lib.IPS_LZ4_decompress_safe.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int, ctypes.c_int]
            lz4_lib.IPS_LZ4_decompress_safe.restype = ctypes.c_int
        else:
            lz4_lib = None

        # 1. Keyframe on blank screen with solid + kf_tiles emits a K_BATCH_KF batch of 48 solid 4-byte tiles
        f0 = bytearray(b"\x22\x33\x44\xff" * (W * H))
        mv0 = memoryview(f0)
        res0 = enc.encode_frame(mv0, quality=80)
        self.assertIsNotNone(res0)
        self.assertTrue(res0[0])  # Tile batch keyframe!
        seq0, flags0, count0 = struct.unpack(">IHH", res0[1][:8])
        self.assertEqual(seq0, 0)
        self.assertEqual(flags0, mod.K_BATCH_KF)
        self.assertEqual(count0, enc.total_tiles)
        # Inspect first tile: codec == 4 (Solid) with 4-byte BGRx color
        x0, y0, tw, th, codec0, _pad, plen0 = struct.unpack(">HHHHBBI", res0[1][8:22])
        self.assertEqual((x0, y0, tw, th, codec0, plen0), (0, 0, 256, 256, 4, 4))
        self.assertEqual(res0[1][22:26], b"\x22\x33\x44\xff")

        # 2. Text-like sparse UI delta across 2 tiles -> LZ4 codec == 3, round-tripped through IPSLZ4.c
        f1 = bytearray(f0)
        for row in range(10, 40):
            off = row * W * 4 + 20 * 4
            f1[off:off + 80] = b"\xee\xee\xee\xff" * 20
        for row in range(300, 340):
            off = row * W * 4 + 600 * 4
            f1[off:off + 120] = b"\x11\xaa\xdd\xff" * 30
        res1 = enc.encode_frame(memoryview(f1), quality=80)
        self.assertIsNotNone(res1)
        self.assertTrue(res1[0])
        seq1, flags1, count1 = struct.unpack(">IHH", res1[1][:8])
        self.assertEqual(seq1, 1)
        self.assertEqual(flags1, 0)
        self.assertEqual(count1, 2)
        pos = 8
        saw_lz4 = False
        for _ in range(count1):
            tx0, ty0, ttw, tth, tcodec, _tpad, tplen = struct.unpack(">HHHHBBI", res1[1][pos:pos + 14])
            payload = res1[1][pos + 14:pos + 14 + tplen]
            pos += 14 + tplen
            if enc.has_lz4:
                self.assertEqual(tcodec, 3)
                saw_lz4 = True
                if lz4_lib is not None:
                    out_buf = ctypes.create_string_buffer(ttw * tth * 4)
                    dec_len = lz4_lib.IPS_LZ4_decompress_safe(payload, out_buf, len(payload), ttw * tth * 4)
                    self.assertEqual(dec_len, ttw * tth * 4)
                    # Verify decoded top line matches f1
                    expected_row = bytes(f1[(ty0 * W + tx0) * 4:(ty0 * W + tx0 + ttw) * 4])
                    self.assertEqual(out_buf.raw[:ttw * 4], expected_row)
        if enc.has_lz4:
            self.assertTrue(saw_lz4)

        # 3. Stationary snapshot re-keyframe works via memoryview/ctypes prev_buf with zero corruption
        snap = enc.encode_snapshot_keyframe(quality=80)
        self.assertIsNotNone(snap)
        self.assertTrue(snap[0])
        sseq, sflags, scount = struct.unpack(">IHH", snap[1][:8])
        self.assertEqual((sseq, sflags, scount), (0, mod.K_BATCH_KF, enc.total_tiles))
        enc.close()

    def test_15_v051_spotify_mpris_artwork_and_actions(self) -> None:
        from link_core.spotify_service import SpotifyService

        # 1. Verify not-running state cleanly reported when no MPRIS bus name exists
        class EmptyBus:
            def list_names(self):
                return ["org.freedesktop.DBus"]

        orig_factory = self.router.spotify._bus_factory
        try:
            self.router.spotify._bus_factory = lambda: EmptyBus()
            st_off, _, body_off = self.router.handle(
                "GET", "/api/v1/spotify/status", self._signed_headers("GET", "/api/v1/spotify/status"), b""
            )
            self.assertEqual(st_off, 200)
            parsed_off = json.loads(body_off.decode("utf-8"))
            self.assertTrue(parsed_off["ok"])
            self.assertFalse(parsed_off["running"])

            # 2. Verify active MPRIS metadata, artwork fetch, auth enforcement, seek/shuffle/repeat/volume
            art_file = TMP_ROOT / "cover.png"
            png_magic = b"\x89PNG\r\n\x1a\n" + b"\x00" * 32
            art_file.write_bytes(png_magic)

            state = {
                "PlaybackStatus": "Playing",
                "Position": 42_000_000,
                "Volume": 0.65,
                "Shuffle": False,
                "LoopStatus": "None",
                "CanSeek": True,
                "CanPlay": True,
                "CanPause": True,
                "CanGoNext": True,
                "CanGoPrevious": True,
                "Metadata": {
                    "xesam:title": "Midnight Royal",
                    "xesam:artist": ["A. R. Composer", "Studio"],
                    "xesam:album": "Chamber Sessions",
                    "mpris:artUrl": art_file.as_uri(),
                    "mpris:length": 180_000_000,
                    "mpris:trackid": "/com/spotify/track/abc123",
                },
            }
            calls = []

            class FakeBus:
                def list_names(self):
                    return ["org.freedesktop.DBus", "org.mpris.MediaPlayer2.spotify"]

                def get_object(self, _name, _path):
                    return object()

            orig_get_ifaces = self.router.spotify._get_interfaces

            class FakeProps:
                def GetAll(self, _iface):
                    return dict(state)

                def Get(self, _iface, prop):
                    return state[prop]

                def Set(self, _iface, prop, val):
                    state[prop] = val
                    calls.append(("Set", prop, val))

            class FakePlayer:
                def PlayPause(self):
                    state["PlaybackStatus"] = "Paused" if state["PlaybackStatus"] == "Playing" else "Playing"
                    calls.append(("PlayPause",))

                def Next(self):
                    calls.append(("Next",))

                def Previous(self):
                    calls.append(("Previous",))

                def SetPosition(self, tid, pos_us):
                    state["Position"] = int(pos_us)
                    calls.append(("SetPosition", str(tid), int(pos_us)))

            class FakeRoot:
                def Raise(self):
                    calls.append(("Raise",))

            self.router.spotify._bus_factory = lambda: FakeBus()
            self.router.spotify._get_interfaces = lambda _b, _n: (FakeProps(), FakePlayer(), FakeRoot())

            try:
                st_on, _, body_on = self.router.handle(
                    "GET", "/api/v1/spotify/status", self._signed_headers("GET", "/api/v1/spotify/status"), b""
                )
                self.assertEqual(st_on, 200)
                j_on = json.loads(body_on.decode("utf-8"))
                self.assertTrue(j_on["running"])
                self.assertEqual(j_on["title"], "Midnight Royal")
                self.assertEqual(j_on["artist"], "A. R. Composer, Studio")
                self.assertEqual(j_on["album"], "Chamber Sessions")
                self.assertAlmostEqual(j_on["position_s"], 42.0, places=1)
                self.assertAlmostEqual(j_on["duration_s"], 180.0, places=1)
                self.assertTrue(j_on["supported_seek"])
                self.assertTrue(j_on["supported_shuffle"])
                self.assertTrue(j_on["supported_repeat"])
                self.assertTrue(j_on["supported_volume"])

                # Artwork endpoint requires auth and serves valid PNG
                st_unauth, _, _ = self.router.handle("GET", "/api/v1/spotify/artwork", {}, b"")
                self.assertEqual(st_unauth, 401)
                st_art, hdrs_art, art_data = self.router.handle(
                    "GET", "/api/v1/spotify/artwork", self._signed_headers("GET", "/api/v1/spotify/artwork"), b""
                )
                self.assertEqual(st_art, 200)
                self.assertEqual(hdrs_art["Content-Type"], "image/png")
                self.assertEqual(art_data, png_magic)

                # Actions: play_pause, seek, shuffle, repeat, volume
                for payload in (
                    {"action": "play_pause"},
                    {"action": "seek", "position_s": 95.5},
                    {"action": "shuffle", "value": True},
                    {"action": "repeat"},
                    {"action": "volume", "level": 0.42},
                ):
                    raw_b = json.dumps(payload).encode("utf-8")
                    st_a, _, b_a = self.router.handle(
                        "POST", "/api/v1/spotify/action", self._signed_headers("POST", "/api/v1/spotify/action", raw_b), raw_b
                    )
                    self.assertEqual(st_a, 200)
                    res_a = json.loads(b_a.decode("utf-8"))
                    self.assertTrue(res_a["ok"])

                self.assertEqual(state["PlaybackStatus"], "Paused")
                self.assertEqual(state["Position"], 95_500_000)
                self.assertTrue(bool(state["Shuffle"]))
                self.assertEqual(str(state["LoopStatus"]), "Playlist")
                self.assertAlmostEqual(float(state["Volume"]), 0.42, places=2)
            finally:
                self.router.spotify._get_interfaces = orig_get_ifaces
        finally:
            self.router.spotify._bus_factory = orig_factory

        # 3. Verify Spotify VC lifecycle & Royal Glass cleanup on iOS side
        sp_src = (REPO_ROOT / "ios" / "IPSSpotifyVC.m").read_text(encoding="utf-8")
        self.assertIn("stopTimersAndReleaseArtwork", sp_src)
        self.assertIn("_artworkView.image = nil", sp_src)
        self.assertIn("/api/v1/spotify/status", sp_src)
        self.assertIn("/api/v1/spotify/launch", sp_src)

    def test_16_v051_cursor_mapping_scaling_and_trackpad_parity(self) -> None:
        import importlib.util
        spec = importlib.util.spec_from_file_location("ipad_display", str(REPO_ROOT / "host" / "ipad-display.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)

        # 1. Verify Extend coordinate pass-through & off-screen clamp across 100%-200% scaling
        self.assertEqual(mod.map_monitor_cursor_to_stream(5000, 2500, "extend", 2048, 1536), (5000, 2500))
        self.assertEqual(mod.map_monitor_cursor_to_stream(-1, -1, "extend", 2048, 1536), (-1, -1))

        # 2. Verify Mirror 16:10 laptop (2880x1800) inside 4:3 iPad (2048x1536) letterbox forward mapping
        # src_ar=1.6, dst_ar=1.3333 -> ch = 1.3333/1.6 = 0.83333, y0 = 0.08333 -> ny=0 maps to 833, ny=10000 maps to 9167
        mx_top, my_top = mod.map_monitor_cursor_to_stream(5000, 0, "mirror", 2048, 1536, 2880.0, 1800.0)
        mx_bot, my_bot = mod.map_monitor_cursor_to_stream(5000, 10000, "mirror", 2048, 1536, 2880.0, 1800.0)
        self.assertEqual(mx_top, 5000)
        self.assertEqual(mx_bot, 5000)
        self.assertAlmostEqual(my_top, 833, delta=2)
        self.assertAlmostEqual(my_bot, 9167, delta=2)

        # 3. Verify sprite pixel scaling across 100%, 125%, 150%, 175%, 200% scaling levels
        for pct, touch_w in ((100, 2048.0), (125, 1638.4), (150, 1365.3), (175, 1170.3), (200, 1024.0)):
            shx, shy, sw, sh = mod.scale_cursor_sprite_metrics(4, 3, 24, 24, 1.0, 2048, touch_w)
            expected = round(24 * (2048.0 / touch_w))
            self.assertEqual((sw, sh), (expected, expected), f"scale={pct}%")
            self.assertGreaterEqual(shx, 0)
            self.assertGreaterEqual(shy, 0)

        # 4. Verify GNOME extension D-Bus cursor export, iOS cursor cap & 1.0x 60 Hz trackpad parity
        ext_js = (REPO_ROOT / "extensions" / "ipad-dock@local" / "extension.js").read_text(encoding="utf-8")
        sc_src = (REPO_ROOT / "ios" / "StreamClient.m").read_text(encoding="utf-8")
        vc_src = (REPO_ROOT / "ios" / "IPSViewController.m").read_text(encoding="utf-8")
        inp_src = (REPO_ROOT / "ios" / "IPSInputVC.m").read_text(encoding="utf-8")
        self.assertIn("com.shuraim.Link.Dock", ext_js)
        self.assertIn("StartCursorPush", ext_js)
        self.assertIn("cap=tiles,lz4,solid,kf,cursor", sc_src)
        self.assertIn("IPSCreateDefaultCursorCGImage", vc_src)
        self.assertIn("_sensitivity = 1.0;", inp_src)
        self.assertIn("now - _lastSend < 0.016", inp_src)


if __name__ == "__main__":
    unittest.main(verbosity=2)
