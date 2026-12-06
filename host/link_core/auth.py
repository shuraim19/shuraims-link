"""Device pairing, HMAC-SHA256 authentication, and session token verification."""

import hashlib
import hmac
import secrets
import threading
import time
from typing import Dict, Optional, Tuple

from .config import CONFIG_DIR, load_json, save_json

PAIRING_FILE = CONFIG_DIR / "paired_devices.json"
TOKEN_TTL_SECONDS = 3600
MAX_PIN_FAILURES = 5
LOCKOUT_SECONDS = 60
REPLAY_WINDOW_SECONDS = 120


def hmac_proof(key: bytes, tag: str, client_nonce: str, server_nonce: str) -> str:
    """Match IPSCrypto.m `IPSProof`: HMAC-SHA256(key, 'tag:cn:sn')."""
    msg = f"{tag}:{client_nonce}:{server_nonce}".encode("utf-8")
    return hmac.new(key, msg, hashlib.sha256).hexdigest()


def sign_http_request(
    device_key_hex: str,
    method: str,
    path: str,
    timestamp: str,
    nonce: str,
    body: bytes = b"",
) -> str:
    """Compute canonical HMAC-SHA256 signature for HTTP/USB hub requests."""
    key = bytes.fromhex(device_key_hex)
    body_hash = hashlib.sha256(body).hexdigest()
    payload = f"{method.upper()}\n{path}\n{timestamp}\n{nonce}\n{body_hash}".encode("utf-8")
    return hmac.new(key, payload, hashlib.sha256).hexdigest()


class AuthManager:
    """Manages paired iPads, PIN challenges, lockout, and signed hub requests."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._devices: Dict[str, Dict] = {}
        self._pairing_mtime_ns: int = -1
        self._load_if_changed()
        self._active_pin: Optional[str] = None
        self._pin_expires: float = 0.0
        self._failures: Dict[str, Tuple[int, float]] = {}  # addr -> (count, lockout_until)
        self._tokens: Dict[str, Tuple[str, float]] = {}    # token -> (device_id, expires)
        self._seen_nonces: Dict[str, float] = {}           # nonce -> expires

    def _load_if_changed(self) -> None:
        try:
            mtime = PAIRING_FILE.stat().st_mtime_ns
        except OSError:
            mtime = -1
        if mtime != self._pairing_mtime_ns:
            data = load_json(PAIRING_FILE, {})
            if isinstance(data, dict):
                self._devices = data
            self._pairing_mtime_ns = mtime

    def reload(self) -> None:
        with self._lock:
            self._pairing_mtime_ns = -1
            self._load_if_changed()

    def _persist(self) -> None:
        save_json(PAIRING_FILE, self._devices, mode=0o600)
        try:
            self._pairing_mtime_ns = PAIRING_FILE.stat().st_mtime_ns
        except OSError:
            pass

    def generate_pin(self, ttl_seconds: int = 300) -> str:
        """Create a fresh 4-digit pairing PIN for Wi-Fi pairing."""
        with self._lock:
            pin = f"{secrets.randbelow(10000):04d}"
            self._active_pin = pin
            self._pin_expires = time.monotonic() + ttl_seconds
            return pin

    def current_pin(self) -> Optional[str]:
        with self._lock:
            if self._active_pin and time.monotonic() < self._pin_expires:
                return self._active_pin
            return None

    def list_devices(self) -> Dict[str, Dict]:
        with self._lock:
            return {
                dev_id: {
                    "name": info.get("name", "iPad"),
                    "paired_via": info.get("paired_via", "unknown"),
                    "paired_at": info.get("paired_at", 0),
                    "last_seen": info.get("last_seen", 0),
                }
                for dev_id, info in self._devices.items()
            }

    def forget_device(self, device_id: str) -> bool:
        with self._lock:
            if device_id in self._devices:
                del self._devices[device_id]
                self._persist()
                return True
            return False

    def pair_usb_device(self, device_id: str, name: str = "iPad") -> str:
        """Pair or retrieve key for a trusted USB-connected device."""
        if not self._valid_device_id(device_id):
            raise ValueError("Invalid device_id")
        with self._lock:
            existing = self._devices.get(device_id)
            if existing and isinstance(existing.get("key"), str) and len(existing["key"]) == 64:
                existing["last_seen"] = int(time.time())
                if name:
                    existing["name"] = name
                self._persist()
                return existing["key"]
            key_hex = secrets.token_hex(32)
            now = int(time.time())
            self._devices[device_id] = {
                "key": key_hex,
                "name": name or "iPad",
                "paired_via": "usb",
                "paired_at": now,
                "last_seen": now,
            }
            self._persist()
            return key_hex

    def get_device_key(self, device_id: str) -> Optional[str]:
        with self._lock:
            self._load_if_changed()
            info = self._devices.get(device_id)
            if info and isinstance(info.get("key"), str):
                return info["key"]
            return None

    def is_locked(self, peer: str) -> bool:
        with self._lock:
            count, until = self._failures.get(peer, (0, 0.0))
            if until > time.monotonic():
                return True
            if until > 0.0:
                self._failures.pop(peer, None)
            return False

    def record_failure(self, peer: str) -> bool:
        """Record auth failure; returns True if peer is now locked out."""
        with self._lock:
            count, until = self._failures.get(peer, (0, 0.0))
            now = time.monotonic()
            if until > now:
                return True
            count += 1
            if count >= MAX_PIN_FAILURES:
                self._failures[peer] = (count, now + LOCKOUT_SECONDS)
                return True
            self._failures[peer] = (count, 0.0)
            return False

    def clear_failures(self, peer: str) -> None:
        with self._lock:
            self._failures.pop(peer, None)

    def verify_pin_proof(self, peer: str, client_nonce: str, server_nonce: str, proof: str) -> bool:
        with self._lock:
            if not self._active_pin or time.monotonic() >= self._pin_expires:
                return False
            expected = hmac_proof(self._active_pin.encode("utf-8"), "P", client_nonce, server_nonce)
            ok = hmac.compare_digest(expected, proof)
        if ok:
            self.clear_failures(peer)
        else:
            self.record_failure(peer)
        return ok

    def issue_session_token(self, device_id: str) -> str:
        """Issue short-lived bearer token after verified handshake."""
        token = secrets.token_hex(24)
        with self._lock:
            now = time.monotonic()
            # Prune expired tokens
            self._tokens = {k: v for k, v in self._tokens.items() if v[1] > now}
            self._tokens[token] = (device_id, now + TOKEN_TTL_SECONDS)
        return token

    def verify_hub_request(
        self,
        headers: Dict[str, str],
        method: str,
        path: str,
        body: bytes,
        is_usb_bridge: bool = False,
    ) -> Tuple[bool, Optional[str], str]:
        """Authenticate an incoming Hub API request.

        Both Wi-Fi and USB bridge requests must present either:
        1) Valid HMAC-SHA256 headers (`X-Link-Device`, `X-Link-Timestamp`,
           `X-Link-Nonce`, `X-Link-Signature`), OR
        2) Valid session token (`X-Link-Token`) paired with `X-Link-Device`.
        """
        norm = {k.lower(): v for k, v in headers.items()}
        dev_id = norm.get("x-link-device", "").strip()
        token = norm.get("x-link-token", "").strip()

        if token:
            with self._lock:
                entry = self._tokens.get(token)
                if entry and entry[1] > time.monotonic() and (not dev_id or dev_id == entry[0]):
                    return True, entry[0], "token"
            return False, None, "Invalid or expired session token"

        if not self._valid_device_id(dev_id):
            return False, None, "Missing or invalid X-Link-Device"

        key_hex = self.get_device_key(dev_id)
        if not key_hex:
            return False, None, "Device not paired"

        ts_str = norm.get("x-link-timestamp", "").strip()
        nonce = norm.get("x-link-nonce", "").strip()
        sig = norm.get("x-link-signature", "").strip()
        if not ts_str or not nonce or not sig:
            return False, None, "Missing HMAC authentication headers"

        try:
            ts = int(ts_str)
        except ValueError:
            return False, None, "Invalid X-Link-Timestamp"

        now = int(time.time())
        if abs(now - ts) > REPLAY_WINDOW_SECONDS:
            return False, None, "Timestamp outside replay window"

        with self._lock:
            mono = time.monotonic()
            self._seen_nonces = {k: exp for k, exp in self._seen_nonces.items() if exp > mono}
            nonce_key = f"{dev_id}:{nonce}"
            if nonce_key in self._seen_nonces:
                return False, None, "Replayed nonce"
            self._seen_nonces[nonce_key] = mono + REPLAY_WINDOW_SECONDS

        expected = sign_http_request(key_hex, method, path, ts_str, nonce, body)
        if not hmac.compare_digest(expected, sig):
            return False, None, "Invalid request signature"

        with self._lock:
            if dev_id in self._devices:
                self._devices[dev_id]["last_seen"] = now
        return True, dev_id, "usb-hmac" if is_usb_bridge else "wifi-hmac"

    @staticmethod
    def _valid_device_id(device_id: str) -> bool:
        if not isinstance(device_id, str) or len(device_id) != 32:
            return False
        try:
            int(device_id, 16)
            return True
        except ValueError:
            return False
