"""Developer Hub & Authenticated Terminal Service (Module 6)."""

import os
import shlex
import shutil
import signal
import subprocess
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Dict, List, Optional

from .config import CONFIG_DIR, STATE_DIR, load_config, load_json, save_json

SERVERS_FILE = CONFIG_DIR / "dev_servers.json"


class DevHub:
    """Provides project browsing, Git workflows, build/run, API tester, logs, and scoped shell."""

    def __init__(self, logger: Any) -> None:
        self._logger = logger
        self._lock = threading.Lock()
        self._running_servers: Dict[str, Dict[str, Any]] = {}
        self._shell_cwd: str = str(Path.home() / "Projects")
        if not Path(self._shell_cwd).is_dir():
            self._shell_cwd = str(Path.home())

    def _allowed_roots(self) -> List[Path]:
        cfg = load_config()
        roots = []
        for r in cfg.get("project_roots", []):
            p = Path(r).expanduser().resolve()
            if p.is_dir():
                roots.append(p)
        if not roots:
            roots.append(Path.home().resolve())
        return roots

    def _resolve_project(self, raw_path: str) -> Path:
        p = Path(raw_path).expanduser().resolve()
        home = Path.home().resolve()
        if p != home and home not in p.parents:
            raise PermissionError("Project path must reside inside user home directory")
        if not p.exists():
            raise FileNotFoundError(f"Path not found: {p}")
        return p

    def list_projects(self) -> Dict[str, Any]:
        projects: List[Dict[str, Any]] = []
        seen = set()
        for root in self._allowed_roots():
            try:
                for entry in sorted(root.iterdir(), key=lambda x: x.name.lower()):
                    if not entry.is_dir() or entry.name.startswith("."):
                        continue
                    rp = str(entry.resolve())
                    if rp in seen:
                        continue
                    seen.add(rp)
                    is_git = (entry / ".git").exists()
                    kind = self._detect_project_kind(entry)
                    branch = None
                    dirty = None
                    if is_git:
                        branch = self._git_out(entry, ["rev-parse", "--abbrev-ref", "HEAD"])
                        st = self._git_out(entry, ["status", "--porcelain"])
                        dirty = bool(st)
                    projects.append({
                        "name": entry.name,
                        "path": rp,
                        "kind": kind,
                        "is_git": is_git,
                        "branch": branch,
                        "dirty": dirty,
                    })
            except OSError:
                continue
        return {"ok": True, "projects": projects[:80]}

    @staticmethod
    def _detect_project_kind(path: Path) -> str:
        if (path / "ios" / "Makefile").is_file() or (path / "Makefile").is_file():
            return "C/ObjC/Make"
        if (path / "pyproject.toml").is_file() or (path / "requirements.txt").is_file() or list(path.glob("*.py")):
            return "Python"
        if (path / "package.json").is_file():
            return "Node.js"
        if list(path.glob("*.c")) or list(path.glob("*.cpp")):
            return "C/C++"
        return "Directory"

    @staticmethod
    def _git_out(repo: Path, args: List[str]) -> Optional[str]:
        try:
            res = subprocess.run(["git", "-C", str(repo)] + args, capture_output=True, text=True, timeout=4, check=False)
            if res.returncode == 0:
                return res.stdout.strip()
        except (OSError, subprocess.SubprocessError):
            pass
        return None

    def git_info(self, repo_path: str) -> Dict[str, Any]:
        repo = self._resolve_project(repo_path)
        if not (repo / ".git").exists():
            return {"ok": False, "error": "Not a git repository"}
        status = self._git_out(repo, ["status", "-sb"]) or ""
        log = self._git_out(repo, ["log", "-n", "8", "--oneline"]) or ""
        remotes = self._git_out(repo, ["remote", "-v"]) or ""
        diff_stat = self._git_out(repo, ["diff", "--stat"]) or ""
        return {
            "ok": True,
            "path": str(repo),
            "status": status,
            "log": log,
            "remotes": remotes,
            "diff_stat": diff_stat,
        }

    def git_action(self, repo_path: str, action: str, confirmed: bool = False) -> Dict[str, Any]:
        repo = self._resolve_project(repo_path)
        if not (repo / ".git").exists():
            return {"ok": False, "error": "Not a git repository"}
        if action in ("pull", "push") and not confirmed:
            return {"ok": False, "needs_confirmation": True, "message": f"Confirm git {action} on {repo.name}?"}
        cmd_map = {
            "status": ["status", "-sb"],
            "pull": ["pull"],
            "push": ["push"],
            "fetch": ["fetch", "--all", "--prune"],
        }
        if action not in cmd_map:
            return {"ok": False, "error": f"Unsupported git action: {action}"}
        res = subprocess.run(["git", "-C", str(repo)] + cmd_map[action], capture_output=True, text=True, timeout=30, check=False)
        return {"ok": res.returncode == 0, "returncode": res.returncode, "output": (res.stdout + res.stderr).strip()}

    def github_repos(self) -> Dict[str, Any]:
        gh = shutil.which("gh")
        if not gh:
            return {"ok": False, "available": False, "error": "GitHub CLI (gh) not installed"}
        res = subprocess.run([gh, "repo", "list", "--limit", "15", "--json", "nameWithOwner,url,updatedAt,isPrivate"], capture_output=True, text=True, timeout=8, check=False)
        if res.returncode != 0:
            return {"ok": False, "available": True, "error": res.stderr.strip() or "gh auth required"}
        import json
        return {"ok": True, "available": True, "repos": json.loads(res.stdout)}

    def run_workflow(self, project_path: str, workflow: str, entry_file: str = "") -> Dict[str, Any]:
        """Run safe Python/C/C++/Make/Test workflow inside a project directory."""
        proj = self._resolve_project(project_path)
        if workflow == "python_run":
            target = (proj / entry_file).resolve() if entry_file else None
            if target is None or not target.is_file() or proj not in target.parents:
                py_files = sorted(proj.glob("*.py"))
                if not py_files:
                    return {"ok": False, "error": "No Python file specified or found"}
                target = py_files[0]
            cmd = ["python3", str(target)]
        elif workflow == "python_test":
            if (proj / "tests" / "check.sh").is_file():
                cmd = ["bash", str(proj / "tests" / "check.sh")]
            elif shutil.which("pytest"):
                cmd = ["pytest", "-q"]
            else:
                cmd = ["python3", "-m", "unittest", "discover"]
        elif workflow == "c_compile":
            src = (proj / entry_file).resolve() if entry_file else None
            if src is None or not src.is_file() or proj not in src.parents:
                c_files = sorted(list(proj.glob("*.c")) + list(proj.glob("*.cpp")))
                if not c_files:
                    return {"ok": False, "error": "No C/C++ source file found"}
                src = c_files[0]
            compiler = "g++" if src.suffix in (".cpp", ".cc", ".cxx") else "gcc"
            out_bin = Path(STATE_DIR) / "build" / src.stem
            out_bin.parent.mkdir(parents=True, exist_ok=True)
            res = subprocess.run([compiler, "-Wall", "-Wextra", "-O2", str(src), "-o", str(out_bin)], cwd=str(proj), capture_output=True, text=True, timeout=20, check=False)
            if res.returncode != 0:
                return {"ok": False, "stage": "compile", "returncode": res.returncode, "output": (res.stdout + res.stderr).strip()}
            run_res = subprocess.run([str(out_bin)], cwd=str(proj), capture_output=True, text=True, timeout=10, check=False)
            return {
                "ok": run_res.returncode == 0,
                "stage": "compile+run",
                "returncode": run_res.returncode,
                "output": f"Compiled {src.name} -> {out_bin.name}\n--- Output ---\n{run_res.stdout}{run_res.stderr}".strip(),
            }
        elif workflow == "make":
            if not (proj / "Makefile").is_file():
                return {"ok": False, "error": "No Makefile in project"}
            cmd = ["make"]
        else:
            return {"ok": False, "error": f"Unknown workflow: {workflow}"}

        res = subprocess.run(cmd, cwd=str(proj), capture_output=True, text=True, timeout=25, check=False)
        return {
            "ok": res.returncode == 0,
            "returncode": res.returncode,
            "output": (res.stdout + res.stderr).strip()[:16000],
        }

    def list_servers(self) -> Dict[str, Any]:
        defs = load_json(SERVERS_FILE, [
            {"id": "link_demo_http", "name": "Python Static Server (8090)", "cwd": str(Path.home() / "ShuraimsLinkShared"), "cmd": "python3 -m http.server 8090 --bind 127.0.0.1"},
        ])
        with self._lock:
            out = []
            for d in defs:
                sid = d["id"]
                proc_info = self._running_servers.get(sid)
                running = proc_info is not None and proc_info["proc"].poll() is None
                out.append({
                    "id": sid,
                    "name": d["name"],
                    "cwd": d["cwd"],
                    "cmd": d["cmd"],
                    "running": running,
                    "pid": proc_info["proc"].pid if running else None,
                })
        return {"ok": True, "servers": out}

    def control_server(self, server_id: str, action: str) -> Dict[str, Any]:
        defs = load_json(SERVERS_FILE, [
            {"id": "link_demo_http", "name": "Python Static Server (8090)", "cwd": str(Path.home() / "ShuraimsLinkShared"), "cmd": "python3 -m http.server 8090 --bind 127.0.0.1"},
        ])
        srv = next((s for s in defs if s["id"] == server_id), None)
        if not srv:
            return {"ok": False, "error": "Unknown server id"}

        with self._lock:
            existing = self._running_servers.get(server_id)
            if action == "stop":
                if existing and existing["proc"].poll() is None:
                    os.killpg(os.getpgid(existing["proc"].pid), signal.SIGTERM)
                    existing["proc"].wait(timeout=3)
                return {"ok": True, "status": "stopped"}

            if action == "start":
                if existing and existing["proc"].poll() is None:
                    return {"ok": True, "status": "already_running", "pid": existing["proc"].pid}
                cwd = Path(srv["cwd"]).expanduser().resolve()
                cwd.mkdir(parents=True, exist_ok=True)
                log_path = STATE_DIR / f"srv_{server_id}.log"
                log_f = open(log_path, "w", encoding="utf-8")
                argv = shlex.split(srv["cmd"])
                proc = subprocess.Popen(argv, cwd=str(cwd), stdout=log_f, stderr=subprocess.STDOUT, start_new_session=True)
                self._running_servers[server_id] = {"proc": proc, "log": log_path}
                return {"ok": True, "status": "started", "pid": proc.pid}

            if action == "logs":
                log_path = STATE_DIR / f"srv_{server_id}.log"
                if not log_path.is_file():
                    return {"ok": True, "logs": "(no logs yet)"}
                return {"ok": True, "logs": log_path.read_text(encoding="utf-8", errors="replace")[-8000:]}
        return {"ok": False, "error": "Invalid action"}

    def read_logs(self, source: str = "hub") -> Dict[str, Any]:
        if source == "hub":
            p = STATE_DIR / "link.log"
            if p.is_file():
                lines = p.read_text(encoding="utf-8", errors="replace").splitlines()[-120:]
                return {"ok": True, "source": "link.log", "content": "\n".join(lines)}
            return {"ok": True, "source": "link.log", "content": "(log empty)"}
        if source in ("display", "layout"):
            unit = f"shuraims-link-{source}.service"
            res = subprocess.run(["journalctl", "--user", "-u", unit, "-n", "80", "--no-pager"], capture_output=True, text=True, timeout=5, check=False)
            return {"ok": True, "source": unit, "content": (res.stdout or res.stderr).strip()}
        return {"ok": False, "error": "Unknown log source"}

    def api_test(self, url: str, method: str = "GET", headers: Optional[Dict[str, str]] = None, body: str = "") -> Dict[str, Any]:
        """Run a controlled HTTP API request (local/LAN/HTTPS) and return timing + response."""
        from urllib.parse import urlparse
        parsed = urlparse(url.strip())
        if parsed.scheme not in ("http", "https") or not parsed.netloc:
            return {"ok": False, "error": "URL must be valid http:// or https://"}
        method = method.upper()
        if method not in ("GET", "POST", "PUT", "PATCH", "DELETE", "HEAD"):
            return {"ok": False, "error": "Unsupported HTTP method"}
        data = body.encode("utf-8") if body and method in ("POST", "PUT", "PATCH") else None
        req = urllib.request.Request(url.strip(), data=data, method=method)
        if headers:
            for k, v in headers.items():
                req.add_header(str(k), str(v))
        t0 = time.monotonic()
        try:
            with urllib.request.urlopen(req, timeout=8) as resp:
                raw = resp.read(65536)
                elapsed_ms = round((time.monotonic() - t0) * 1000.0, 1)
                return {
                    "ok": True,
                    "status": resp.status,
                    "elapsed_ms": elapsed_ms,
                    "headers": dict(resp.headers),
                    "body": raw.decode("utf-8", errors="replace"),
                }
        except urllib.error.HTTPError as e:
            elapsed_ms = round((time.monotonic() - t0) * 1000.0, 1)
            raw = e.read(65536)
            return {
                "ok": True,
                "status": e.code,
                "elapsed_ms": elapsed_ms,
                "headers": dict(e.headers) if e.headers else {},
                "body": raw.decode("utf-8", errors="replace"),
            }
        except Exception as e:
            return {"ok": False, "error": str(e)}

    def exec_terminal(self, command: str) -> Dict[str, Any]:
        """Execute an authenticated non-root shell command in persistent session CWD."""
        cmd = command.strip()
        if not cmd:
            return {"ok": True, "cwd": self._shell_cwd, "output": "", "returncode": 0}
        if cmd == "cd" or cmd.startswith("cd "):
            target = cmd[2:].strip() or str(Path.home())
            new_dir = Path(self._shell_cwd, os.path.expanduser(target)).resolve()
            if not new_dir.is_dir():
                return {"ok": False, "cwd": self._shell_cwd, "output": f"cd: no such directory: {target}", "returncode": 1}
            self._shell_cwd = str(new_dir)
            return {"ok": True, "cwd": self._shell_cwd, "output": "", "returncode": 0}

        # Block privilege escalation attempts explicitly
        first_tok = shlex.split(cmd)[0] if cmd else ""
        if first_tok in ("sudo", "su", "pkexec", "doas"):
            return {"ok": False, "cwd": self._shell_cwd, "output": "Privilege escalation (sudo/su) is disabled in LINK Terminal.", "returncode": 126}

        self._logger.info("Terminal exec cwd=%s cmd=%s", self._shell_cwd, cmd)
        try:
            res = subprocess.run(
                ["bash", "-lc", cmd],
                cwd=self._shell_cwd,
                capture_output=True,
                text=True,
                timeout=15,
                check=False,
            )
            out = (res.stdout + res.stderr)
            if len(out) > 24000:
                out = out[:24000] + "\n... [truncated]"
            return {
                "ok": res.returncode == 0,
                "cwd": self._shell_cwd,
                "returncode": res.returncode,
                "output": out,
            }
        except subprocess.TimeoutExpired:
            return {"ok": False, "cwd": self._shell_cwd, "returncode": 124, "output": "Command timed out after 15s"}
