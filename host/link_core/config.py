"""Configuration, paths, and structured logging for Shuraim's LINK."""

import json
import logging
import os
from pathlib import Path
from typing import Any, Dict

CONFIG_DIR = Path(os.environ.get("SHURAIMS_LINK_CONFIG_DIR", Path.home() / ".config" / "shuraims-link"))
STATE_DIR = Path(os.environ.get("SHURAIMS_LINK_STATE_DIR", Path.home() / ".local" / "state" / "shuraims-link"))
DEFAULT_SHARED_DIR = Path(os.environ.get("SHURAIMS_LINK_SHARED_DIR", Path.home() / "ShuraimsLinkShared"))


def ensure_dirs() -> None:
    """Create configuration, state, and shared directories with safe permissions."""
    CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    os.chmod(CONFIG_DIR, 0o700)
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    DEFAULT_SHARED_DIR.mkdir(parents=True, exist_ok=True)
    (DEFAULT_SHARED_DIR / "Scans").mkdir(parents=True, exist_ok=True)


def get_logger(name: str = "shuraims-link") -> logging.Logger:
    """Return a structured logger writing to stderr and rotating state log."""
    ensure_dirs()
    logger = logging.getLogger(name)
    if logger.handlers:
        return logger
    logger.setLevel(logging.INFO)
    fmt = logging.Formatter("%(asctime)s [%(levelname)s] %(name)s: %(message)s")

    sh = logging.StreamHandler()
    sh.setFormatter(fmt)
    logger.addHandler(sh)

    try:
        from logging.handlers import RotatingFileHandler
        fh = RotatingFileHandler(STATE_DIR / "link.log", maxBytes=2 * 1024 * 1024, backupCount=3)
        fh.setFormatter(fmt)
        logger.addHandler(fh)
    except OSError:
        pass
    return logger


def load_json(path: Path, default: Any) -> Any:
    """Load JSON safely, returning `default` if absent or invalid."""
    try:
        if path.is_file():
            return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        pass
    return default


def save_json(path: Path, data: Any, mode: int = 0o600) -> None:
    """Atomically write JSON to disk with restricted permissions."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, indent=2, sort_keys=False) + "\n", encoding="utf-8")
    os.chmod(tmp, mode)
    tmp.replace(path)


ALLOWED_SCALES = (1.0, 1.25, 1.5, 1.75, 2.0)
DEFAULT_DISPLAY_PROFILE = "retina"
DEFAULT_DISPLAY_SCALE = 1.25


def format_scale(scale: float) -> str:
    """Format fractional or integer scale cleanly (e.g. 1.0, 1.25, 1.5, 1.75, 2.0)."""
    for preset, text in ((1.0, "1.0"), (1.25, "1.25"), (1.5, "1.5"), (1.75, "1.75"), (2.0, "2.0")):
        if abs(float(scale) - preset) < 0.03:
            return text
    return f"{float(scale):.2f}".rstrip("0").rstrip(".")


def normalize_preset_scale(raw: Any) -> Any:
    """Normalize percentage or multiplier (100/125/150/175/200 or 1.0..2.0); return None if invalid."""
    try:
        sc = float(raw)
    except (TypeError, ValueError):
        return None
    if sc > 10.0:
        sc = sc / 100.0
    for preset in ALLOWED_SCALES:
        if abs(sc - preset) <= 0.03:
            return preset
    return None


def default_config() -> Dict[str, Any]:
    """Return default ecosystem settings."""
    return {
        "shared_dir": str(DEFAULT_SHARED_DIR),
        "project_roots": [
            str(Path.home() / "Projects"),
            str(Path.home() / "Desktop"),
        ],
        "wifi_enabled": False,
        "wifi_display_port": 8765,
        "wifi_hub_port": 8767,
        "v041_migrated": True,
        "display": {
            "profile": DEFAULT_DISPLAY_PROFILE,
            "mode": "extend",
            "width": 2048,
            "height": 1536,
            "fps": 45,
            "quality": 82,
            "adaptive": True,
            "scale": DEFAULT_DISPLAY_SCALE,
            "tile_size": 256,
            "profile_manual": False,
            "scale_manual": False,
        },
    }


def _read_stream_conf_dict() -> Dict[str, str]:
    conf_path = CONFIG_DIR / "stream.conf"
    out: Dict[str, str] = {}
    if conf_path.is_file():
        for raw in conf_path.read_text(encoding="utf-8", errors="ignore").splitlines():
            line = raw.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            out[k.strip()] = v.strip()
    return out


def load_config() -> Dict[str, Any]:
    """Load merged host configuration, applying one-time v0.4.1 Retina default migration."""
    ensure_dirs()
    cfg = default_config()
    cfg_path = CONFIG_DIR / "config.json"
    raw = load_json(cfg_path, None)
    was_migrated = isinstance(raw, dict) and bool(raw.get("v041_migrated", False))
    if isinstance(raw, dict):
        for k, v in raw.items():
            if k == "display" and isinstance(v, dict):
                cfg["display"].update(v)
            else:
                cfg[k] = v

    if not was_migrated:
        disp = cfg["display"]
        stream_vals = _read_stream_conf_dict()
        # Migrate legacy implicit 'balanced' default to Native Retina Quality
        cur_prof = str(disp.get("profile") or stream_vals.get("LINK_PROFILE") or "balanced")
        if cur_prof == "balanced" and not disp.get("profile_manual", False):
            disp["profile"] = DEFAULT_DISPLAY_PROFILE
        if disp.get("profile") in ("retina", "retina-performance"):
            disp["width"] = 2048
            disp["height"] = 1536
            disp["fps"] = 60 if disp["profile"] == "retina-performance" else 45
            disp["quality"] = 66 if disp["profile"] == "retina-performance" else 82
            disp["tile_size"] = int(disp.get("tile_size") or 256)
        if not disp.get("scale_manual", False):
            disp["scale"] = DEFAULT_DISPLAY_SCALE
        cfg["v041_migrated"] = True

        # Persist migration once if user already had config.json or stream.conf on disk
        if raw is not None or (CONFIG_DIR / "stream.conf").is_file():
            save_json(cfg_path, cfg, mode=0o600)
            sc_updates: Dict[str, str] = {}
            if not stream_vals.get("LINK_PROFILE") or (stream_vals.get("LINK_PROFILE") == "balanced" and not disp.get("profile_manual", False)):
                sc_updates["LINK_PROFILE"] = str(disp["profile"])
            if not stream_vals.get("LINK_SCALE") or not disp.get("scale_manual", False):
                sc_updates["LINK_SCALE"] = format_scale(float(disp["scale"]))
            if sc_updates:
                update_stream_conf(sc_updates)
    return cfg


def save_config(cfg: Dict[str, Any]) -> None:
    """Persist host configuration."""
    ensure_dirs()
    save_json(CONFIG_DIR / "config.json", cfg, mode=0o600)


def update_stream_conf(updates: Dict[str, str]) -> Path:
    """Atomically update key=value pairs in ~/.config/shuraims-link/stream.conf."""
    ensure_dirs()
    conf_path = CONFIG_DIR / "stream.conf"
    lines: Dict[str, str] = {}
    if conf_path.is_file():
        for raw in conf_path.read_text(encoding="utf-8").splitlines():
            line = raw.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            lines[k.strip()] = v.strip()
    for k, v in updates.items():
        lines[str(k)] = str(v)
    body = "".join(f"{k}={v}\n" for k, v in lines.items())
    tmp = conf_path.with_suffix(".conf.tmp")
    tmp.write_text(body, encoding="utf-8")
    os.chmod(tmp, 0o600)
    tmp.replace(conf_path)
    return conf_path

