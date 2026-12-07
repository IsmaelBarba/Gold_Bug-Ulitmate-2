"""Time machine adapter: plays back recorded snapshots as if they were live.

Recordings come from the time_machine module (data/history/YYYY-MM-DD.jsonl.gz).
`replay_speed` = recorded seconds played per real second.
"""
from __future__ import annotations

import gzip
import json
import time
from pathlib import Path

from ..contract import Account, Snapshot
from .base import Adapter


def load_day(path: Path) -> list[dict]:
    opener = gzip.open if path.suffix == ".gz" else open
    with opener(path, "rt", encoding="utf-8") as fh:
        return [json.loads(line) for line in fh if line.strip()]


class ReplayAdapter(Adapter):
    name = "replay"
    can_trade = False

    def __init__(self, cfg: dict, root: Path):
        hist = Path(root) / "data" / "history"
        day = cfg.get("replay_day") or ""
        files = sorted(hist.glob("*.jsonl*"))
        path = hist / f"{day}.jsonl.gz" if day else (files[-1] if files else None)
        self.records = load_day(path) if path and path.exists() else []
        self.path = path
        self.speed = float(cfg.get("replay_speed", 60))
        self.start = time.time()
        self.index = 0

    def read(self):
        if not self.records:
            return None, None, [f"No recording to replay in data/history (looked for {self.path})."]
        t_first = self.records[0]["t"]
        target = t_first + (time.time() - self.start) * self.speed
        while self.index + 1 < len(self.records) and self.records[self.index + 1]["t"] <= target:
            self.index += 1
        rec = self.records[self.index]
        snap = Snapshot.from_dict(rec["snapshot"]) if rec.get("snapshot") else None
        acct = Account.from_dict(rec["account"]) if rec.get("account") else None
        stamp = time.strftime("%Y-%m-%d %H:%M", time.gmtime(rec["t"]))
        return snap, acct, [f"Replay of {self.path.name}: {stamp} UTC, record {self.index + 1}/{len(self.records)}."]
