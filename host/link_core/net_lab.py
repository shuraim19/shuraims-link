"""Network Laboratory (Module 7): authorized diagnostics, TCP/UDP labs, throughput & CSE notes."""

import ipaddress
import json
import os
import shutil
import socket
import subprocess
import threading
import time
from typing import Any, Dict, List, Optional

from .config import CONFIG_DIR, load_json, save_json

AUTH_TARGETS_FILE = CONFIG_DIR / "authorized_targets.json"

EDUCATIONAL_NOTES: Dict[str, str] = {
    "ip": "Network Layer (L3): IP addresses identify interfaces across subnets; the routing table picks the next-hop gateway via longest-prefix match.",
    "ping": "ICMP Echo Request/Reply (L3): Measures round-trip time (RTT) and packet loss; firewalls may drop ICMP even when TCP works.",
    "dns": "Application Layer (L7 over UDP/TCP 53): Translates domain names into A/AAAA records via recursive resolvers and TTL caches.",
    "tcp": "Transport Layer (L4): Connection-oriented stream using a 3-way handshake (SYN, SYN-ACK, ACK), sequence numbers, and congestion control.",
    "udp": "Transport Layer (L4): Connectionless datagrams with minimal 8-byte header; zero handshake latency, no built-in retransmission or ordering.",
    "throughput": "Bandwidth-Delay Product: Effective TCP throughput depends on window size, RTT, and USB/Wi-Fi link framing overhead.",
    "http": "Application Layer (L7): Stateless request/response over TCP; breakdown shows TCP connect, server TTFB, and payload transfer.",
}


class NetworkLab:
    """Provides authorized network experiments and diagnostics."""

    def __init__(self, logger: Any) -> None:
        self._logger = logger
        self._lock = threading.Lock()
        self._tcp_echo_srv: Optional[socket.socket] = None
        self._tcp_echo_port: Optional[int] = None
        self._udp_echo_srv: Optional[socket.socket] = None
        self._udp_echo_port: Optional[int] = None
        self._echo_stop = threading.Event()
        self._echo_log: List[str] = []

    def get_authorized_targets(self) -> List[str]:
        targets = load_json(AUTH_TARGETS_FILE, ["127.0.0.1", "localhost"])
        return targets if isinstance(targets, list) else ["127.0.0.1", "localhost"]

    def add_authorized_target(self, target: str) -> List[str]:
        t = target.strip()
        if not t or len(t) > 128 or any(c.isspace() for c in t):
            raise ValueError("Invalid target host")
        targets = self.get_authorized_targets()
        if t not in targets:
            targets.append(t)
            save_json(AUTH_TARGETS_FILE, targets, mode=0o600)
        return targets

    def is_target_authorized(self, target: str) -> bool:
        t = target.strip().lower()
        if t in ("localhost", "127.0.0.1", "::1"):
            return True
        if t in [x.lower() for x in self.get_authorized_targets()]:
            return True
        # Allow explicit RFC1918 / link-local local network hosts for lab use
        try:
            ip = ipaddress.ip_address(t)
            return ip.is_loopback or ip.is_private or ip.is_link_local
        except ValueError:
            return False

    def host_network_info(self) -> Dict[str, Any]:
        ifaces = []
        routes = []
        sockets = []
        try:
            r = subprocess.run(["ip", "-j", "addr"], capture_output=True, text=True, timeout=3, check=False)
            if r.returncode == 0:
                ifaces = json.loads(r.stdout)
        except Exception:
            pass
        try:
            r = subprocess.run(["ip", "-j", "route"], capture_output=True, text=True, timeout=3, check=False)
            if r.returncode == 0:
                routes = json.loads(r.stdout)
        except Exception:
            pass
        try:
            r = subprocess.run(["ss", "-tuln"], capture_output=True, text=True, timeout=3, check=False)
            if r.returncode == 0:
                sockets = r.stdout.splitlines()[:25]
        except Exception:
            pass
        return {
            "ok": True,
            "interfaces": ifaces,
            "routes": routes,
            "listening_sockets": sockets,
            "authorized_targets": self.get_authorized_targets(),
            "notes": EDUCATIONAL_NOTES,
        }

    def ping_host(self, target: str, count: int = 4) -> Dict[str, Any]:
        t = target.strip()
        if not self.is_target_authorized(t):
            return {"ok": False, "error": f"Target '{t}' is not in authorized targets allowlist. Add it explicitly first."}
        count = max(1, min(8, int(count)))
        res = subprocess.run(["ping", "-c", str(count), "-W", "2", t], capture_output=True, text=True, timeout=12, check=False)
        return {
            "ok": res.returncode == 0,
            "target": t,
            "output": (res.stdout + res.stderr).strip(),
            "note": EDUCATIONAL_NOTES["ping"],
        }

    def dns_lookup(self, domain: str, qtype: str = "A") -> Dict[str, Any]:
        d = domain.strip()
        if not d or len(d) > 253 or any(c.isspace() for c in d):
            return {"ok": False, "error": "Invalid domain"}
        qtype = qtype.upper()
        if qtype not in ("A", "AAAA", "MX", "TXT", "NS", "CNAME"):
            qtype = "A"
        t0 = time.monotonic()
        dig = shutil.which("dig")
        if dig:
            res = subprocess.run([dig, "+noall", "+answer", "+stats", d, qtype], capture_output=True, text=True, timeout=6, check=False)
            ms = round((time.monotonic() - t0) * 1000.0, 1)
            return {"ok": res.returncode == 0, "domain": d, "type": qtype, "elapsed_ms": ms, "output": res.stdout.strip(), "note": EDUCATIONAL_NOTES["dns"]}
        infos = socket.getaddrinfo(d, None)
        ms = round((time.monotonic() - t0) * 1000.0, 1)
        addrs = sorted({info[4][0] for info in infos})
        return {"ok": True, "domain": d, "type": qtype, "elapsed_ms": ms, "output": "\n".join(addrs), "note": EDUCATIONAL_NOTES["dns"]}

    def start_echo_servers(self, port: int = 19100) -> Dict[str, Any]:
        port = max(10000, min(60000, int(port)))
        with self._lock:
            self.stop_echo_servers()
            self._echo_stop.clear()
            self._echo_log.clear()

            tcp = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            tcp.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            tcp.bind(("127.0.0.1", port))
            tcp.listen(4)
            tcp.settimeout(0.5)
            self._tcp_echo_srv = tcp
            self._tcp_echo_port = port

            udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            udp.bind(("127.0.0.1", port))
            udp.settimeout(0.5)
            self._udp_echo_srv = udp
            self._udp_echo_port = port

            threading.Thread(target=self._tcp_loop, daemon=True).start()
            threading.Thread(target=self._udp_loop, daemon=True).start()

        return {"ok": True, "tcp_port": port, "udp_port": port, "bind": "127.0.0.1"}

    def stop_echo_servers(self) -> Dict[str, Any]:
        self._echo_stop.set()
        for s in (self._tcp_echo_srv, self._udp_echo_srv):
            if s:
                try:
                    s.close()
                except OSError:
                    pass
        self._tcp_echo_srv = None
        self._udp_echo_srv = None
        self._tcp_echo_port = None
        self._udp_echo_port = None
        return {"ok": True}

    def _tcp_loop(self) -> None:
        while not self._echo_stop.is_set() and self._tcp_echo_srv:
            try:
                conn, addr = self._tcp_echo_srv.accept()
                data = conn.recv(4096)
                if data:
                    conn.sendall(b"TCP_ECHO:" + data)
                    self._echo_log.append(f"TCP {addr[0]}:{addr[1]} -> {len(data)}B")
                conn.close()
            except socket.timeout:
                continue
            except OSError:
                break

    def _udp_loop(self) -> None:
        while not self._echo_stop.is_set() and self._udp_echo_srv:
            try:
                data, addr = self._udp_echo_srv.recvfrom(4096)
                if data:
                    self._udp_echo_srv.sendto(b"UDP_ECHO:" + data, addr)
                    self._echo_log.append(f"UDP {addr[0]}:{addr[1]} -> {len(data)}B")
            except socket.timeout:
                continue
            except OSError:
                break

    def run_socket_experiment(self, proto: str, host: str, port: int, payload: str) -> Dict[str, Any]:
        h = host.strip()
        if not self.is_target_authorized(h):
            return {"ok": False, "error": f"Target '{h}' is not authorized"}
        port = int(port)
        if not (1 <= port <= 65535):
            return {"ok": False, "error": "Invalid port"}
        msg = payload.encode("utf-8")[:2048]
        t0 = time.monotonic()
        if proto.lower() == "tcp":
            try:
                with socket.create_connection((h, port), timeout=3) as s:
                    t_conn = round((time.monotonic() - t0) * 1000.0, 2)
                    s.sendall(msg)
                    s.settimeout(2)
                    reply = s.recv(4096)
                    t_tot = round((time.monotonic() - t0) * 1000.0, 2)
                return {
                    "ok": True,
                    "proto": "TCP",
                    "connect_ms": t_conn,
                    "rtt_ms": t_tot,
                    "reply": reply.decode("utf-8", errors="replace"),
                    "note": EDUCATIONAL_NOTES["tcp"],
                }
            except OSError as e:
                return {"ok": False, "error": str(e), "note": EDUCATIONAL_NOTES["tcp"]}
        elif proto.lower() == "udp":
            try:
                with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                    s.settimeout(2)
                    s.sendto(msg, (h, port))
                    reply, _ = s.recvfrom(4096)
                    t_tot = round((time.monotonic() - t0) * 1000.0, 2)
                return {
                    "ok": True,
                    "proto": "UDP",
                    "rtt_ms": t_tot,
                    "reply": reply.decode("utf-8", errors="replace"),
                    "note": EDUCATIONAL_NOTES["udp"],
                }
            except OSError as e:
                return {"ok": False, "error": str(e), "note": EDUCATIONAL_NOTES["udp"]}
        return {"ok": False, "error": "Protocol must be tcp or udp"}

    def throughput_payload(self, size_kb: int = 1024) -> bytes:
        size_kb = max(64, min(8192, int(size_kb)))
        return os.urandom(64 * 1024) * (size_kb // 64)
