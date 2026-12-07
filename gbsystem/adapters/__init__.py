"""Adapters turn a data source into contract objects (Snapshot, Account).

Add a new file here to support another source (a different indicator build,
a REST feed, the MetaTrader5 Python package...). Modules never change.
"""
from __future__ import annotations

from .base import Adapter


def make_adapter(cfg: dict, root) -> Adapter:
    kind = cfg.get("adapter", "mt5_files")
    if kind == "mt5_files":
        from .mt5_files import MT5FilesAdapter
        return MT5FilesAdapter(cfg, root)
    if kind == "demo":
        from .demo import DemoAdapter
        return DemoAdapter(cfg, root)
    if kind == "replay":
        from .replay import ReplayAdapter
        return ReplayAdapter(cfg, root)
    raise ValueError(f"unknown adapter {kind!r}")
