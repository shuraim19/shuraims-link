"""Camera stream frame receiver & Document capture storage (Module 7)."""

import threading
import time
from pathlib import Path
from typing import Any, Dict, Optional

from .config import DEFAULT_SHARED_DIR, STATE_DIR


class CameraService:
    """Receives JPEG frames from the iPad camera and stores document captures."""

    def __init__(self, logger: Any) -> None:
        self._logger = logger
        self._lock = threading.Lock()
        self._latest_cam_jpeg: Optional[bytes] = None
        self._cam_frames: int = 0

    def receive_camera_frame(self, jpeg_bytes: bytes, is_document: bool = False) -> Dict[str, Any]:
        if not jpeg_bytes or len(jpeg_bytes) > 8 * 1024 * 1024:
            return {"ok": False, "error": "Invalid frame size"}
        if is_document:
            scans_dir = DEFAULT_SHARED_DIR / "Scans"
            scans_dir.mkdir(parents=True, exist_ok=True)
            out = scans_dir / f"scan_{int(time.time())}.jpg"
            out.write_bytes(jpeg_bytes)
            self._logger.info("Document capture saved: %s (%d bytes)", out, len(jpeg_bytes))
            return {"ok": True, "saved": str(out), "rel_path": f"Scans/{out.name}", "size": len(jpeg_bytes)}

        with self._lock:
            self._latest_cam_jpeg = jpeg_bytes
            self._cam_frames += 1
        latest_path = STATE_DIR / "ipad_camera_latest.jpg"
        tmp = latest_path.with_suffix(".tmp")
        tmp.write_bytes(jpeg_bytes)
        tmp.replace(latest_path)
        return {"ok": True, "frames": self._cam_frames, "bytes": len(jpeg_bytes)}

    def latest_camera_frame(self) -> Optional[bytes]:
        with self._lock:
            return self._latest_cam_jpeg
