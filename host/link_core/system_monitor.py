"""Real-time Ubuntu Linux host metrics for System Dashboard (Module 4).

Reads directly from /proc, /sys, and standard tools with zero fake metrics.
Unavailable sensors are explicitly returned as None with status='unavailable'
so they are never confused with genuine zero readings.
"""

import json
import os
import shutil
import subprocess
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

from .config import load_config


class SystemMonitor:
    """Stateful collector computing CPU/network deltas cleanly across polls."""

    def __init__(self) -> None:
        self._prev_cpu: Dict[str, Tuple[int, int]] = {}
        self._prev_net: Dict[str, Tuple[int, int, float]] = {}
        self._prev_proc: Dict[int, Tuple[int, float]] = {}

    def snapshot(self) -> Dict[str, Any]:
        """Collect a complete system telemetry snapshot."""
        now = time.time()
        return {
            "timestamp": now,
            "hostname": os.uname().nodename,
            "kernel": os.uname().release,
            "cpu": self._cpu_metrics(),
            "temperatures": self._temperatures(),
            "fans": self._fans(),
            "memory": self._memory_metrics(),
            "gpu": self._gpu_metrics(),
            "disk": self._disk_metrics(),
            "battery": self._battery_metrics(),
            "network": self._network_metrics(),
            "uptime": self._uptime_metrics(),
            "processes": self._top_processes(limit=15),
            "docker": self._docker_status(),
            "display": self._display_metrics(),
        }

    def _cpu_metrics(self) -> Dict[str, Any]:
        cores: List[Dict[str, Any]] = []
        total_pct: Optional[float] = None
        try:
            with open("/proc/stat", "r", encoding="utf-8") as f:
                for line in f:
                    if not line.startswith("cpu"):
                        continue
                    parts = line.split()
                    name = parts[0]
                    vals = [int(x) for x in parts[1:]]
                    idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
                    total = sum(vals)
                    prev = self._prev_cpu.get(name)
                    self._prev_cpu[name] = (total, idle)
                    if prev is None:
                        pct = None
                    else:
                        dt = total - prev[0]
                        di = idle - prev[1]
                        pct = round(max(0.0, min(100.0, (dt - di) * 100.0 / dt)), 1) if dt > 0 else 0.0
                    if name == "cpu":
                        total_pct = pct
                    else:
                        cores.append({"core": name, "percent": pct})
        except OSError:
            return {"status": "unavailable", "total_percent": None, "cores": []}

        freqs_mhz: List[Optional[float]] = []
        try:
            with open("/proc/cpuinfo", "r", encoding="utf-8") as f:
                for line in f:
                    if line.startswith("cpu MHz"):
                        freqs_mhz.append(round(float(line.split(":", 1)[1].strip()), 0))
        except OSError:
            pass

        for idx, c in enumerate(cores):
            c["freq_mhz"] = freqs_mhz[idx] if idx < len(freqs_mhz) else None

        return {
            "status": "ok" if total_pct is not None else "warming_up",
            "total_percent": total_pct,
            "core_count": len(cores),
            "cores": cores,
        }

    def _temperatures(self) -> Dict[str, Any]:
        sensors: List[Dict[str, Any]] = []
        package_c: Optional[float] = None
        hwmon_root = Path("/sys/class/hwmon")
        if hwmon_root.is_dir():
            for hw in sorted(hwmon_root.iterdir()):
                try:
                    drv = (hw / "name").read_text(encoding="utf-8").strip()
                except OSError:
                    continue
                if drv not in ("coretemp", "acpitz", "pch_haswell"):
                    continue
                for temp_input in sorted(hw.glob("temp*_input")):
                    prefix = temp_input.name[:-6]
                    label_file = hw / f"{prefix}_label"
                    try:
                        raw = int(temp_input.read_text(encoding="utf-8").strip())
                        temp_c = round(raw / 1000.0, 1)
                        label = (
                            label_file.read_text(encoding="utf-8").strip()
                            if label_file.is_file()
                            else f"{drv}:{prefix}"
                        )
                        if -40.0 < temp_c < 130.0:
                            sensors.append({"driver": drv, "label": label, "temp_c": temp_c})
                            if drv == "coretemp" and ("Package" in label or package_c is None):
                                package_c = temp_c
                    except (OSError, ValueError):
                        continue
        if not sensors:
            return {"status": "unavailable", "package_c": None, "sensors": []}
        return {"status": "ok", "package_c": package_c, "sensors": sensors}

    def _fans(self) -> Dict[str, Any]:
        fans: List[Dict[str, Any]] = []
        hwmon_root = Path("/sys/class/hwmon")
        if hwmon_root.is_dir():
            for hw in sorted(hwmon_root.iterdir()):
                for fan_input in sorted(hw.glob("fan*_input")):
                    prefix = fan_input.name[:-6]
                    label_file = hw / f"{prefix}_label"
                    try:
                        rpm = int(fan_input.read_text(encoding="utf-8").strip())
                        label = label_file.read_text(encoding="utf-8").strip() if label_file.is_file() else prefix
                        fans.append({"label": label, "rpm": rpm})
                    except (OSError, ValueError):
                        continue
        return {"status": "ok" if fans else "unavailable", "fans": fans}

    def _memory_metrics(self) -> Dict[str, Any]:
        info: Dict[str, int] = {}
        try:
            with open("/proc/meminfo", "r", encoding="utf-8") as f:
                for line in f:
                    if ":" not in line:
                        continue
                    k, v = line.split(":", 1)
                    num = v.strip().split()[0]
                    info[k] = int(num) * 1024
        except OSError:
            return {"status": "unavailable"}

        mem_total = info.get("MemTotal", 0)
        mem_avail = info.get("MemAvailable", info.get("MemFree", 0))
        mem_used = max(0, mem_total - mem_avail)
        swap_total = info.get("SwapTotal", 0)
        swap_free = info.get("SwapFree", 0)
        swap_used = max(0, swap_total - swap_free)
        return {
            "status": "ok",
            "total_bytes": mem_total,
            "available_bytes": mem_avail,
            "used_bytes": mem_used,
            "used_percent": round(mem_used * 100.0 / mem_total, 1) if mem_total else 0.0,
            "swap_total_bytes": swap_total,
            "swap_used_bytes": swap_used,
            "swap_percent": round(swap_used * 100.0 / swap_total, 1) if swap_total else 0.0,
        }

    def _gpu_metrics(self) -> Dict[str, Any]:
        drm = Path("/sys/class/drm")
        if not drm.is_dir():
            return {"status": "unavailable", "reason": "No DRM device"}
        for card in sorted(drm.glob("card[0-9]")):
            dev = card / "device"
            cur_f = dev / "gt_cur_freq_mhz"
            act_f = dev / "gt_act_freq_mhz"
            max_f = dev / "gt_max_freq_mhz"
            min_f = dev / "gt_min_freq_mhz"
            if cur_f.is_file() or act_f.is_file():
                def read_int(p: Path) -> Optional[int]:
                    try:
                        return int(p.read_text(encoding="utf-8").strip())
                    except (OSError, ValueError):
                        return None

                driver_name = None
                drv_link = dev / "driver"
                if drv_link.is_symlink():
                    driver_name = drv_link.resolve().name
                return {
                    "status": "partial",
                    "card": card.name,
                    "driver": driver_name or "unknown",
                    "cur_freq_mhz": read_int(cur_f),
                    "act_freq_mhz": read_int(act_f),
                    "min_freq_mhz": read_int(min_f),
                    "max_freq_mhz": read_int(max_f),
                    "utilization_percent": None,
                    "utilization_note": "Unavailable without privileged i915 PMU / intel_gpu_top",
                }
        return {"status": "unavailable", "reason": "GPU telemetry sysfs not exposed"}

    def _disk_metrics(self) -> Dict[str, Any]:
        mounts: List[Dict[str, Any]] = []
        targets = [("/", "Root")]
        home = str(Path.home())
        try:
            st_root = os.stat("/")
            st_home = os.stat(home)
            if st_home.st_dev != st_root.st_dev:
                targets.append((home, "Home"))
        except OSError:
            pass
        for path, label in targets:
            try:
                v = os.statvfs(path)
                total = v.f_blocks * v.f_frsize
                avail = v.f_bavail * v.f_frsize
                used = total - (v.f_bfree * v.f_frsize)
                mounts.append({
                    "path": path,
                    "label": label,
                    "total_bytes": total,
                    "used_bytes": used,
                    "avail_bytes": avail,
                    "used_percent": round(used * 100.0 / total, 1) if total else 0.0,
                })
            except OSError:
                continue
        return {"status": "ok" if mounts else "unavailable", "mounts": mounts}

    def _battery_metrics(self) -> Dict[str, Any]:
        ps = Path("/sys/class/power_supply")
        if not ps.is_dir():
            return {"status": "unavailable"}
        batteries: List[Dict[str, Any]] = []
        ac_online: Optional[bool] = None
        for item in sorted(ps.iterdir()):
            try:
                ptype = (item / "type").read_text(encoding="utf-8").strip()
            except OSError:
                continue
            if ptype == "Mains":
                try:
                    ac_online = (item / "online").read_text(encoding="utf-8").strip() == "1"
                except OSError:
                    pass
            elif ptype == "Battery" and item.name.startswith("BAT"):
                def rstr(name: str) -> Optional[str]:
                    p = item / name
                    try:
                        return p.read_text(encoding="utf-8").strip() if p.is_file() else None
                    except OSError:
                        return None

                def rint(name: str) -> Optional[int]:
                    s = rstr(name)
                    try:
                        return int(s) if s is not None else None
                    except ValueError:
                        return None

                cap = rint("capacity")
                status = rstr("status")
                power_uw = rint("power_now")
                volt_uv = rint("voltage_now")
                curr_ua = rint("current_now")
                watts = None
                if power_uw is not None:
                    watts = round(power_uw / 1e6, 2)
                elif volt_uv is not None and curr_ua is not None:
                    watts = round((volt_uv / 1e6) * (curr_ua / 1e6), 2)
                batteries.append({
                    "name": item.name,
                    "percent": cap,
                    "state": status or "Unknown",
                    "power_watts": watts,
                    "voltage_v": round(volt_uv / 1e6, 2) if volt_uv is not None else None,
                })
        if not batteries:
            return {"status": "unavailable", "ac_online": ac_online, "batteries": []}
        return {"status": "ok", "ac_online": ac_online, "batteries": batteries}

    def _network_metrics(self) -> Dict[str, Any]:
        now = time.monotonic()
        ifaces: List[Dict[str, Any]] = []
        total_rx_bps = 0.0
        total_tx_bps = 0.0
        try:
            with open("/proc/net/dev", "r", encoding="utf-8") as f:
                lines = f.readlines()[2:]
            for line in lines:
                if ":" not in line:
                    continue
                iface, rest = line.split(":", 1)
                iface = iface.strip()
                cols = rest.split()
                rx_bytes = int(cols[0])
                tx_bytes = int(cols[8])
                prev = self._prev_net.get(iface)
                self._prev_net[iface] = (rx_bytes, tx_bytes, now)
                rx_bps: Optional[float] = None
                tx_bps: Optional[float] = None
                if prev is not None:
                    dt = now - prev[2]
                    if dt > 0:
                        rx_bps = round(max(0.0, (rx_bytes - prev[0]) / dt), 1)
                        tx_bps = round(max(0.0, (tx_bytes - prev[1]) / dt), 1)
                        if iface != "lo":
                            total_rx_bps += rx_bps
                            total_tx_bps += tx_bps
                ifaces.append({
                    "name": iface,
                    "rx_bytes": rx_bytes,
                    "tx_bytes": tx_bytes,
                    "rx_Bps": rx_bps,
                    "tx_Bps": tx_bps,
                })
        except OSError:
            return {"status": "unavailable", "interfaces": []}
        return {
            "status": "ok",
            "total_rx_Bps": round(total_rx_bps, 1),
            "total_tx_Bps": round(total_tx_bps, 1),
            "interfaces": ifaces,
        }

    def _uptime_metrics(self) -> Dict[str, Any]:
        try:
            up_str = Path("/proc/uptime").read_text(encoding="utf-8").split()[0]
            uptime_sec = float(up_str)
            load1, load5, load15 = os.getloadavg()
            return {
                "status": "ok",
                "uptime_seconds": int(uptime_sec),
                "load_1m": round(load1, 2),
                "load_5m": round(load5, 2),
                "load_15m": round(load15, 2),
            }
        except OSError:
            return {"status": "unavailable"}

    def _top_processes(self, limit: int = 15) -> Dict[str, Any]:
        now = time.monotonic()
        clk_tck = os.sysconf(os.sysconf_names["SC_CLK_TCK"])
        page_kb = os.sysconf("SC_PAGE_SIZE") // 1024
        procs: List[Dict[str, Any]] = []
        seen_pids = set()

        for entry in os.scandir("/proc"):
            if not entry.name.isdigit():
                continue
            pid = int(entry.name)
            seen_pids.add(pid)
            try:
                stat_text = (Path(entry.path) / "stat").read_text(encoding="utf-8")
                rparen = stat_text.rfind(")")
                if rparen == -1:
                    continue
                lparen = stat_text.find("(")
                comm = stat_text[lparen + 1:rparen]
                fields = stat_text[rparen + 2:].split()
                state = fields[0]
                utime = int(fields[11])
                stime = int(fields[12])
                rss_pages = int(fields[21])
                cpu_ticks = utime + stime
                prev = self._prev_proc.get(pid)
                self._prev_proc[pid] = (cpu_ticks, now)
                cpu_pct = 0.0
                if prev is not None:
                    dt = now - prev[1]
                    if dt > 0:
                        cpu_pct = round(max(0.0, (cpu_ticks - prev[0]) / clk_tck / dt * 100.0), 1)
                rss_mb = round(rss_pages * page_kb / 1024.0, 1)
                procs.append({
                    "pid": pid,
                    "name": comm,
                    "state": state,
                    "cpu_percent": cpu_pct,
                    "rss_mb": rss_mb,
                })
            except (OSError, ValueError, IndexError):
                continue

        # Prune exited PIDs
        for dead in list(self._prev_proc.keys()):
            if dead not in seen_pids:
                self._prev_proc.pop(dead, None)

        procs.sort(key=lambda p: (p["cpu_percent"], p["rss_mb"]), reverse=True)
        return {"status": "ok", "items": procs[:limit]}

    def _docker_status(self) -> Dict[str, Any]:
        docker_bin = shutil.which("docker")
        if not docker_bin:
            return {
                "status": "unavailable",
                "installed": False,
                "reason": "Docker CLI is not installed on host",
                "containers": [],
            }
        try:
            res = subprocess.run(
                [docker_bin, "ps", "-a", "--format", "{{json .}}"],
                capture_output=True,
                text=True,
                timeout=3,
                check=False,
            )
            if res.returncode != 0:
                return {
                    "status": "unavailable",
                    "installed": True,
                    "reason": res.stderr.strip() or "Docker daemon unreachable",
                    "containers": [],
                }
            containers = []
            for line in res.stdout.splitlines():
                line = line.strip()
                if line:
                    containers.append(json.loads(line))
            return {"status": "ok", "installed": True, "containers": containers}
        except (OSError, subprocess.SubprocessError, ValueError) as e:
            return {"status": "unavailable", "installed": True, "reason": str(e), "containers": []}

    def _display_metrics(self) -> Dict[str, Any]:
        """Collect host virtual display physical/logical resolution, scale, and stream configuration."""
        cfg = load_config()
        disp = cfg.get("display", {})
        stream_w = int(disp.get("width") or 2048)
        stream_h = int(disp.get("height") or 1536)
        cfg_scale = float(disp.get("scale") or 1.25)
        info: Dict[str, Any] = {
            "status": "ok",
            "profile": str(disp.get("profile") or "retina"),
            "mode": str(disp.get("mode") or "extend"),
            "stream_width": stream_w,
            "stream_height": stream_h,
            "configured_scale": cfg_scale,
            "virtual_active": False,
            "virtual_physical_width": stream_w,
            "virtual_physical_height": stream_h,
            "virtual_logical_width": int(round(stream_w / cfg_scale)),
            "virtual_logical_height": int(round(stream_h / cfg_scale)),
            "virtual_scale": cfg_scale,
            "primary_width": None,
            "primary_height": None,
            "primary_scale": None,
        }
        try:
            import dbus  # type: ignore

            bus = dbus.SessionBus()
            dc = dbus.Interface(
                bus.get_object("org.gnome.Mutter.DisplayConfig", "/org/gnome/Mutter/DisplayConfig"),
                "org.gnome.Mutter.DisplayConfig",
            )
            _serial, monitors, logical, props = dc.GetCurrentState()
            physical = {str(m[0][0]): m for m in monitors}
            layout_mode = int(props.get("layout-mode", 1))
            for l in logical:
                spec = l[5][0]
                conn = str(spec[0])
                vendor = str(spec[1])
                cur = next(m for m in physical[conn][1] if m[-1].get("is-current", False))
                pw, ph = int(cur[1]), int(cur[2])
                if int(l[3]) % 2 == 1:
                    pw, ph = ph, pw
                sc = float(l[2]) or 1.0
                lw = int(round(pw / sc)) if layout_mode == 1 else pw
                lh = int(round(ph / sc)) if layout_mode == 1 else ph
                if vendor == "MetaVendor" or conn.startswith("Meta-"):
                    info["virtual_active"] = True
                    info["virtual_physical_width"] = pw
                    info["virtual_physical_height"] = ph
                    info["virtual_logical_width"] = lw
                    info["virtual_logical_height"] = lh
                    info["virtual_scale"] = round(sc, 4)
                    info["supported_scales"] = [round(float(s), 4) for s in (cur[5] if len(cur) > 5 and cur[5] else [1.0])]
                elif bool(l[4]) or info["primary_width"] is None:
                    info["primary_width"] = pw
                    info["primary_height"] = ph
                    info["primary_logical_width"] = lw
                    info["primary_logical_height"] = lh
                    info["primary_scale"] = round(sc, 4)
        except Exception:
            pass
        return info
