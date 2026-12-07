"""Live adapter: reads files written in MT5's Common Files folder.

  gbsys/snapshot.json  <- patched GoldBug indicator (GBExport.mqh)
  gbsys/account.json   <- GB_Bridge EA
  gbsys/cmd/*.cmd      -> GB_Bridge EA executes, answers in gbsys/results/*.res
"""
from __future__ import annotations

import json
import os
import time
import uuid
from pathlib import Path
from typing import Optional

from ..contract import Account, Snapshot
from .base import Adapter


def default_common_dir() -> Path:
    appdata = os.environ.get("APPDATA")
    if appdata:
        return Path(appdata) / "MetaQuotes" / "Terminal" / "Common" / "Files"
    # Wine / macOS MT5 builds
    return Path.home() / ".wine" / "drive_c" / "users" / os.environ.get("USER", "user") / "AppData" / "Roaming" / "MetaQuotes" / "Terminal" / "Common" / "Files"


def _read_json(path: Path) -> Optional[dict]:
    # MT5 writes ANSI; tolerate stray bytes rather than crash the dashboard.
    for _ in range(3):
        try:
            return json.loads(path.read_text(encoding="utf-8", errors="replace"))
        except FileNotFoundError:
            return None
        except (json.JSONDecodeError, PermissionError):
            time.sleep(0.05)
    return None


class MT5FilesAdapter(Adapter):
    name = "mt5_files"
    can_trade = True

    def __init__(self, cfg: dict, root: Path):
        base = cfg.get("common_files_dir") or ""
        self.dir = (Path(base) if base else default_common_dir()) / "gbsys"
        self.stale_after = int(cfg.get("stale_after_sec", 30))

    def read(self):
        problems: list[str] = []
        snap = acct = None
        snap_path, acct_path = self.dir / "snapshot.json", self.dir / "account.json"
        raw = _read_json(snap_path)
        if raw is None:
            problems.append(f"No indicator export at {snap_path}. Attach GoldBug_Ultimate_2_v240_gbsys to a chart.")
        else:
            try:
                snap = Snapshot.from_dict(raw)
            except (ValueError, KeyError, TypeError) as exc:
                problems.append(f"Indicator export unreadable: {exc}")
            age = time.time() - snap_path.stat().st_mtime if snap_path.exists() else 0
            if age > self.stale_after:
                problems.append(f"Indicator export is {int(age)} s old. Is MT5 running?")
        raw = _read_json(acct_path)
        if raw is None:
            problems.append(f"No account file at {acct_path}. Attach the GB_Bridge EA to any chart.")
        else:
            try:
                acct = Account.from_dict(raw)
            except (ValueError, KeyError, TypeError) as exc:
                problems.append(f"Account file unreadable: {exc}")
        return snap, acct, problems

    def send_command(self, command: dict) -> str:
        cmd_dir = self.dir / "cmd"
        cmd_dir.mkdir(parents=True, exist_ok=True)
        cid = command.get("id") or uuid.uuid4().hex[:12]
        body = dict(command, id=cid, created_gmt=int(time.time()))
        text = "".join(f"{k}={v}\n" for k, v in body.items() if v is not None)
        tmp = cmd_dir / f"{cid}.tmp"
        tmp.write_text(text, encoding="ascii", errors="replace")
        tmp.replace(cmd_dir / f"{cid}.cmd")
        return cid

    def bars(self, symbols):
        """Ask GB_Bridge for bars (gbsys/bars_request.txt) and read what it wrote (gbsys/bars/<SYM>.csv)."""
        req = self.dir / "bars_request.txt"
        wanted = ",".join(sorted(set(symbols)))
        try:
            if not req.exists() or req.read_text(errors="replace").strip() != wanted:
                self.dir.mkdir(parents=True, exist_ok=True)
                req.write_text(wanted, encoding="ascii", errors="replace")
        except OSError:
            pass
        out = {}
        for sym in symbols:
            f = self.dir / "bars" / f"{sym}.csv"
            try:
                rows = [line.split(",") for line in f.read_text(errors="replace").splitlines() if line.strip()]
                out[sym] = [[int(r[0])] + [float(x) for x in r[1:5]] for r in rows if len(r) >= 5]
            except (OSError, ValueError):
                continue
        return out

    def poll_results(self) -> list[dict]:
        out = []
        res_dir = self.dir / "results"
        if not res_dir.exists():
            return out
        for f in sorted(res_dir.glob("*.res")):
            try:
                pairs = dict(line.split("=", 1) for line in f.read_text(errors="replace").splitlines() if "=" in line)
                pairs["ok"] = pairs.get("ok") == "1"
                out.append(pairs)
                f.unlink()
            except OSError:
                continue
        return out
