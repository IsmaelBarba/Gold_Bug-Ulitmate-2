#!/usr/bin/env python3
"""Launcher shared by the gb-* skills: finds the GoldBug system folder and runs its CLI.

Folder lookup: $GB_SYSTEM_DIR, else gb_home.txt next to this file (written by
scripts/install_trading_skills), else the repository this file sits in.
"""
import os
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
home = os.environ.get("GB_SYSTEM_DIR")
if not home and (here / "gb_home.txt").exists():
    home = (here / "gb_home.txt").read_text(encoding="utf-8").strip()
if not home:
    home = str(here.parent.parent)
if not (Path(home) / "gbsystem").is_dir():
    sys.exit(f"GoldBug system not found at {home}. Set GB_SYSTEM_DIR or re-run scripts/install_trading_skills.")
sys.path.insert(0, home)
from gbsystem.cli import main  # noqa: E402

sys.exit(main())
