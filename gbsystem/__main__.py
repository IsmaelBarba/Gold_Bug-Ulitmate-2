"""python -m gbsystem [--app] [--source demo|mt5_files|replay] [--day YYYY-MM-DD] [--port 8765]

--app opens the dashboard in its own window (Edge or Chrome app mode, no browser
bars). Closing that window stops the engine. Used by the desktop shortcut.
"""
from __future__ import annotations

import argparse
import os
import shutil
import socket
import subprocess
import sys
import threading
import urllib.request
import webbrowser
from pathlib import Path

from .engine import Engine, load_config, run_loop
from .server import serve


def find_app_browser() -> str | None:
    """Edge (always on Windows 10/11) or Chrome, for a chrome-less app window."""
    candidates = []
    for base in (os.environ.get("PROGRAMFILES(X86)"), os.environ.get("PROGRAMFILES"), os.environ.get("LOCALAPPDATA")):
        if base:
            candidates += [Path(base) / "Microsoft" / "Edge" / "Application" / "msedge.exe",
                           Path(base) / "Google" / "Chrome" / "Application" / "chrome.exe"]
    for c in candidates:
        if c.exists():
            return str(c)
    for name in ("msedge", "microsoft-edge", "google-chrome", "chromium", "chromium-browser", "chrome"):
        found = shutil.which(name)
        if found:
            return found
    mac = Path("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
    return str(mac) if mac.exists() else None


def open_window(url: str, root: Path, wait: bool, engine=None) -> None:
    browser = find_app_browser()
    if not browser:
        webbrowser.open(url)
        return
    profile = root / "data" / "app-window"
    profile.mkdir(parents=True, exist_ok=True)
    proc = subprocess.Popen([browser, f"--app={url}", "--window-size=1600,1000", f"--user-data-dir={profile}",
                             "--no-first-run", "--no-default-browser-check"])
    if wait:
        proc.wait()
        # Some browsers hand the window to another process and return at once:
        # then keep serving while the page still polls (it asks every 2 s).
        import time
        opened = time.time()
        while engine is not None and time.time() - max(getattr(engine, "last_seen", 0), opened) < 15:
            time.sleep(2)


def already_running(host: str, port: int) -> bool:
    try:
        with socket.create_connection((host, port), timeout=0.5):
            pass
        with urllib.request.urlopen(f"http://{host}:{port}/api/state", timeout=2) as r:
            return r.status == 200
    except OSError:
        return False


def main(argv=None):
    root = Path(__file__).resolve().parent.parent
    ap = argparse.ArgumentParser(prog="gbsystem", description="GoldBug Ultimate 2 trading system dashboard")
    ap.add_argument("--app", action="store_true", help="open in its own window; closing it stops the engine")
    ap.add_argument("--source", choices=["mt5_files", "demo", "replay"])
    ap.add_argument("--day", help="replay: recorded day YYYY-MM-DD")
    ap.add_argument("--speed", type=float, help="replay: recorded seconds per real second")
    ap.add_argument("--port", type=int)
    ap.add_argument("--no-browser", action="store_true")
    args = ap.parse_args(argv)
    cfg = load_config(root)
    src = cfg.setdefault("source", {})
    if args.source:
        src["adapter"] = args.source
    if args.day:
        src["replay_day"] = args.day
    if args.speed:
        src["replay_speed"] = args.speed
    srv = cfg.setdefault("server", {})
    if args.port:
        srv["port"] = args.port
    host, port = srv.get("host", "127.0.0.1"), int(srv.get("port", 8765))
    url = f"http://{host}:{port}/"

    if already_running(host, port):  # second click on the icon: just show the window
        if not args.no_browser:
            open_window(url, root, wait=False) if args.app else webbrowser.open(url)
        return

    engine = Engine(root, cfg)
    engine.cycle()
    stop = threading.Event()
    threading.Thread(target=run_loop, args=(engine, stop), daemon=True).start()
    httpd = serve(engine, host, port)
    if sys.stdout:
        print(f"GoldBug dashboard ({engine.adapter.name}) on {url}  -  Ctrl+C to stop")

    if args.app:
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        try:
            open_window(url, root, wait=True, engine=engine)  # returns when the window is closed
        finally:
            stop.set()
            httpd.shutdown()
            httpd.server_close()
        return

    if not args.no_browser:
        threading.Timer(1.0, lambda: webbrowser.open(url)).start()
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        stop.set()
        httpd.server_close()


if __name__ == "__main__":
    main()
