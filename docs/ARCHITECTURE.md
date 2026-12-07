# Architecture

## Data flow, once per cycle (default 2 s)

1. The **adapter** reads its source and returns `(Snapshot, Account, problems)`.
2. The **modules** run in `REGISTRY` order. Each one returns a panel and may
   publish data in `ctx.outputs` for the modules after it:
   - `scanner.ready` → risk, traders
   - `news.blocked` → risk
   - `entry_timer.window_open` → risk
   - `budget.new_risk_allowed` and `risk_left` → risk
   - `analyst.initial_stops` → exit_planner
   - `risk.tickets` and `exit_planner.modifies` → execution
3. Alerts raised with `ctx.notify(text, level, source, key)` are de-duplicated
   by key, saved in history, and optionally posted to a webhook.
4. The dashboard polls `/api/state` and draws the panels. Buttons and forms
   post to `/api/action`, which calls `module.handle()`.

## Panel format

```json
{"key": "risk", "title": "Risk manager", "status": "ok|warn|alert|idle", "summary": "...",
 "blocks": [
   {"kind": "kv", "items": [["Label", "Value", "tone"]]},
   {"kind": "table", "columns": [...], "rows": [{"cells": [...], "tone": "buy", "actions": [...]}]},
   {"kind": "list", "items": [{"text": "...", "tone": "warn", "time": 0}]},
   {"kind": "countdown", "target": 0, "label": "..."},
   {"kind": "form", "action": "add", "fields": [...], "submit": "Add"}]}
```

## Adding a module

1. Create `gbsystem/modules/my_module.py` with a `Module` subclass: set `key`
   and `title`, and implement `update(ctx)`.
2. Add the class to `REGISTRY` in `gbsystem/modules/__init__.py`.
3. Add a settings block under `modules` and a `[key, width]` entry to
   `dashboard.layout`.

## Files written at run time (git-ignored, under `data/`)

| Path | Written by | Contents |
|---|---|---|
| `journal.json` | analyst | The first stop of each position, which sets its 1R |
| `alerts.json` | alerts | Your price alerts |
| `history/YYYY-MM-DD.jsonl.gz` | time_machine | Recorded snapshots |
| `skills/exports/trades.csv` | analyst | Journal export for the skills |
| `traders/*.csv`, `skills/calendar/*.json`, `skills/cot/*.json` | you or the skills | Inputs |
