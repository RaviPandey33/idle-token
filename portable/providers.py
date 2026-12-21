import ctypes
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time

HOME = Path.home() / ".idle-token"
CACHE = HOME / "claude-limits.json"
PROVIDERS = ("Codex", "Claude")
FLAGS = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def write_json(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(
        "w", encoding="utf8", dir=path.parent, delete=False
    ) as stream:
        json.dump(data, stream, ensure_ascii=False)
    os.replace(stream.name, path)


def idle_seconds():
    if sys.platform == "win32":
        from ctypes import wintypes

        class Input(ctypes.Structure):
            _fields_ = [("size", wintypes.UINT), ("tick", wintypes.DWORD)]

        info = Input()
        info.size = ctypes.sizeof(info)
        if not ctypes.windll.user32.GetLastInputInfo(ctypes.byref(info)):
            return 0
        return ((ctypes.windll.kernel32.GetTickCount() - info.tick) & 0xFFFFFFFF) / 1000
    if sys.platform == "darwin":
        cg = ctypes.CDLL(
            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
        )
        seconds = cg.CGEventSourceSecondsSinceLastEventType
        seconds.restype = ctypes.c_double
        return min(seconds(0, i) for i in (1, 3, 5, 6, 10, 12, 22))
    return 0


def environment():
    allowed = "HOME USER LOGNAME PATH TMPDIR TEMP TMP SYSTEMROOT WINDIR LOCALAPPDATA APPDATA USERPROFILE HOMEDRIVE HOMEPATH LANG COMSPEC PATHEXT"
    return {k: v for k, v in os.environ.items() if k.upper() in allowed.split()}


def executable(name):
    binary = name.lower() + (".exe" if os.name == "nt" else "")
    paths = [
        Path.home() / ".local/bin" / binary,
        Path("/opt/homebrew/bin") / binary,
        Path("/usr/local/bin") / binary,
    ]
    if name == "Codex":
        paths.extend(
            [
                Path(
                    "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
                ),
                Path("/Applications/Codex.app/Contents/Resources/codex"),
            ]
        )
    found = shutil.which(binary)
    if found:
        paths.append(Path(found))
    for p in paths:
        if p.is_absolute() and p.is_file() and os.access(p, os.X_OK):
            return str(p)
    raise ValueError(f"Install {binary} on PATH")


def window(duration, percent, reset, now):
    if (
        duration not in (300, 10080)
        or type(percent) not in (float, int)
        or not 0 <= percent <= 100
    ):
        raise ValueError("Unknown allowance")
    if type(reset) not in (float, int) or not 0 < reset - now <= duration * 60 + 60:
        raise ValueError("Waiting for fresh reset")
    return (duration, 100 - math.ceil(percent), reset)


def parse_codex(snapshot, plan, now):
    c = snapshot.get("credits") or {}
    if (
        snapshot.get("limitId") != "codex"
        or c.get("hasCredits") is not False
        or c.get("unlimited") is not False
        or float(c.get("balance", "nan")) != 0
        or snapshot.get("rateLimitReachedType")
        or snapshot.get("spendControlReached")
    ):
        raise ValueError("Check Codex usage or paid credits")
    rows = [snapshot.get(k) for k in ("primary", "secondary")]
    limits = [
        window(w["windowDurationMins"], w["usedPercent"], w["resetsAt"], now)
        for w in rows
        if w is not None
    ]
    kinds = sorted(w[0] for w in limits)
    plus = "plus" in (plan, snapshot.get("planType"))
    if kinds != [300, 10080] and (plus or kinds != [10080]):
        raise ValueError("Incomplete Codex limits")
    return limits


def codex_limits(folder):
    with subprocess.Popen(
        [executable("Codex"), "app-server"],
        cwd=folder,
        env=environment(),
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        creationflags=FLAGS,
        text=True,
        encoding="utf8",
    ) as p:
        timer = threading.Timer(25, p.kill)
        timer.start()

        def send(message):
            p.stdin.write(json.dumps(message) + "\n")
            p.stdin.flush()

        def rpc(n, name, params):
            send(dict(id=n, method=name, params=params))
            for line in p.stdout:
                reply = json.loads(line)
                if reply.get("id") == n:
                    return reply["result"]
            raise ValueError("Codex unavailable")

        try:
            rpc(
                1,
                "initialize",
                {"clientInfo": {"name": "idle_token", "version": "0.5.0"}},
            )
            send({"method": "initialized"})
            account = rpc(2, "account/read", {"refreshToken": False})["account"]
            if not account or account["type"] != "chatgpt":
                raise ValueError("Sign in with ChatGPT")
            snapshot = rpc(3, "account/rateLimits/read", {})["rateLimits"]
            return parse_codex(snapshot, account.get("planType"), time.time())
        finally:
            timer.cancel()
            p.kill()


def collect(payload, now):
    source = payload.get("rate_limits") or {}
    if source.get("spend_limit"):
        raise ValueError("Gateway limits unsupported")
    rows = []
    for key, duration in (("five_hour", 300), ("seven_day", 10080)):
        w = source.get(key) or {}
        rows.append(window(duration, w.get("used_percentage"), w.get("resets_at"), now))
    return {"at": now, "windows": rows}


def read_cache(data, now):
    if not 0 <= now - data["at"] < 300:
        raise ValueError("Refresh Claude status line")
    rows = [window(d, 100 - left, reset, now) for d, left, reset in data["windows"]]
    if sorted(w[0] for w in rows) != [300, 10080]:
        raise ValueError("Both Claude limits required")
    return rows


def limits(name):
    with tempfile.TemporaryDirectory() as folder:
        if name == "Codex":
            return codex_limits(folder)
        if not CACHE.is_file():
            raise ValueError("Set up Claude status line")
        auth = subprocess.run(
            [executable("Claude"), "auth", "status"],
            cwd=folder,
            env=environment(),
            capture_output=True,
            timeout=12,
            creationflags=FLAGS,
        )
        if auth.returncode or json.loads(auth.stdout).get("authMethod") != "claude.ai":
            raise ValueError("Sign in with a Claude plan")
        return read_cache(json.loads(CACHE.read_text(encoding="utf8")), time.time())


def draft(name, prompt, cancel):
    with tempfile.TemporaryDirectory() as folder:
        if name == "Codex":
            args = [
                "exec",
                "--disable",
                "apps",
                "--disable",
                "hooks",
                "--disable",
                "computer_use",
                "--ignore-user-config",
                "--ignore-rules",
                "--no-subagents",
                "--ephemeral",
                "--skip-git-repo-check",
                "--sandbox",
                "read-only",
                "-c",
                'forced_login_method="chatgpt"',
                "-c",
                'web_search="disabled"',
                "-c",
                "features.shell_tool=false",
                "-o",
                "draft.md",
                "-",
            ]
        else:
            args = [
                "-p",
                "--restricted",
                "--tools",
                "",
                "--strict-mcp-config",
                "--disable-slash-commands",
                "--no-session-persistence",
                "--output-format",
                "text",
            ]
        text = (
            "Write only a self-contained draft. No tools or external actions. State missing facts.\n\n"
            + prompt
        )
        if cancel.is_set():
            raise InterruptedError
        with subprocess.Popen(
            [executable(name), *args],
            cwd=folder,
            env=environment(),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            creationflags=FLAGS,
        ) as p:
            data = text.encode()
            deadline = time.monotonic() + 300
            while True:
                if cancel.is_set() or time.monotonic() >= deadline:
                    p.kill()
                    raise InterruptedError
                try:
                    out, _ = p.communicate(data, timeout=1)
                    break
                except subprocess.TimeoutExpired:
                    data = None
            if p.returncode:
                raise ValueError("Draft failed")
            if name == "Codex":
                return (Path(folder) / "draft.md").read_text(encoding="utf8").strip()
            return out.decode("utf8").strip()
