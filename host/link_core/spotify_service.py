"""Spotify MPRIS D-Bus Integration Service for LINK by Shuraim (Module 11)."""

import hashlib
import io
import os
import shutil
import subprocess
import threading
import urllib.request
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple
from urllib.parse import unquote, urlparse

MAX_ARTWORK_BYTES = 2 * 1024 * 1024


class SpotifyService:
    """Thread-safe Linux MPRIS D-Bus controller and artwork fetcher for Spotify."""

    MPRIS_OBJ = "/org/mpris/MediaPlayer2"
    MPRIS_ROOT_IFACE = "org.mpris.MediaPlayer2"
    MPRIS_PLAYER_IFACE = "org.mpris.MediaPlayer2.Player"
    DBUS_PROPS_IFACE = "org.freedesktop.DBus.Properties"

    def __init__(self, logger: Any, bus_factory: Optional[Callable[[], Any]] = None) -> None:
        self._logger = logger
        self._bus_factory = bus_factory
        self._lock = threading.Lock()
        self._art_cache_url: str = ""
        self._art_cache_bytes: bytes = b""
        self._art_cache_mime: str = "image/jpeg"

    def _get_bus(self) -> Any:
        if self._bus_factory is not None:
            return self._bus_factory()
        import dbus  # type: ignore

        return dbus.SessionBus()

    @staticmethod
    def find_spotify_binary() -> Optional[List[str]]:
        """Return launch argv for locally installed Spotify desktop client, if present."""
        which_sp = shutil.which("spotify")
        if which_sp:
            return [which_sp]
        for candidate in ("/snap/bin/spotify", "/usr/bin/spotify", "/usr/local/bin/spotify"):
            if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
                return [candidate]
        flatpak = shutil.which("flatpak")
        if flatpak:
            try:
                res = subprocess.run(
                    [flatpak, "info", "com.spotify.Client"],
                    capture_output=True,
                    timeout=2,
                    check=False,
                )
                if res.returncode == 0:
                    return [flatpak, "run", "com.spotify.Client"]
            except Exception:
                pass
        return None

    def _find_player_bus_name(self, bus: Any) -> Optional[str]:
        names = [str(n) for n in bus.list_names()]
        if "org.mpris.MediaPlayer2.spotify" in names:
            return "org.mpris.MediaPlayer2.spotify"
        for name in sorted(names):
            if name.startswith("org.mpris.MediaPlayer2.spotify"):
                return name
        return None

    def _get_interfaces(self, bus: Any, bus_name: str) -> Tuple[Any, Any, Any]:
        import dbus  # type: ignore

        obj = bus.get_object(bus_name, self.MPRIS_OBJ)
        props = dbus.Interface(obj, self.DBUS_PROPS_IFACE)
        player = dbus.Interface(obj, self.MPRIS_PLAYER_IFACE)
        root = dbus.Interface(obj, self.MPRIS_ROOT_IFACE)
        return props, player, root

    def status(self) -> Dict[str, Any]:
        """Return current Spotify playback status, track metadata, capabilities, and progress."""
        installed = self.find_spotify_binary() is not None
        try:
            bus = self._get_bus()
            bus_name = self._find_player_bus_name(bus)
            if not bus_name:
                return {
                    "ok": True,
                    "running": False,
                    "installed": installed,
                    "playback_status": "Stopped",
                    "title": "",
                    "artist": "",
                    "album": "",
                    "art_url": "",
                    "art_id": "",
                    "has_artwork": False,
                    "position_s": 0.0,
                    "duration_s": 0.0,
                    "shuffle": False,
                    "loop_status": "None",
                    "volume": None,
                    "supported_seek": False,
                    "supported_shuffle": False,
                    "supported_repeat": False,
                    "supported_volume": False,
                }

            props, _player, _root = self._get_interfaces(bus, bus_name)
            all_props = dict(props.GetAll(self.MPRIS_PLAYER_IFACE))
            # Some Spotify builds update Position cleanly via explicit Properties.Get
            try:
                pos_raw = props.Get(self.MPRIS_PLAYER_IFACE, "Position")
            except Exception:
                pos_raw = all_props.get("Position", 0)

            meta = dict(all_props.get("Metadata", {}) or {})
            title = str(meta.get("xesam:title", "") or "")
            raw_artist = meta.get("xesam:artist")
            if isinstance(raw_artist, (list, tuple)):
                artist = ", ".join(str(a) for a in raw_artist if str(a).strip())
            elif raw_artist is not None:
                artist = str(raw_artist)
            else:
                artist = ""
            album = str(meta.get("xesam:album", "") or "")
            art_url = str(meta.get("mpris:artUrl", "") or "")
            art_id = hashlib.sha256(art_url.encode("utf-8")).hexdigest()[:16] if art_url else ""
            track_id = str(meta.get("mpris:trackid", "") or "")

            length_us = int(meta.get("mpris:length", 0) or 0)
            duration_s = max(0.0, length_us / 1_000_000.0)
            position_s = max(0.0, min(duration_s, int(pos_raw or 0) / 1_000_000.0)) if duration_s > 0 else max(0.0, int(pos_raw or 0) / 1_000_000.0)

            has_shuffle = "Shuffle" in all_props
            has_loop = "LoopStatus" in all_props
            has_vol = "Volume" in all_props and all_props.get("Volume") is not None
            vol_val = float(all_props["Volume"]) if has_vol else None
            if vol_val is not None and (vol_val < 0.0 or vol_val > 1.5):
                has_vol = False
                vol_val = None

            return {
                "ok": True,
                "running": True,
                "installed": True,
                "bus_name": bus_name,
                "playback_status": str(all_props.get("PlaybackStatus", "Stopped") or "Stopped"),
                "title": title,
                "artist": artist,
                "album": album,
                "art_url": art_url,
                "art_id": art_id,
                "has_artwork": bool(art_url),
                "track_id": track_id,
                "position_s": round(position_s, 2),
                "duration_s": round(duration_s, 2),
                "shuffle": bool(all_props.get("Shuffle", False)),
                "loop_status": str(all_props.get("LoopStatus", "None") or "None"),
                "volume": round(max(0.0, min(1.0, vol_val)), 3) if vol_val is not None else None,
                "can_play": bool(all_props.get("CanPlay", True)),
                "can_pause": bool(all_props.get("CanPause", True)),
                "can_next": bool(all_props.get("CanGoNext", True)),
                "can_prev": bool(all_props.get("CanGoPrevious", True)),
                "supported_seek": bool(all_props.get("CanSeek", False)) and bool(track_id),
                "supported_shuffle": has_shuffle,
                "supported_repeat": has_loop,
                "supported_volume": has_vol,
            }
        except Exception as e:
            return {
                "ok": True,
                "running": False,
                "installed": installed,
                "playback_status": "Stopped",
                "title": "",
                "artist": "",
                "album": "",
                "art_url": "",
                "art_id": "",
                "has_artwork": False,
                "position_s": 0.0,
                "duration_s": 0.0,
                "shuffle": False,
                "loop_status": "None",
                "volume": None,
                "supported_seek": False,
                "supported_shuffle": False,
                "supported_repeat": False,
                "supported_volume": False,
                "note": str(e),
            }

    @staticmethod
    def _normalize_image_for_ios(raw: bytes) -> Tuple[bytes, str]:
        """Ensure returned artwork bytes are PNG or JPEG compatible with legacy UIImage."""
        if raw[:8] == b"\x89PNG\r\n\x1a\n":
            return raw, "image/png"
        if raw[:2] == b"\xff\xd8":
            return raw, "image/jpeg"
        try:
            from PIL import Image  # type: ignore

            im = Image.open(io.BytesIO(raw)).convert("RGB")
            im.thumbnail((512, 512))
            buf = io.BytesIO()
            im.save(buf, format="JPEG", quality=88)
            return buf.getvalue(), "image/jpeg"
        except Exception:
            return raw, "image/jpeg"

    def get_artwork(self) -> Tuple[bytes, str]:
        """Fetch current track artwork bytes and MIME type cleanly from local cache or HTTPS CDN."""
        st = self.status()
        art_url = str(st.get("art_url", "") or "").strip()
        if not st.get("running") or not art_url:
            raise FileNotFoundError("No Spotify album artwork available")

        with self._lock:
            if art_url == self._art_cache_url and self._art_cache_bytes:
                return self._art_cache_bytes, self._art_cache_mime

        parsed = urlparse(art_url)
        raw = b""
        if parsed.scheme == "file":
            fp = Path(unquote(parsed.path)).resolve()
            if not fp.is_file():
                raise FileNotFoundError("Artwork file missing")
            if fp.stat().st_size > MAX_ARTWORK_BYTES:
                raise ValueError("Artwork exceeds 2 MB limit")
            raw = fp.read_bytes()
        elif parsed.scheme in ("http", "https"):
            req = urllib.request.Request(art_url, headers={"User-Agent": "LINK-by-Shuraim/0.5.1"})
            with urllib.request.urlopen(req, timeout=4.0) as resp:
                raw = resp.read(MAX_ARTWORK_BYTES + 1)
                if len(raw) > MAX_ARTWORK_BYTES:
                    raise ValueError("Artwork exceeds 2 MB limit")
        else:
            raise ValueError(f"Unsupported artwork URI scheme: {parsed.scheme}")

        data, mime = self._normalize_image_for_ios(raw)
        with self._lock:
            self._art_cache_url = art_url
            self._art_cache_bytes = data
            self._art_cache_mime = mime
        return data, mime

    def perform_action(self, action: str, args: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
        """Execute playback/shuffle/repeat/seek/volume action on active Spotify MPRIS session."""
        import dbus  # type: ignore

        params = args if isinstance(args, dict) else {}
        if action == "launch":
            return self.launch()

        bus = self._get_bus()
        bus_name = self._find_player_bus_name(bus)
        if not bus_name:
            return {"ok": False, "running": False, "error": "Spotify is not running on the MacBook"}

        props, player, _root = self._get_interfaces(bus, bus_name)
        act = action.strip().lower()

        if act in ("play_pause", "playpause"):
            player.PlayPause()
        elif act == "play":
            player.Play()
        elif act == "pause":
            player.Pause()
        elif act == "next":
            player.Next()
        elif act in ("previous", "prev"):
            player.Previous()
        elif act == "seek":
            st = self.status()
            if not st.get("supported_seek"):
                return {"ok": False, "error": "Seek is not supported for the current Spotify item"}
            dur = float(st.get("duration_s", 0.0) or 0.0)
            pos_s = max(0.0, float(params.get("position_s", 0.0)))
            if dur > 0.0:
                pos_s = min(dur, pos_s)
            tid = str(st.get("track_id", "") or "")
            player.SetPosition(dbus.ObjectPath(tid), dbus.Int64(int(pos_s * 1_000_000)))
        elif act == "shuffle":
            cur_val = bool(props.Get(self.MPRIS_PLAYER_IFACE, "Shuffle"))
            nxt = bool(params["value"]) if "value" in params else (not cur_val)
            props.Set(self.MPRIS_PLAYER_IFACE, "Shuffle", dbus.Boolean(nxt))
        elif act == "repeat":
            if "mode" in params and str(params["mode"]) in ("None", "Playlist", "Track"):
                nxt_mode = str(params["mode"])
            else:
                cur_mode = str(props.Get(self.MPRIS_PLAYER_IFACE, "LoopStatus") or "None")
                cycle = {"None": "Playlist", "Playlist": "Track", "Track": "None"}
                nxt_mode = cycle.get(cur_mode, "None")
            props.Set(self.MPRIS_PLAYER_IFACE, "LoopStatus", dbus.String(nxt_mode))
        elif act == "volume":
            lvl = max(0.0, min(1.0, float(params.get("level", 0.5))))
            props.Set(self.MPRIS_PLAYER_IFACE, "Volume", dbus.Double(lvl))
        else:
            return {"ok": False, "error": f"Unknown Spotify action: {action}"}

        return self.status()

    def launch(self) -> Dict[str, Any]:
        """Launch or raise the desktop Spotify application cleanly in the background."""
        try:
            bus = self._get_bus()
            bus_name = self._find_player_bus_name(bus)
            if bus_name:
                try:
                    _props, _player, root = self._get_interfaces(bus, bus_name)
                    root.Raise()
                except Exception:
                    pass
                st = self.status()
                st["launched"] = False
                return st
        except Exception:
            pass

        argv = self.find_spotify_binary()
        if not argv:
            return {"ok": False, "running": False, "installed": False, "error": "Spotify desktop app is not installed on this MacBook"}

        if os.environ.get("SHURAIMS_LINK_TEST_MODE") == "1":
            return {"ok": True, "running": False, "installed": True, "launched": True}

        subprocess.Popen(
            argv,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            stdin=subprocess.DEVNULL,
            start_new_session=True,
        )
        self._logger.info("Launched Spotify desktop application (%s)", argv[0])
        return {"ok": True, "running": False, "installed": True, "launched": True}
