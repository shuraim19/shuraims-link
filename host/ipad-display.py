#!/usr/bin/python3
"""LINK by Shuraim v0.5.1 — Maximum Performance Native Retina Display Engine & 60 Hz Cursor Pipeline."""

import argparse
import base64
import ctypes
import dbus
import gi
import io
import json
import os
import secrets
import shutil
import signal
import socket
import struct
import subprocess
import sys
import threading
import time
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import parse_qs, urlparse

from dbus.mainloop.glib import DBusGMainLoop
from PIL import Image

gi.require_version("Gst", "1.0")
from gi.repository import Gst, GLib

sys.path.insert(0, str(Path(__file__).resolve().parent))
from link_core.auth import AuthManager, hmac_proof
from link_core.config import get_logger
from link_core.input_controller import BTN_LEFT, BTN_MIDDLE, BTN_RIGHT, KEYSYMS

K_CONTROL_FLAG = 0x80000000
K_TILE_FLAG    = 0x40000000
K_BATCH_KF     = 0x0001

PROFILES: Dict[str, Dict[str, Any]] = {
    "retina":             {"width": 2048, "height": 1536, "quality": 80, "fps": 60, "adaptive": True,  "min_q": 44, "max_q": 92, "tile": True,  "tile_size": 256, "subsampling": 0},
    "retina-performance": {"width": 2048, "height": 1536, "quality": 66, "fps": 60, "adaptive": True,  "min_q": 38, "max_q": 84, "tile": True,  "tile_size": 256, "subsampling": 2},
    "performance":        {"width": 1024, "height": 768,  "quality": 56, "fps": 60, "adaptive": True,  "min_q": 34, "max_q": 72, "tile": False, "tile_size": 0,   "subsampling": 2},
    "ultra":              {"width": 1280, "height": 960,  "quality": 74, "fps": 45, "adaptive": True,  "min_q": 46, "max_q": 84, "tile": False, "tile_size": 0,   "subsampling": 2},
    "balanced":           {"width": 1024, "height": 768,  "quality": 60, "fps": 45, "adaptive": True,  "min_q": 38, "max_q": 75, "tile": False, "tile_size": 0,   "subsampling": 2},
    "battery":            {"width": 1024, "height": 768,  "quality": 45, "fps": 30, "adaptive": True,  "min_q": 28, "max_q": 58, "tile": False, "tile_size": 0,   "subsampling": 2},
    "original":           {"width": 1024, "height": 768,  "quality": 60, "fps": 0,  "adaptive": False, "min_q": 60, "max_q": 60, "tile": False, "tile_size": 0,   "subsampling": 2},
}


def read_cpu_pkg_temp_c() -> Optional[float]:
    """Read Linux thermal_zone max temperature in Celsius safely (None if unavailable)."""
    best: Optional[float] = None
    try:
        for p in Path("/sys/class/thermal").glob("thermal_zone*/temp"):
            try:
                val = int(p.read_text().strip()) / 1000.0
                if 10.0 < val < 120.0 and (best is None or val > best):
                    best = val
            except (OSError, ValueError):
                continue
    except OSError:
        pass
    return round(best, 1) if best is not None else None


def find_primary_monitor_info() -> Tuple[Optional[str], Optional[float], Optional[float], Optional[float], Optional[float]]:
    """Return (connector, logical_w, logical_h, phys_w, phys_h) of primary physical monitor for mirror mode."""
    try:
        bus = dbus.SessionBus()
        cfg = dbus.Interface(
            bus.get_object("org.gnome.Mutter.DisplayConfig", "/org/gnome/Mutter/DisplayConfig"),
            "org.gnome.Mutter.DisplayConfig",
        )
        _serial, monitors, logical, props = cfg.GetCurrentState()
        physical = {str(m[0][0]): m for m in monitors}
        layout_mode = int(props.get("layout-mode", 1))

        def dims_for(l: Any) -> Tuple[str, float, float, float, float]:
            conn = str(l[5][0][0])
            cur = next(m for m in physical[conn][1] if m[-1].get("is-current", False))
            pw, ph = float(cur[1]), float(cur[2])
            if int(l[3]) % 2 == 1:
                pw, ph = ph, pw
            if layout_mode == 1:
                scale = float(l[2]) or 1.0
                return conn, pw / scale, ph / scale, pw, ph
            return conn, pw, ph, pw, ph

        for l in logical:
            conn = str(l[5][0][0])
            vendor = str(l[5][0][1])
            if vendor != "MetaVendor" and not conn.startswith("Meta-") and bool(l[4]):
                return dims_for(l)
        for l in logical:
            conn = str(l[5][0][0])
            if not conn.startswith("Meta-"):
                return dims_for(l)
    except Exception:
        pass
    return None, None, None, None, None


def read_virtual_logical_dims(fallback_w: float, fallback_h: float) -> Tuple[float, float, float]:
    """Return (logical_w, logical_h, scale) of Mutter's active Meta-* virtual display."""
    try:
        bus = dbus.SessionBus()
        cfg = dbus.Interface(
            bus.get_object("org.gnome.Mutter.DisplayConfig", "/org/gnome/Mutter/DisplayConfig"),
            "org.gnome.Mutter.DisplayConfig",
        )
        _serial, monitors, logical, props = cfg.GetCurrentState()
        physical = {str(m[0][0]): m for m in monitors}
        layout_mode = int(props.get("layout-mode", 1))
        for l in logical:
            conn = str(l[5][0][0])
            vendor = str(l[5][0][1])
            if vendor == "MetaVendor" or conn.startswith("Meta-"):
                cur = next(m for m in physical[conn][1] if m[-1].get("is-current", False))
                pw, ph = float(cur[1]), float(cur[2])
                if int(l[3]) % 2 == 1:
                    pw, ph = ph, pw
                sc = float(l[2]) or 1.0
                if layout_mode == 1:
                    return pw / sc, ph / sc, sc
                return pw, ph, sc
    except Exception:
        pass
    return fallback_w, fallback_h, 1.0


def map_monitor_cursor_to_stream(
    nx10k: int,
    ny10k: int,
    mode: str,
    stream_w: int,
    stream_h: int,
    src_w: float = 0.0,
    src_h: float = 0.0,
) -> Tuple[int, int]:
    """Map monitor-normalized cursor (0..10000) into stream-frame normalized coordinates (matching mirror letterboxing)."""
    if nx10k < 0 or ny10k < 0:
        return -1, -1
    nx = max(0.0, min(1.0, float(nx10k) / 10000.0))
    ny = max(0.0, min(1.0, float(ny10k) / 10000.0))
    if mode == "mirror" and src_w > 0.0 and src_h > 0.0 and stream_w > 0 and stream_h > 0:
        src_ar = float(src_w) / float(src_h)
        dst_ar = float(stream_w) / float(stream_h)
        if src_ar > dst_ar + 0.005:
            ch = dst_ar / src_ar
            y0 = (1.0 - ch) * 0.5
            ny = y0 + ny * ch
        elif src_ar < dst_ar - 0.005:
            cw = src_ar / dst_ar
            x0 = (1.0 - cw) * 0.5
            nx = x0 + nx * cw
    return max(0, min(10000, int(round(nx * 10000.0)))), max(0, min(10000, int(round(ny * 10000.0))))


def scale_cursor_sprite_metrics(
    hx: int,
    hy: int,
    w: int,
    h: int,
    cscale: float,
    stream_w: int,
    touch_w: float,
) -> Tuple[int, int, int, int]:
    """Convert compositor cursor sprite metrics into target stream physical pixels across 100-200% scaling."""
    cs = max(0.5, float(cscale))
    mon_scale = float(stream_w) / max(1.0, float(touch_w))
    ratio = mon_scale / cs
    sw = max(1, int(round(w * ratio)))
    sh = max(1, int(round(h * ratio)))
    shx = max(0, min(sw - 1, int(round(hx * ratio))))
    shy = max(0, min(sh - 1, int(round(hy * ratio))))
    return shx, shy, sw, sh


class _PyBuffer(ctypes.Structure):
    _fields_ = [
        ("buf", ctypes.c_void_p),
        ("obj", ctypes.py_object),
        ("len", ctypes.c_ssize_t),
        ("itemsize", ctypes.c_ssize_t),
        ("readonly", ctypes.c_int),
        ("ndim", ctypes.c_int),
        ("format", ctypes.c_char_p),
        ("shape", ctypes.POINTER(ctypes.c_ssize_t)),
        ("strides", ctypes.POINTER(ctypes.c_ssize_t)),
        ("suboffsets", ctypes.POINTER(ctypes.c_ssize_t)),
        ("internal", ctypes.c_void_p),
    ]


class TileEncoder:
    """Zero-copy C dirty-tile scanner + Solid RLE / LZ4 / Zlib + 4-thread parallel JPEG engine."""

    def __init__(
        self,
        width: int,
        height: int,
        tile_size: int = 256,
        subsampling: int = 0,
        supports_lz4: bool = False,
        supports_solid: bool = False,
        supports_kf_tiles: bool = False,
    ) -> None:
        self.width = width
        self.height = height
        self.tile_size = tile_size if tile_size in (128, 256, 512) else 256
        self.subsampling = subsampling
        self.cols = (width + self.tile_size - 1) // self.tile_size
        self.rows = (height + self.tile_size - 1) // self.tile_size
        self.total_tiles = self.cols * self.rows
        self.lib = self._load_native()
        self.has_lz4 = bool(self.lib is not None and self.lib.lz4_available() == 1)
        self.supports_lz4 = supports_lz4 and self.has_lz4
        self.supports_solid = supports_solid
        self.supports_kf_tiles = supports_kf_tiles

        self.frame_bytes = width * height * 4
        self._prev_buf = (ctypes.c_ubyte * self.frame_bytes)()
        self._has_prev = False
        self.seq = 0
        self.need_keyframe = True
        self.last_codec_label = "Tile+LZ4/JPEG" if self.supports_lz4 else "Tile+Zlib/JPEG"
        self.last_dirty_pct = 0.0
        self._lock = threading.Lock()
        self._pool = ThreadPoolExecutor(max_workers=4, thread_name_prefix="tile-enc")

        # Preallocated ctypes scratch arrays
        max_tiles = max(512, self.total_tiles + 8)
        self._idx_arr = (ctypes.c_uint16 * max_tiles)()
        self._comp_arr = (ctypes.c_uint8 * max_tiles)()
        max_raw = self.tile_size * self.tile_size * 4
        max_rgb = self.tile_size * self.tile_size * 3
        self._scratch_raw = (ctypes.c_ubyte * max_raw)()
        self._out_comp = (ctypes.c_ubyte * (max_raw + 8192))()
        self._worker_rgb = [(ctypes.c_ubyte * max_rgb)() for _ in range(4)]

    def set_capabilities(self, lz4: bool = False, solid: bool = False, kf_tiles: bool = False) -> None:
        with self._lock:
            self.supports_lz4 = bool(lz4 and self.has_lz4)
            self.supports_solid = bool(solid)
            self.supports_kf_tiles = bool(kf_tiles)

    def close(self) -> None:
        try:
            self._pool.shutdown(wait=False)
        except Exception:
            pass

    def _load_native(self) -> Optional[ctypes.CDLL]:
        c_src = Path(__file__).resolve().parent / "link_tile.c"
        if not c_src.exists():
            return None
        cache_dir = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "shuraims-link"
        cache_dir.mkdir(parents=True, exist_ok=True)
        so_path = cache_dir / "liblinktile.so"
        try:
            if not so_path.exists() or c_src.stat().st_mtime > so_path.stat().st_mtime:
                if shutil.which("gcc"):
                    subprocess.run(
                        ["gcc", "-O3", "-shared", "-fPIC", str(c_src), "-lz", "-ldl", "-o", str(so_path)],
                        check=True,
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                        timeout=15,
                    )
            if so_path.exists():
                lib = ctypes.CDLL(str(so_path))
                lib.lz4_available.argtypes = []
                lib.lz4_available.restype = ctypes.c_int
                lib.diff_bgrx_tiles.argtypes = [
                    ctypes.c_void_p, ctypes.c_void_p,
                    ctypes.c_int, ctypes.c_int, ctypes.c_int,
                    ctypes.POINTER(ctypes.c_uint16), ctypes.POINTER(ctypes.c_uint8), ctypes.c_int,
                ]
                lib.diff_bgrx_tiles.restype = ctypes.c_int
                lib.compress_tile_lz4.argtypes = [
                    ctypes.c_void_p, ctypes.c_int,
                    ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                    ctypes.POINTER(ctypes.c_ubyte), ctypes.POINTER(ctypes.c_ubyte), ctypes.c_int,
                ]
                lib.compress_tile_lz4.restype = ctypes.c_int
                lib.compress_tile_zlib.argtypes = [
                    ctypes.c_void_p, ctypes.c_int,
                    ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                    ctypes.POINTER(ctypes.c_ubyte), ctypes.POINTER(ctypes.c_ubyte), ctypes.c_int,
                ]
                lib.compress_tile_zlib.restype = ctypes.c_int
                lib.extract_tile_bgrx.argtypes = [
                    ctypes.c_void_p, ctypes.c_int,
                    ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                    ctypes.POINTER(ctypes.c_ubyte),
                ]
                lib.extract_tile_bgrx.restype = ctypes.c_int
                lib.extract_tile_rgb.argtypes = [
                    ctypes.c_void_p, ctypes.c_int,
                    ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                    ctypes.POINTER(ctypes.c_ubyte),
                ]
                lib.extract_tile_rgb.restype = ctypes.c_int
                lib.copy_bgrx_frame_dirty.argtypes = [
                    ctypes.c_void_p, ctypes.c_void_p,
                    ctypes.c_int, ctypes.c_int, ctypes.c_int,
                    ctypes.POINTER(ctypes.c_uint16), ctypes.c_int,
                ]
                lib.copy_bgrx_frame_dirty.restype = ctypes.c_int
                return lib
        except Exception:
            pass
        return None

    def reset(self, keep_prev_snapshot: bool = False) -> None:
        with self._lock:
            if not keep_prev_snapshot:
                self._has_prev = False
            self.seq = 0
            self.need_keyframe = True

    def has_snapshot(self) -> bool:
        with self._lock:
            return self._has_prev

    def encode_snapshot_keyframe(self, quality: int, force_codec: str = "auto") -> Optional[Tuple[bool, bytes]]:
        """Encode current persistent C prev_buf immediately as a fresh keyframe (for stationary req_sync)."""
        with self._lock:
            if not self._has_prev:
                return None
            self.need_keyframe = True
        return self.encode_frame(self._prev_buf, quality, force_codec)

    def _encode_jpeg_image(self, im: Image.Image, quality: int, subsampling: int) -> bytes:
        buf = io.BytesIO()
        im.save(buf, format="JPEG", quality=quality, subsampling=subsampling)
        return buf.getvalue()

    def _diff_tiles_ptr(self, cur_ptr: int, prev_ptr: int) -> List[Tuple[int, int]]:
        if self.lib is not None:
            n = self.lib.diff_bgrx_tiles(
                prev_ptr, cur_ptr, self.width, self.height, self.tile_size,
                self._idx_arr, self._comp_arr, len(self._idx_arr),
            )
            if n >= 0:
                capped = min(n, len(self._idx_arr))
                return [(int(self._idx_arr[i]), int(self._comp_arr[i])) for i in range(capped)]
        return [(i, 16) for i in range(self.total_tiles)]

    def encode_frame(self, cur_data: Any, quality: int, force_codec: str = "auto") -> Optional[Tuple[bool, bytes]]:
        """
        Encode BGRx framebuffer (zero-copy memoryview, bytes, or ctypes array) into:
        - (False, full_jpeg_bytes) when monolithic full-frame JPEG is required, OR
        - (True, batch_bytes) hybrid tile batch (flags=1 if full-screen keyframe batch, else delta seq=1,2,3...).
        Returns None cleanly when 0 tiles changed on an idle screen.
        """
        pb = _PyBuffer()
        got_pb = False
        if isinstance(cur_data, (bytes, bytearray, memoryview)) or hasattr(cur_data, "_length_"):
            rc = ctypes.pythonapi.PyObject_GetBuffer(ctypes.py_object(cur_data), ctypes.byref(pb), 0)
            if rc != 0:
                return None
            got_pb = True
            cur_ptr = int(pb.buf or 0)
            data_len = int(pb.len)
        else:
            return None

        try:
            if data_len != self.frame_bytes or cur_ptr == 0:
                return None

            with self._lock:
                prev_ptr = ctypes.addressof(self._prev_buf) if self._has_prev else 0
                need_kf = self.need_keyframe or (not self._has_prev) or (force_codec == "jpeg")

                if self.lib is not None:
                    dirty = [(i, 24) for i in range(self.total_tiles)] if (need_kf and not self.supports_kf_tiles) else self._diff_tiles_ptr(cur_ptr, 0 if need_kf else prev_ptr)
                else:
                    # Pure-Python fallback
                    if need_kf:
                        dirty = [(i, 24) for i in range(self.total_tiles)]
                    else:
                        dirty = []
                        mv_p = memoryview(self._prev_buf)
                        mv_c = memoryview(cur_data)
                        stride = self.width * 4
                        for ty in range(self.rows):
                            y0 = ty * self.tile_size
                            y1 = min(self.height, y0 + self.tile_size)
                            for tx in range(self.cols):
                                x0 = tx * self.tile_size
                                tw_b = min(self.tile_size, self.width - x0) * 4
                                for y in range(y0, y1):
                                    off = y * stride + x0 * 4
                                    if mv_p[off:off + tw_b] != mv_c[off:off + tw_b]:
                                        dirty.append((ty * self.cols + tx, 24))
                                        break

                if not need_kf and not dirty:
                    self.last_dirty_pct = 0.0
                    return None

                # Monolithic full JPEG when forced, client lacks parallel kf_tiles, or >85% dirty with >75% high-complexity photo/video tiles
                heavy_motion = (
                    len(dirty) > int(self.total_tiles * 0.85)
                    and force_codec != "tile"
                    and (not self.supports_kf_tiles or sum(1 for _, c in dirty if c > 36) > int(self.total_tiles * 0.75))
                )
                use_monolithic_jpeg = (
                    force_codec == "jpeg"
                    or (need_kf and not self.supports_kf_tiles)
                    or heavy_motion
                )
                if use_monolithic_jpeg:
                    self.need_keyframe = False
                    self.seq = 0
                    if cur_ptr != prev_ptr:
                        ctypes.memmove(ctypes.addressof(self._prev_buf), cur_ptr, self.frame_bytes)
                    self._has_prev = True
                    self.last_dirty_pct = 100.0
                    im = Image.frombuffer("RGB", (self.width, self.height), cur_data, "raw", "BGRX", 0, 1)
                    sub = 0 if (need_kf and self.subsampling == 0) else (2 if len(dirty) > int(self.total_tiles * 0.65) else self.subsampling)
                    self.last_codec_label = "JPEG 4:4:4 Full" if sub == 0 else "JPEG 4:2:0 Full"
                    return False, self._encode_jpeg_image(im, quality, sub)

                # Tile Batch (either Keyframe Batch flags=K_BATCH_KF or contiguous Delta Batch)
                is_kf_batch = bool(need_kf or (len(dirty) >= self.total_tiles))
                if is_kf_batch:
                    self.need_keyframe = False
                    self.seq = 0
                    batch_seq = 0
                    batch_flags = K_BATCH_KF
                    if cur_ptr != prev_ptr:
                        ctypes.memmove(ctypes.addressof(self._prev_buf), cur_ptr, self.frame_bytes)
                    self._has_prev = True
                    if len(dirty) != self.total_tiles and self.lib is not None:
                        dirty = self._diff_tiles_ptr(cur_ptr, 0)
                else:
                    self.seq += 1
                    batch_seq = self.seq & 0xFFFFFFFF
                    batch_flags = 0
                    if cur_ptr != prev_ptr:
                        if self.lib is not None:
                            for k, (didx, _dc) in enumerate(dirty):
                                self._idx_arr[k] = didx
                            self.lib.copy_bgrx_frame_dirty(
                                ctypes.addressof(self._prev_buf), cur_ptr, self.width, self.height, self.tile_size,
                                self._idx_arr, len(dirty),
                            )
                        else:
                            ctypes.memmove(ctypes.addressof(self._prev_buf), cur_ptr, self.frame_bytes)
                    self._has_prev = True

                self.last_dirty_pct = round(100.0 * len(dirty) / max(1, self.total_tiles), 1)
                snap_ptr = ctypes.addressof(self._prev_buf)
                snap_mv = memoryview(self._prev_buf)

                # Phase A: ultra-fast Solid RLE & LZ4/Zlib lossless on crisp UI/text tiles; collect JPEG candidates
                tile_outputs: List[Optional[Tuple[int, int, int, int, int, bytes]]] = [None] * len(dirty)
                jpeg_jobs: List[Tuple[int, int, int, int, int, int]] = []  # (slot_i, x0, y0, tw, th, complexity)
                solid_hits = 0
                lz4_hits = 0
                zlib_hits = 0
                jpeg_hits = 0

                for i_slot, (idx, complexity) in enumerate(dirty):
                    ty = idx // self.cols
                    tx = idx % self.cols
                    x0 = tx * self.tile_size
                    y0 = ty * self.tile_size
                    tw = min(self.tile_size, self.width - x0)
                    th = min(self.tile_size, self.height - y0)

                    if complexity == 0 and self.supports_solid:
                        # 4-byte BGRx constant fill
                        off = y0 * self.width * 4 + x0 * 4
                        px4 = bytes(snap_mv[off:off + 4])
                        tile_outputs[i_slot] = (x0, y0, tw, th, 4, px4)
                        solid_hits += 1
                        continue

                    encoded_lossless = False
                    if self.supports_lz4 and complexity <= 36 and self.lib is not None:
                        llen = self.lib.compress_tile_lz4(
                            snap_ptr, self.width, x0, y0, tw, th,
                            self._scratch_raw, self._out_comp, len(self._out_comp),
                        )
                        if 0 < llen <= 44 * 1024:
                            tile_outputs[i_slot] = (x0, y0, tw, th, 3, bytes(memoryview(self._out_comp)[:llen]))
                            lz4_hits += 1
                            encoded_lossless = True
                    elif (not self.supports_lz4) and complexity <= 22:
                        if self.lib is not None:
                            zlen = self.lib.compress_tile_zlib(
                                snap_ptr, self.width, x0, y0, tw, th,
                                self._scratch_raw, self._out_comp, len(self._out_comp),
                            )
                            if 0 < zlen <= 28 * 1024:
                                tile_outputs[i_slot] = (x0, y0, tw, th, 1, bytes(memoryview(self._out_comp)[:zlen]))
                                zlib_hits += 1
                                encoded_lossless = True
                        else:
                            im_full = Image.frombuffer("RGB", (self.width, self.height), snap_mv, "raw", "BGRX", 0, 1)
                            raw_bgrx = im_full.crop((x0, y0, x0 + tw, y0 + th)).convert("RGBA").tobytes("raw", "BGRA")
                            zdata = zlib.compress(raw_bgrx, level=1)
                            if len(zdata) <= 28 * 1024:
                                tile_outputs[i_slot] = (x0, y0, tw, th, 1, zdata)
                                zlib_hits += 1
                                encoded_lossless = True

                    if not encoded_lossless:
                        jpeg_jobs.append((i_slot, x0, y0, tw, th, complexity))

                # Phase B: parallel 4-worker C BGRx->RGB extraction + Pillow JPEG for remaining photo/motion tiles
                if jpeg_jobs:
                    use_motion_sub = 2 if (self.subsampling == 2 or len(jpeg_jobs) > 8 or is_kf_batch) else self.subsampling

                    def _do_jpeg_worker(chunk: List[Tuple[int, int, int, int, int, int]], wid: int) -> List[Tuple[int, int, int, int, int, bytes]]:
                        wbuf = self._worker_rgb[wid]
                        out_list = []
                        for slot_i, x0, y0, tw, th, comp in chunk:
                            sub = 2 if (use_motion_sub == 2 or comp > 30) else self.subsampling
                            if self.lib is not None:
                                rlen = self.lib.extract_tile_rgb(snap_ptr, self.width, x0, y0, tw, th, wbuf)
                                im = Image.frombuffer("RGB", (tw, th), memoryview(wbuf)[:rlen], "raw", "RGB", 0, 1)
                            else:
                                im_f = Image.frombuffer("RGB", (self.width, self.height), snap_mv, "raw", "BGRX", 0, 1)
                                im = im_f.crop((x0, y0, x0 + tw, y0 + th))
                            jpg = self._encode_jpeg_image(im, quality, sub)
                            out_list.append((slot_i, x0, y0, tw, th, jpg))
                        return out_list

                    if len(jpeg_jobs) >= 4:
                        n_workers = min(4, len(jpeg_jobs))
                        buckets: List[List[Tuple[int, int, int, int, int, int]]] = [[] for _ in range(n_workers)]
                        for k, job in enumerate(jpeg_jobs):
                            buckets[k % n_workers].append(job)
                        futs = [self._pool.submit(_do_jpeg_worker, buckets[w], w) for w in range(n_workers)]
                        for fut in futs:
                            for slot_i, x0, y0, tw, th, jpg in fut.result():
                                tile_outputs[slot_i] = (x0, y0, tw, th, 2, jpg)
                                jpeg_hits += 1
                    else:
                        for slot_i, x0, y0, tw, th, jpg in _do_jpeg_worker(jpeg_jobs, 0):
                            tile_outputs[slot_i] = (x0, y0, tw, th, 2, jpg)
                            jpeg_hits += 1

                parts: List[bytes] = [struct.pack(">IHH", batch_seq, batch_flags, len(dirty))]
                for item in tile_outputs:
                    x0, y0, tw, th, codec, payload = item  # type: ignore[misc]
                    parts.append(struct.pack(">HHHHBBI", x0, y0, tw, th, codec, 0, len(payload)))
                    parts.append(payload)

                if lz4_hits > 0 and jpeg_hits > 0:
                    self.last_codec_label = "Tile LZ4+JPEG" + (" (KF)" if is_kf_batch else "")
                elif lz4_hits > 0 or solid_hits > 0 and jpeg_hits == 0:
                    self.last_codec_label = "Tile LZ4/Solid" + (" (KF)" if is_kf_batch else "")
                elif zlib_hits > 0 and jpeg_hits > 0:
                    self.last_codec_label = "Tile Zlib+JPEG444"
                elif zlib_hits > 0:
                    self.last_codec_label = "Tile Zlib Lossless"
                else:
                    self.last_codec_label = "Tile JPEG 4:2:0" if (jpeg_jobs and len(jpeg_jobs) > 8) else "Tile JPEG 4:4:4"

                return True, b"".join(parts)
        finally:
            if got_pb:
                ctypes.pythonapi.PyBuffer_Release(ctypes.byref(pb))


class DisplayEngine:
    """Manages PipeWire capture, GStreamer/Tile encoding, transport, and input injection."""

    def __init__(self, args: argparse.Namespace) -> None:
        self.args = args
        self.logger = get_logger("link-display")
        self.auth = AuthManager()

        prof = PROFILES[args.profile]
        self.width = args.width if args.width else prof["width"]
        self.height = args.height if args.height else prof["height"]
        self.touch_w = float(self.width)
        self.touch_h = float(self.height)
        self.mirror_src_w = 0.0
        self.mirror_src_h = 0.0
        self.base_quality = args.quality if args.quality is not None else prof["quality"]
        self.quality = self.base_quality
        self.min_q = prof["min_q"]
        self.max_q = max(prof["max_q"], self.base_quality)
        self.fps_cap = args.fps if args.fps is not None else prof["fps"]
        self.effective_fps_cap = self.fps_cap
        self.adaptive = prof["adaptive"] if args.adaptive is None else args.adaptive
        self.mode = args.mode
        self.profile_name = args.profile
        self.is_original = args.profile == "original"
        self.subsampling = int(prof.get("subsampling", 2))

        tile_sz = args.tile_size if args.tile_size is not None else int(prof.get("tile_size", 0))
        self.tile_size = tile_sz
        self.force_codec = getattr(args, "force_codec", "auto")
        self.tile_mode = bool(prof.get("tile", False)) or (args.tile_size is not None and args.tile_size > 0)
        if self.force_codec == "jpeg" and not bool(prof.get("tile", False)) and args.tile_size is None:
            self.tile_mode = False
        self.client_supports_tiles = True if args.benchmark > 0 else False
        self.client_supports_cursor = True if args.benchmark > 0 else False
        self.cursor_push_active = False
        self.cursor_sock_path: Optional[str] = None
        self.cursor_sock: Optional[socket.socket] = None
        self._cursor_png_cache: Dict[str, str] = {}
        self.tile_encoder: Optional[TileEncoder] = None
        if self.tile_mode:
            bench_fast = bool(args.benchmark > 0 and self.force_codec != "jpeg")
            self.tile_encoder = TileEncoder(
                self.width,
                self.height,
                tile_sz or 256,
                self.subsampling,
                supports_lz4=bench_fast,
                supports_solid=bench_fast,
                supports_kf_tiles=bench_fast,
            )

        self.loop = GLib.MainLoop()
        self.rd = None
        self.sc = None
        self.stream = None
        self.stream_path = None
        self.pipeline = None
        self.jpegenc = None

        self.sock: Optional[socket.socket] = None
        self.sock_lock = threading.Lock()
        self.proxy: Optional[subprocess.Popen] = None
        self.avahi_proc: Optional[subprocess.Popen] = None
        self.wifi_srv: Optional[socket.socket] = None

        self.active_slots = set()
        self.ready = False
        self.stopping = False

        self.frame_cond = threading.Condition()
        self.pending_frame: Optional[bytes] = None
        self.pending_sample: Any = None
        self.resync_requested = False
        self.last_send_ts = 0.0
        self.last_capture_ts = 0.0
        self.last_touch_sync_ts = 0.0
        self.last_sync_handled_ts = 0.0
        self.startup_resync_at: Optional[float] = None
        self.min_interval = (1.0 / self.fps_cap) if self.fps_cap > 0 else 0.0

        # Telemetry & adaptive control state
        self.frames_sent = 0
        self.frames_dropped = 0
        self.bytes_sent = 0
        self.tx_ms_ema = 0.0
        self.client_decode_ms = 0.0
        self.client_draw_fps = 0.0
        self.stats_window_start = time.monotonic()
        self.win_frames = 0
        self.win_bytes = 0
        self.win_drops = 0
        self.last_codec_label = self.tile_encoder.last_codec_label if self.tile_encoder else "JPEG 4:2:0"
        self.last_dirty_pct = 100.0

        # Benchmark fields
        self.bench_start: Optional[float] = None
        self.bench_cpu_start: Optional[float] = None
        self.bench_frames = 0
        self.bench_bytes = 0

    def send_control(self, msg: str) -> None:
        if not self.sock:
            return
        data = msg.encode("utf-8")
        pkt = struct.pack(">I", len(data) | K_CONTROL_FLAG) + data
        with self.sock_lock:
            if self.sock:
                self.sock.sendall(pkt)

    def send_frame_packet(self, payload: bytes, is_tile_batch: bool = False) -> float:
        t0 = time.monotonic()
        hdr = len(payload) | (K_TILE_FLAG if is_tile_batch else 0)
        pkt = struct.pack(">I", hdr) + payload
        with self.sock_lock:
            if not self.sock:
                raise OSError("Socket closed")
            self.sock.sendall(pkt)
        return (time.monotonic() - t0) * 1000.0

    def release_touches(self) -> None:
        for slot in list(self.active_slots):
            try:
                if self.rd:
                    self.rd.NotifyTouchUp(dbus.UInt32(slot))
            except dbus.DBusException:
                pass
        self.active_slots.clear()

    def handle_control_line(self, line: str) -> None:
        if line == "ping":
            return
        if line.startswith("cap="):
            caps = set(line[4:].split(","))
            if "cursor" in caps:
                self.client_supports_cursor = True
            if "tiles" in caps:
                self.client_supports_tiles = True
                if self.tile_encoder:
                    self.tile_encoder.set_capabilities(
                        lz4="lz4" in caps,
                        solid="solid" in caps,
                        kf_tiles="kf" in caps,
                    )
                self._trigger_resync(throttle_s=0.0)
            return
        if line == "req_sync":
            self._trigger_resync(throttle_s=0.20)
            return
        if line.startswith("mt="):
            GLib.idle_add(self._inject_touch, line)
            return
        if line.startswith("ptr="):
            GLib.idle_add(self._inject_pointer, line)
            return
        if line.startswith("kbd="):
            GLib.idle_add(self._inject_keyboard, line)
            return
        if line.startswith("ack="):
            try:
                parts = line[4:].split(",")
                if len(parts) >= 3:
                    self.client_decode_ms = float(parts[1])
                    self.client_draw_fps = float(parts[2])
            except ValueError:
                pass
            return
        if line.startswith("quality="):
            try:
                q = max(10, min(100, int(line[8:])))
                self.base_quality = q
                self._apply_quality(q)
            except ValueError:
                pass
            return
        if line.startswith("fps="):
            try:
                f = max(0, min(60, int(line[4:])))
                self.fps_cap = f
                self.effective_fps_cap = f
                self.min_interval = (1.0 / f) if f > 0 else 0.0
            except ValueError:
                pass
            return
        if line.startswith("adaptive="):
            self.adaptive = line[9:].strip() in ("1", "true", "on")
            return
        if line.startswith("scale="):
            GLib.idle_add(self._refresh_touch_bounds_cb)
            self._trigger_resync(throttle_s=0.20)
            return
        if line.startswith("profile="):
            p = line[8:].strip()
            if p in PROFILES:
                self._apply_profile(p)
            return

    def _trigger_resync(self, throttle_s: float = 0.20) -> None:
        now = time.monotonic()
        if throttle_s > 0.0 and (now - self.last_sync_handled_ts) < throttle_s:
            return
        self.last_sync_handled_ts = now
        if self.tile_encoder:
            self.tile_encoder.reset(keep_prev_snapshot=True)
        with self.frame_cond:
            self.resync_requested = True
            self.frame_cond.notify_all()

    def _refresh_touch_bounds_cb(self) -> bool:
        if self.mode == "extend":
            lw, lh, _sc = read_virtual_logical_dims(float(self.width), float(self.height))
            self.touch_w, self.touch_h = lw, lh
        return False

    def _apply_profile(self, name: str) -> None:
        prof = PROFILES[name]
        self.profile_name = name
        self.base_quality = prof["quality"]
        self.min_q = prof["min_q"]
        self.max_q = prof["max_q"]
        self.fps_cap = prof["fps"]
        self.effective_fps_cap = self.fps_cap
        self.min_interval = (1.0 / self.fps_cap) if self.fps_cap > 0 else 0.0
        self.adaptive = prof["adaptive"]
        self.subsampling = int(prof.get("subsampling", 2))
        self._apply_quality(self.base_quality)
        self._trigger_resync(throttle_s=0.0)
        self.logger.info("Switched display profile -> %s (Q=%d FPS=%d)", name, self.quality, self.fps_cap)

    def _apply_quality(self, q: int) -> None:
        q = max(10, min(100, int(q)))
        if q == self.quality:
            return
        self.quality = q
        if self.jpegenc is not None:
            try:
                self.jpegenc.set_property("quality", q)
            except Exception:
                pass

    def _inject_touch(self, line: str) -> bool:
        if not self.ready or not self.rd or not self.stream_path:
            return False
        try:
            kind, slot_s, xs, ys = line[3:].split(",")
            slot, x, y = int(slot_s), int(xs), int(ys)
            if kind not in ("down", "move", "up") or not (0 <= slot < 10 and 0 <= x <= 10000 and 0 <= y <= 10000):
                return False
            nx = x / 10000.0
            ny = y / 10000.0
            if self.mode == "mirror" and self.mirror_src_w > 0.0 and self.mirror_src_h > 0.0:
                src_ar = self.mirror_src_w / self.mirror_src_h
                dst_ar = float(self.width) / float(self.height)
                if src_ar > dst_ar + 0.005:
                    ch = dst_ar / src_ar
                    y0 = (1.0 - ch) * 0.5
                    ny = max(0.0, min(1.0, (ny - y0) / ch))
                elif src_ar < dst_ar - 0.005:
                    cw = src_ar / dst_ar
                    x0 = (1.0 - cw) * 0.5
                    nx = max(0.0, min(1.0, (nx - x0) / cw))
            px = dbus.Double(max(0.0, min(self.touch_w - 0.5, nx * self.touch_w)))
            py = dbus.Double(max(0.0, min(self.touch_h - 0.5, ny * self.touch_h)))
            if kind == "down":
                if slot in self.active_slots:
                    self.rd.NotifyTouchUp(dbus.UInt32(slot))
                    self.active_slots.discard(slot)
                self.rd.NotifyTouchDown(str(self.stream_path), dbus.UInt32(slot), px, py)
                self.active_slots.add(slot)
            elif kind == "move" and slot in self.active_slots:
                self.rd.NotifyTouchMotion(str(self.stream_path), dbus.UInt32(slot), px, py)
            elif kind == "up" and slot in self.active_slots:
                self.rd.NotifyTouchUp(dbus.UInt32(slot))
                self.active_slots.discard(slot)
        except (ValueError, dbus.DBusException) as e:
            self.logger.warning("Touch inject error: %s", e)
            self.release_touches()
        return False

    def _inject_pointer(self, line: str) -> bool:
        if not self.ready or not self.rd:
            return False
        try:
            parts = line[4:].split(",")
            op = parts[0]
            if op == "move" and len(parts) == 3:
                self.rd.NotifyPointerMotionRelative(dbus.Double(float(parts[1])), dbus.Double(float(parts[2])))
            elif op == "btn" and len(parts) == 3:
                bmap = {"left": BTN_LEFT, "right": BTN_RIGHT, "middle": BTN_MIDDLE}
                code = bmap.get(parts[1], BTN_LEFT)
                self.rd.NotifyPointerButton(dbus.Int32(code), dbus.Boolean(parts[2] == "1"))
            elif op == "scroll" and len(parts) == 3:
                self.rd.NotifyPointerAxis(dbus.Double(float(parts[1])), dbus.Double(float(parts[2])), dbus.UInt32(0))
        except (ValueError, dbus.DBusException):
            pass
        return False

    def _inject_keyboard(self, line: str) -> bool:
        if not self.ready or not self.rd:
            return False
        try:
            body = line[4:]
            if body.startswith("key,"):
                _, k, st = body.split(",", 2)
                ks = KEYSYMS.get(k.lower(), ord(k) if len(k) == 1 else 0)
                if ks:
                    self.rd.NotifyKeyboardKeysym(dbus.UInt32(ks), dbus.Boolean(st == "1"))
            elif body.startswith("text,"):
                txt = body[5:]
                for ch in txt[:128]:
                    ks = KEYSYMS["return"] if ch == "\n" else (ord(ch) if 0x20 <= ord(ch) <= 0x7E else (0x01000000 | ord(ch)))
                    self.rd.NotifyKeyboardKeysym(dbus.UInt32(ks), dbus.Boolean(True))
                    self.rd.NotifyKeyboardKeysym(dbus.UInt32(ks), dbus.Boolean(False))
        except (ValueError, dbus.DBusException):
            pass
        return False

    def _receive_loop(self) -> None:
        buf = b""
        try:
            while not self.stopping and self.sock:
                try:
                    data = self.sock.recv(8192)
                except socket.timeout:
                    continue
                if not data:
                    break
                buf += data
                while b"\n" in buf:
                    raw, buf = buf.split(b"\n", 1)
                    line = raw.decode(errors="replace").strip()
                    if line:
                        self.handle_control_line(line)
                if len(buf) > 65536:
                    break
        except (OSError, ValueError):
            pass
        finally:
            GLib.idle_add(self.stop)

    def _sender_loop(self) -> None:
        """Async sender thread: zero-copy GstSample tile/JPEG encoding with adaptive pacing."""
        while not self.stopping:
            frame = None
            sample = None
            do_resync = False
            with self.frame_cond:
                while (
                    self.pending_frame is None
                    and self.pending_sample is None
                    and not self.resync_requested
                    and not self.stopping
                ):
                    self.frame_cond.wait(timeout=0.25)
                frame = self.pending_frame
                self.pending_frame = None
                sample = self.pending_sample
                self.pending_sample = None
                if self.resync_requested and frame is None and sample is None:
                    do_resync = True
                self.resync_requested = False

            if self.stopping:
                break

            if frame is None and sample is None and not do_resync:
                now = time.monotonic()
                if self.startup_resync_at is not None and now >= self.startup_resync_at:
                    self.startup_resync_at = None
                    if self.tile_encoder and self.tile_encoder.has_snapshot():
                        do_resync = True
                if not do_resync:
                    if now - self.last_touch_sync_ts > 1.0 and self.mode == "extend" and self.args.benchmark <= 0:
                        self.last_touch_sync_ts = now
                        GLib.idle_add(self._refresh_touch_bounds_cb)
                    self._maybe_report_and_adapt(now)
                    continue

            if self.min_interval > 0.0 and not do_resync:
                since = time.monotonic() - self.last_send_ts
                if since < self.min_interval:
                    time.sleep(self.min_interval - since)

            is_tile = False
            payload = frame
            if self.tile_mode and self.tile_encoder is not None:
                if do_resync:
                    encoded = self.tile_encoder.encode_snapshot_keyframe(self.quality, self.force_codec)
                elif sample is not None:
                    buf = sample.get_buffer()
                    ok, mapinfo = buf.map(Gst.MapFlags.READ)
                    if ok:
                        try:
                            encoded = self.tile_encoder.encode_frame(memoryview(mapinfo.data), self.quality, self.force_codec)
                        finally:
                            buf.unmap(mapinfo)
                    else:
                        encoded = None
                elif frame is not None:
                    encoded = self.tile_encoder.encode_frame(frame, self.quality, self.force_codec)
                else:
                    encoded = None
                sample = None  # release GstSample back to PipeWire pool immediately

                if encoded is None:
                    now = time.monotonic()
                    self.last_dirty_pct = 0.0
                    if not self.ready:
                        self.ready = True
                    self._maybe_report_and_adapt(now)
                    continue
                is_tile, payload = encoded
                self.last_codec_label = self.tile_encoder.last_codec_label
                self.last_dirty_pct = self.tile_encoder.last_dirty_pct
            elif payload is None:
                sample = None
                continue

            try:
                tx_ms = self.send_frame_packet(payload, is_tile_batch=is_tile)
            except OSError as e:
                self.logger.info("Stream socket closed: %s", e)
                GLib.idle_add(self.stop)
                return

            now = time.monotonic()
            self.last_send_ts = now
            self.tx_ms_ema = tx_ms if self.tx_ms_ema == 0.0 else (self.tx_ms_ema * 0.8 + tx_ms * 0.2)
            self.frames_sent += 1
            self.bytes_sent += len(payload)
            self.win_frames += 1
            self.win_bytes += len(payload)

            if self.args.benchmark > 0:
                if self.bench_start is None:
                    self.bench_start = now
                    self.bench_cpu_start = time.process_time()
                self.bench_frames += 1
                self.bench_bytes += len(payload)
                if now - self.bench_start >= self.args.benchmark:
                    self._finish_benchmark(now)
                    return

            if not self.ready:
                self.ready = True
                if self.tile_mode and self.args.benchmark <= 0 and self.startup_resync_at is None:
                    self.startup_resync_at = now + 0.8
                print(
                    f"Streaming ({self.profile_name}, {self.mode}, {self.width}x{self.height}, Q={self.quality}, codec={self.last_codec_label}).",
                    flush=True,
                )

            self._maybe_report_and_adapt(now)

    def _maybe_report_and_adapt(self, now: float) -> None:
        elapsed = now - self.stats_window_start
        if elapsed < 1.0:
            return
        net_fps = self.win_frames / elapsed
        mbps = (self.win_bytes * 8.0) / elapsed / 1e6
        drops = self.win_drops
        self.win_frames = 0
        self.win_bytes = 0
        self.win_drops = 0
        self.stats_window_start = now

        if self.adaptive and not self.is_original:
            if drops > 2 or self.tx_ms_ema > 28.0 or self.client_decode_ms > 28.0:
                self._apply_quality(max(self.min_q, self.quality - 6))
            elif drops == 0 and self.tx_ms_ema < 12.0 and self.client_decode_ms < 18.0 and self.quality < self.base_quality:
                self._apply_quality(min(self.base_quality, self.quality + 3))

            if self.fps_cap > 0:
                if self.client_draw_fps > 5.0 and self.client_draw_fps < (self.fps_cap - 5):
                    target_fps = max(20, min(self.fps_cap, int(self.client_draw_fps + 5)))
                else:
                    target_fps = self.fps_cap
                if target_fps != self.effective_fps_cap:
                    self.effective_fps_cap = target_fps
                    self.min_interval = 1.0 / float(target_fps)

        if self.mode == "extend" and self.args.benchmark <= 0 and (now - self.last_touch_sync_ts > 1.0):
            self.last_touch_sync_ts = now
            GLib.idle_add(self._refresh_touch_bounds_cb)

        try:
            self.send_control(
                f"stats={self.tx_ms_ema:.1f},{net_fps:.1f},{mbps:.2f},{drops},{self.quality},{self.fps_cap},{self.mode},{self.profile_name},{self.last_codec_label},{self.last_dirty_pct:.0f},{self.width},{self.height}"
            )
        except OSError:
            pass

    def _finish_benchmark(self, now: float) -> None:
        elapsed = max(0.001, now - (self.bench_start or now))
        cpu_used = time.process_time() - (self.bench_cpu_start or time.process_time())
        result = {
            "profile": self.profile_name,
            "mode": self.mode,
            "resolution": f"{self.width}x{self.height}",
            "tile_size": self.tile_size if self.tile_mode else 0,
            "codec": self.last_codec_label,
            "quality": self.quality,
            "adaptive": self.adaptive,
            "elapsed_s": round(elapsed, 2),
            "frames_sent": self.bench_frames,
            "frames_dropped": self.frames_dropped,
            "fps": round(self.bench_frames / elapsed, 2),
            "avg_frame_kb": round((self.bench_bytes / self.bench_frames / 1024.0), 2) if self.bench_frames else 0.0,
            "mbps": round((self.bench_bytes * 8.0 / elapsed / 1e6), 2),
            "proc_cpu_pct": round((cpu_used / elapsed * 100.0), 1),
            "tx_ms_ema": round(self.tx_ms_ema, 2),
            "pkg_temp_c": read_cpu_pkg_temp_c(),
        }
        print("BENCHMARK_RESULT=" + json.dumps(result), flush=True)
        GLib.idle_add(self.stop)

    # --- Original stable synchronous mode ---
    def _poll_original_frames(self, sink: Any) -> bool:
        if self.stopping:
            return False
        try:
            sample = sink.emit("try-pull-sample", 0)
            if sample:
                b = sample.get_buffer()
                data = b.extract_dup(0, b.get_size())
                self.send_frame_packet(data, is_tile_batch=False)
                now = time.monotonic()
                self.win_frames += 1
                self.frames_sent += 1
                if self.args.benchmark > 0:
                    if self.bench_start is None:
                        self.bench_start = now
                        self.bench_cpu_start = time.process_time()
                    self.bench_frames += 1
                    self.bench_bytes += len(data)
                    if now - self.bench_start >= self.args.benchmark:
                        self._finish_benchmark(now)
                        return False
                if not self.ready:
                    self.ready = True
                    print("Streaming (original mode). Test native touch on the iPad.", flush=True)
                elapsed = now - self.stats_window_start
                if elapsed >= 5.0:
                    print(f"LINK stream: {self.win_frames / elapsed:.1f} FPS", flush=True)
                    self.win_frames = 0
                    self.stats_window_start = time.monotonic()
            return True
        except OSError as e:
            self.logger.info("USB error: %s", e)
            return self.stop()

    def _on_new_sample(self, sink: Any) -> Any:
        sample = sink.emit("pull-sample")
        if not sample:
            return Gst.FlowReturn.OK
        if self.tile_mode:
            with self.frame_cond:
                if self.pending_sample is not None:
                    self.frames_dropped += 1
                    self.win_drops += 1
                self.pending_sample = sample
                self.frame_cond.notify()
            return Gst.FlowReturn.OK

        buf = sample.get_buffer()
        ok, mapinfo = buf.map(Gst.MapFlags.READ)
        if ok:
            try:
                data = bytes(mapinfo.data)
            finally:
                buf.unmap(mapinfo)
            with self.frame_cond:
                if self.pending_frame is not None:
                    self.frames_dropped += 1
                    self.win_drops += 1
                self.pending_frame = data
                self.frame_cond.notify()
        return Gst.FlowReturn.OK

    def _pre_encode_probe(self, _pad: Any, _info: Any) -> Any:
        now = time.monotonic()
        if self.pending_frame is not None or self.pending_sample is not None:
            return Gst.PadProbeReturn.DROP
        if self.min_interval > 0.0 and (now - self.last_capture_ts) < (self.min_interval * 0.55):
            return Gst.PadProbeReturn.DROP
        self.last_capture_ts = now
        return Gst.PadProbeReturn.OK

    def _setup_cursor_channel(self) -> bool:
        """Bind Unix datagram socket and subscribe to GNOME Shell's 60 Hz CursorTracker push."""
        if self.args.benchmark > 0 or not self.client_supports_cursor or self.is_original:
            return False
        rt_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
        if not os.path.isdir(rt_dir):
            return False
        sock_path = os.path.join(rt_dir, f"shuraims-link-cursor-{os.getpid()}.sock")
        try:
            if os.path.exists(sock_path):
                os.unlink(sock_path)
            srv = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
            srv.bind(sock_path)
            os.chmod(sock_path, 0o600)
            srv.settimeout(0.25)

            bus = dbus.SessionBus()
            dock_obj = bus.get_object("com.shuraim.Link.Dock", "/com/shuraim/Link/Dock")
            dock_iface = dbus.Interface(dock_obj, "com.shuraim.Link.Dock")
            ok = bool(dock_iface.StartCursorPush(dbus.String(sock_path), dbus.String(self.mode)))
            if not ok:
                srv.close()
                if os.path.exists(sock_path):
                    os.unlink(sock_path)
                return False

            self.cursor_sock = srv
            self.cursor_sock_path = sock_path
            self.cursor_push_active = True
            threading.Thread(target=self._cursor_rx_loop, daemon=True).start()
            self.logger.info("60 Hz independent cursor channel active (%s, mode=%s)", sock_path, self.mode)
            return True
        except Exception as e:
            self.logger.info("Independent cursor D-Bus unavailable (%s); using compositor cursor-mode=1 fallback", e)
            try:
                if os.path.exists(sock_path):
                    os.unlink(sock_path)
            except OSError:
                pass
            return False

    def _cursor_rx_loop(self) -> None:
        while not self.stopping and self.cursor_sock is not None:
            try:
                raw = self.cursor_sock.recv(65536)
            except socket.timeout:
                continue
            except OSError:
                break
            if not raw:
                continue
            for line in raw.decode("utf-8", errors="ignore").splitlines():
                if line.startswith("P "):
                    parts = line.split()
                    if len(parts) == 4:
                        try:
                            nx, ny, vis = int(parts[1]), int(parts[2]), int(parts[3])
                            if vis == 0 or nx < 0 or ny < 0:
                                self.send_control("cursor=-1,-1")
                            else:
                                sx, sy = map_monitor_cursor_to_stream(
                                    nx, ny, self.mode, self.width, self.height,
                                    self.mirror_src_w, self.mirror_src_h,
                                )
                                self.send_control(f"cursor={sx},{sy}")
                        except (ValueError, OSError):
                            pass
                elif line.startswith("I "):
                    parts = line.split(" ", 7)
                    if len(parts) == 8:
                        try:
                            hx = int(parts[1])
                            hy = int(parts[2])
                            w = int(parts[3])
                            h = int(parts[4])
                            cscale = float(parts[5])
                            b64_rgba = parts[7]
                            cache_key = f"{hx}:{hy}:{w}:{h}:{cscale:.2f}:{self.width}:{self.touch_w:.1f}:{len(b64_rgba)}:{b64_rgba[:24]}"
                            msg = self._cursor_png_cache.get(cache_key)
                            if msg is None:
                                rgba = base64.b64decode(b64_rgba)
                                if len(rgba) != w * h * 4:
                                    continue
                                shx, shy, sw, sh = scale_cursor_sprite_metrics(
                                    hx, hy, w, h, cscale, self.width, self.touch_w
                                )
                                im = Image.frombytes("RGBA", (w, h), rgba)
                                if w > 64 or h > 64:
                                    im = im.resize((min(64, w), min(64, h)), Image.BILINEAR)
                                buf = io.BytesIO()
                                im.save(buf, format="PNG", optimize=True)
                                png_b64 = base64.b64encode(buf.getvalue()).decode("ascii")
                                msg = f"cursorimg={shx},{shy},{sw},{sh},{png_b64}"
                                if len(self._cursor_png_cache) > 32:
                                    self._cursor_png_cache.clear()
                                self._cursor_png_cache[cache_key] = msg
                            self.send_control(msg)
                        except Exception:
                            pass

    def _cleanup_cursor_channel(self) -> None:
        if self.cursor_push_active:
            try:
                bus = dbus.SessionBus()
                dock_obj = bus.get_object("com.shuraim.Link.Dock", "/com/shuraim/Link/Dock")
                dbus.Interface(dock_obj, "com.shuraim.Link.Dock").StopCursorPush()
            except Exception:
                pass
            self.cursor_push_active = False
        if self.cursor_sock is not None:
            try:
                self.cursor_sock.close()
            except OSError:
                pass
            self.cursor_sock = None
        if self.cursor_sock_path and os.path.exists(self.cursor_sock_path):
            try:
                os.unlink(self.cursor_sock_path)
            except OSError:
                pass
            self.cursor_sock_path = None

    def _start_capture(self, node: int) -> None:
        if self.mode == "extend" and self.args.benchmark <= 0:
            self._refresh_touch_bounds_cb()
        try:
            rate = f"videorate drop-only=true max-rate={self.fps_cap} ! " if (self.is_original and self.fps_cap > 0) else ""
            if self.is_original:
                if self.mode == "mirror":
                    pipe_str = (
                        f"pipewiresrc path={node} do-timestamp=true keepalive-time=1000 ! "
                        f"videoscale add-borders=true ! videoconvert ! "
                        f"video/x-raw,format=BGRx,width={self.width},height={self.height},pixel-aspect-ratio=1/1 ! "
                        f"queue max-size-buffers=1 leaky=downstream ! {rate}videoconvert ! "
                        f"jpegenc quality={self.quality} ! appsink name=frames sync=false max-buffers=1 drop=true"
                    )
                else:
                    pipe_str = (
                        f"pipewiresrc path={node} do-timestamp=true keepalive-time=1000 ! "
                        f"video/x-raw,format=BGRx,width={self.width},height={self.height} ! "
                        f"queue max-size-buffers=1 leaky=downstream ! {rate}videoconvert ! "
                        f"jpegenc quality={self.quality} ! appsink name=frames sync=false max-buffers=1 drop=true"
                    )
            elif self.tile_mode:
                if self.mode == "mirror":
                    pipe_str = (
                        f"pipewiresrc path={node} do-timestamp=true keepalive-time=1000 ! "
                        f"queue name=gate max-size-buffers=1 leaky=downstream ! videoscale add-borders=true ! videoconvert ! "
                        f"video/x-raw,format=BGRx,width={self.width},height={self.height},pixel-aspect-ratio=1/1 ! "
                        f"appsink name=frames sync=false max-buffers=1 drop=true emit-signals=true"
                    )
                else:
                    pipe_str = (
                        f"pipewiresrc path={node} do-timestamp=true keepalive-time=1000 ! "
                        f"video/x-raw,format=BGRx,width={self.width},height={self.height} ! "
                        f"queue name=gate max-size-buffers=1 leaky=downstream ! "
                        f"appsink name=frames sync=false max-buffers=1 drop=true emit-signals=true"
                    )
            elif self.mode == "mirror":
                pipe_str = (
                    f"pipewiresrc path={node} do-timestamp=true keepalive-time=1000 ! "
                    f"queue name=gate max-size-buffers=1 leaky=downstream ! videoscale add-borders=true ! videoconvert ! "
                    f"video/x-raw,format=BGRx,width={self.width},height={self.height},pixel-aspect-ratio=1/1 ! "
                    f"jpegenc name=jpegenc idct-method=ifast quality={self.quality} ! "
                    f"appsink name=frames sync=false max-buffers=1 drop=true emit-signals=true"
                )
            else:
                pipe_str = (
                    f"pipewiresrc path={node} do-timestamp=true keepalive-time=1000 ! "
                    f"video/x-raw,format=BGRx,width={self.width},height={self.height} ! "
                    f"queue name=gate max-size-buffers=1 leaky=downstream ! "
                    f"jpegenc name=jpegenc idct-method=ifast quality={self.quality} ! "
                    f"appsink name=frames sync=false max-buffers=1 drop=true emit-signals=true"
                )

            self.pipeline = Gst.parse_launch(pipe_str)
            self.jpegenc = self.pipeline.get_by_name("jpegenc")
            gate = self.pipeline.get_by_name("gate")
            if gate is not None:
                src_pad = gate.get_static_pad("src")
                if src_pad is not None:
                    src_pad.add_probe(Gst.PadProbeType.BUFFER, self._pre_encode_probe)

            bus = self.pipeline.get_bus()
            bus.add_signal_watch()
            bus.connect("message::error", lambda _b, msg: (self.logger.error("Capture error: %s", msg.parse_error()), self.stop()))
            appsink = self.pipeline.get_by_name("frames")
            if self.is_original:
                self.pipeline.set_state(Gst.State.PLAYING)
                GLib.timeout_add(5, self._poll_original_frames, appsink)
            else:
                appsink.connect("new-sample", self._on_new_sample)
                self.pipeline.set_state(Gst.State.PLAYING)
        except Exception as e:
            self.logger.error("Capture start failed: %s", e)
            self.stop()

    def _connect_usb(self) -> None:
        self.proxy = subprocess.Popen(["iproxy", "18766", "8766"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(0.8)
        if self.proxy.poll() is not None:
            raise RuntimeError("iproxy could not start")
        s = socket.create_connection(("127.0.0.1", 18766), timeout=10)
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        s.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, 256 * 1024 if self.tile_mode else 128 * 1024)
        self.sock = s
        s.sendall(b"IPSCRN03" + struct.pack(">II", self.width, self.height))
        self.send_control("mode=usb")
        reader = s.makefile("rb", buffering=0)
        deadline = time.monotonic() + 15
        while True:
            if time.monotonic() > deadline:
                raise RuntimeError("Handshake timed out")
            line = reader.readline(4096)
            if len(line) >= 4096:
                raise RuntimeError("Oversized handshake")
            if not line:
                raise RuntimeError("Waiting for LINK by Shuraim Display Mode on iPad")
            if line.startswith(b"hello"):
                txt = line.decode(errors="replace").strip()
                caps: set = set()
                for part in txt.split():
                    if part.startswith("cap="):
                        caps.update(part[4:].split(","))
                if "cursor" in caps:
                    self.client_supports_cursor = True
                if "tiles" in caps:
                    self.client_supports_tiles = True
                    if self.tile_encoder:
                        self.tile_encoder.set_capabilities(
                            lz4="lz4" in caps,
                            solid="solid" in caps,
                            kf_tiles="kf" in caps,
                        )
                dev_id = None
                for part in txt.split():
                    if part.startswith("id="):
                        dev_id = part[3:]
                if b" pair" in line:
                    key_hex = self.auth.pair_usb_device(dev_id, "iPad") if dev_id else secrets.token_hex(32)
                    self.send_control("key=" + key_hex)
                break
        if self.tile_mode and not self.client_supports_tiles:
            self.logger.info("Client did not advertise cap=tiles; falling back to Retina full-frame JPEG")
            self.force_codec = "jpeg"
        s.settimeout(8)

    def _connect_wifi(self) -> None:
        if shutil.which("avahi-publish-service"):
            self.avahi_proc = subprocess.Popen(
                ["avahi-publish-service", os.uname().nodename, "_ipadscreen._tcp", str(self.args.wifi_port)],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        bind_host = "0.0.0.0"
        try:
            srv.bind((bind_host, self.args.wifi_port))
        except OSError:
            try:
                probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                probe.connect(("8.8.8.8", 80))
                bind_host = probe.getsockname()[0]
                probe.close()
                srv.bind((bind_host, self.args.wifi_port))
            except OSError as e:
                raise RuntimeError(f"Cannot bind Wi-Fi display port {self.args.wifi_port}: {e}")
        srv.listen(2)
        self.wifi_srv = srv
        print(f"Waiting for authenticated Wi-Fi receiver on {bind_host}:{self.args.wifi_port}...", flush=True)
        while not self.stopping:
            conn, addr = srv.accept()
            peer = addr[0]
            if self.auth.is_locked(peer):
                conn.close()
                continue
            if self._authenticate_wifi_client(conn, peer):
                self.sock = conn
                return
            conn.close()

    def _authenticate_wifi_client(self, conn: socket.socket, peer: str) -> bool:
        try:
            conn.settimeout(12)
            conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            conn.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, 256 * 1024 if self.tile_mode else 128 * 1024)
            raw_req = b""
            while b"\r\n\r\n" not in raw_req and len(raw_req) < 4096:
                chunk = conn.recv(1024)
                if not chunk:
                    return False
                raw_req += chunk
            first_line = raw_req.split(b"\r\n", 1)[0].decode(errors="replace")
            target = first_line.split(" ")[1] if len(first_line.split(" ")) >= 2 else "/raw"
            qs = parse_qs(urlparse(target).query)
            dev_id = qs.get("id", [""])[0]
            cn = qs.get("cn", [""])[0]
            caps = set(qs.get("cap", [""])[0].split(","))
            if "cursor" in caps:
                self.client_supports_cursor = True
            if "tiles" in caps:
                self.client_supports_tiles = True
                if self.tile_encoder:
                    self.tile_encoder.set_capabilities(
                        lz4="lz4" in caps,
                        solid="solid" in caps,
                        kf_tiles="kf" in caps,
                    )
            if not dev_id or not cn:
                return False

            conn.sendall(b"IPSCRN03" + struct.pack(">II", self.width, self.height))
            sn = secrets.token_hex(16)
            key_hex = self.auth.get_device_key(dev_id)

            def send_ctrl(m: str) -> None:
                d = m.encode("utf-8")
                conn.sendall(struct.pack(">I", len(d) | K_CONTROL_FLAG) + d)

            reader = conn.makefile("rb", buffering=0)
            if key_hex:
                key_bytes = bytes.fromhex(key_hex)
                send_ctrl(f"hello={sn}:{hmac_proof(key_bytes, 'S', cn, sn)}")
                resp = reader.readline(512).decode(errors="replace").strip()
                expected = "proof=" + hmac_proof(key_bytes, "C", cn, sn)
                if resp != expected:
                    send_ctrl("auth=wrong")
                    self.auth.record_failure(peer)
                    return False
                self.auth.clear_failures(peer)
                send_ctrl("mode=wifi")
                conn.settimeout(8)
                return True

            pin = self.auth.current_pin() or self.auth.generate_pin(300)
            print(f"Wi-Fi Pairing PIN for {peer}: {pin}", flush=True)
            send_ctrl(f"pin={sn}")
            resp = reader.readline(512).decode(errors="replace").strip()
            if not resp.startswith("pin="):
                return False
            if not self.auth.verify_pin_proof(peer, cn, sn, resp[4:]):
                send_ctrl("auth=locked" if self.auth.is_locked(peer) else "auth=wrong")
                return False
            new_key = self.auth.pair_usb_device(dev_id, f"iPad-{peer}")
            send_ctrl("key=" + new_key)
            send_ctrl("mode=wifi")
            conn.settimeout(8)
            return True
        except Exception:
            return False

    def _connect_benchmark_sink(self) -> None:
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("127.0.0.1", 0))
        srv.listen(1)
        port = srv.getsockname()[1]

        def sink_reader() -> None:
            conn, _ = srv.accept()
            conn.settimeout(1.0)
            while not self.stopping:
                try:
                    d = conn.recv(65536)
                    if not d:
                        break
                except socket.timeout:
                    continue
                except OSError:
                    break
            conn.close()
            srv.close()

        threading.Thread(target=sink_reader, daemon=True).start()
        s = socket.create_connection(("127.0.0.1", port), timeout=5)
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.sock = s

    def stop(self, *_args: Any) -> bool:
        self.stopping = True
        with self.frame_cond:
            self.frame_cond.notify_all()
        self.loop.quit()
        return False

    def _ping(self) -> bool:
        if self.stopping:
            return False
        try:
            self.send_control("ping")
            return True
        except OSError:
            return self.stop()

    def run(self) -> None:
        Gst.init(None)
        DBusGMainLoop(set_as_default=True)
        try:
            if self.args.benchmark > 0:
                self._connect_benchmark_sink()
            elif self.args.wifi:
                self._connect_wifi()
            else:
                self._connect_usb()

            bus = dbus.SessionBus()
            r = "org.gnome.Mutter.RemoteDesktop"
            s = "org.gnome.Mutter.ScreenCast"
            rm = dbus.Interface(bus.get_object(r, "/org/gnome/Mutter/RemoteDesktop"), r)
            props = dbus.Interface(bus.get_object(r, "/org/gnome/Mutter/RemoteDesktop"), "org.freedesktop.DBus.Properties")
            if not int(props.Get(r, "SupportedDeviceTypes")) & 4:
                raise RuntimeError("This GNOME session does not expose touchscreen input")

            rp = rm.CreateSession()
            robj = bus.get_object(r, rp)
            self.rd = dbus.Interface(robj, r + ".Session")
            sid = dbus.Interface(robj, "org.freedesktop.DBus.Properties").Get(r + ".Session", "SessionId")
            sm = dbus.Interface(bus.get_object(s, "/org/gnome/Mutter/ScreenCast"), s)
            sp = sm.CreateSession(dbus.Dictionary({"remote-desktop-session-id": dbus.String(sid)}, signature="sv"))
            self.sc = dbus.Interface(bus.get_object(s, sp), s + ".Session")

            cursor_mode = 0 if self._setup_cursor_channel() else 1
            if self.mode == "mirror":
                conn, lw, lh, pw, ph = find_primary_monitor_info()
                if not conn:
                    raise RuntimeError("No physical monitor found for mirror mode")
                if lw and lh:
                    self.touch_w, self.touch_h = lw, lh
                if pw and ph:
                    self.mirror_src_w, self.mirror_src_h = pw, ph
                self.stream_path = self.sc.RecordMonitor(
                    dbus.String(conn),
                    dbus.Dictionary({"cursor-mode": dbus.UInt32(cursor_mode)}, signature="sv"),
                )
            else:
                self.stream_path = self.sc.RecordVirtual(
                    dbus.Dictionary({"is-platform": dbus.Boolean(True), "cursor-mode": dbus.UInt32(cursor_mode)}, signature="sv")
                )

            self.stream = dbus.Interface(bus.get_object(s, self.stream_path), s + ".Stream")
            self.stream.connect_to_signal("PipeWireStreamAdded", self._start_capture)
            self.rd.connect_to_signal("Closed", self.stop)
            GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, self.stop)
            GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, self.stop)

            if not self.is_original:
                threading.Thread(target=self._sender_loop, daemon=True).start()
            if self.args.benchmark <= 0:
                threading.Thread(target=self._receive_loop, daemon=True).start()
                GLib.timeout_add_seconds(2, self._ping)
            else:
                def bench_motion() -> bool:
                    if self.stopping or not self.rd or not self.stream_path:
                        return False
                    try:
                        # Realistic gentle cursor/window sweep for benchmark comparison
                        x = (int(time.monotonic() * 400) % max(10, int(self.touch_w) - 20)) + 10
                        self.rd.NotifyPointerMotionAbsolute(str(self.stream_path), dbus.Double(x), dbus.Double(self.touch_h / 2.0))
                    except Exception:
                        pass
                    return True

                GLib.timeout_add(16, bench_motion)
                GLib.timeout_add_seconds(self.args.benchmark + 6, self.stop)

            self.rd.Start()
            self.loop.run()
        except ConnectionResetError:
            print("Waiting for LINK by Shuraim Display Mode on iPad...", flush=True)
        except Exception as e:
            print("Display stopped:", e, flush=True)
        finally:
            self.stopping = True
            self.ready = False
            self._cleanup_cursor_channel()
            with self.frame_cond:
                self.pending_sample = None
                self.pending_frame = None
                self.frame_cond.notify_all()
            if self.tile_encoder:
                self.tile_encoder.close()
            self.release_touches()
            if self.pipeline:
                self.pipeline.set_state(Gst.State.NULL)
            if self.rd:
                try:
                    self.rd.Stop()
                except dbus.DBusException:
                    pass
            if self.sock:
                try:
                    self.sock.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
                self.sock.close()
            if self.wifi_srv:
                try:
                    self.wifi_srv.close()
                except OSError:
                    pass
            if self.avahi_proc and self.avahi_proc.poll() is None:
                self.avahi_proc.terminate()
                self.avahi_proc.wait()
            if self.proxy and self.proxy.poll() is None:
                self.proxy.terminate()
                self.proxy.wait()


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="LINK by Shuraim Native Retina Display Engine")
    parser.add_argument("--quality", type=int, default=None, help="JPEG quality 1-100")
    parser.add_argument("--fps", type=int, default=None, help="Frame rate cap 0-60 (0=native)")
    parser.add_argument("--width", type=int, default=None, help="Virtual display width")
    parser.add_argument("--height", type=int, default=None, help="Virtual display height")
    parser.add_argument("--profile", choices=list(PROFILES.keys()), default="retina")
    parser.add_argument("--mode", choices=["extend", "mirror"], default="extend")
    parser.add_argument("--tile-size", type=int, default=None, choices=[128, 256, 512], help="Tile size for Retina updates")
    parser.add_argument("--force-codec", choices=["auto", "jpeg", "tile"], default="auto")
    parser.add_argument("--adaptive", dest="adaptive", action="store_true", default=None)
    parser.add_argument("--no-adaptive", dest="adaptive", action="store_false")
    parser.add_argument("--wifi", action="store_true", help="Listen for authenticated Wi-Fi connections")
    parser.add_argument("--wifi-port", type=int, default=8765)
    parser.add_argument("--benchmark", type=float, default=0.0, help="Run N-second local pipeline benchmark")
    args = parser.parse_args()
    if args.quality is not None and not 1 <= args.quality <= 100:
        parser.error("Quality must be between 1 and 100")
    if args.fps is not None and not 0 <= args.fps <= 60:
        parser.error("FPS must be between 0 and 60")
    return args


if __name__ == "__main__":
    DisplayEngine(parse_args()).run()
