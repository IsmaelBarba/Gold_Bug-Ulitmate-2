"""python -m gbsystem [--source demo|mt5_files|replay] [--day YYYY-MM-DD] [--port 8765]"""
from __future__ import annotations

import argparse
import threading
import webbrowser
from pathlib import Path

from .engine import Engine, load_config, run_loop
from .server import serve


def main(argv=None):
    root = Path(__file__).resolve().parent.parent
    ap = argparse.ArgumentParser(prog="gbsystem", description="GoldBug Ultimate 2 trading system dashboard")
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
    engine = Engine(root, cfg)
    engine.cycle()
    stop = threading.Event()
    threading.Thread(target=run_loop, args=(engine, stop), daemon=True).start()
    host, port = srv.get("host", "127.0.0.1"), int(srv.get("port", 8765))
    httpd = serve(engine, host, port)
    url = f"http://{host}:{port}/"
    print(f"GoldBug dashboard ({engine.adapter.name}) on {url}  -  Ctrl+C to stop")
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
