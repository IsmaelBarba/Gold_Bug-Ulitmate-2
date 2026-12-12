# GoldBug Ultimate 2 trading system

A trading system built around the **GoldBug Ultimate 2 v2.40** scanner indicator for
MetaTrader 5. The indicator still finds the setups. This system adds what comes
around them: scanning, news, timing, risk, exits, budget, alerts, order
execution, a learning journal, trader tracking and a time machine. Everything
shows on one local dashboard.

![Dashboard with demo data](docs/img/dashboard-demo.png)

## How it fits together

```
MT5  ─ GoldBug_Ultimate_2_v240_gbsys (indicator with export built in) ─► gbsys/snapshot.json ─┐
     ─ GB_Bridge (EA): account, positions, deals, H2 candles   ─► gbsys/account.json  ─┤
     ◄─ GB_Bridge executes gbsys/cmd/*.cmd, answers gbsys/results/*.res ◄───────────┐  │
                                                                                 │  ▼
                         Python engine (gbsystem) ── adapter ── 13 modules ── dashboard (http://127.0.0.1:8765)
```

The design keeps changes cheap if the dashboard indicator changes:

* **One data contract** (`gbsystem/contract.py`, schema `gb.snapshot/1`). Only
  the export block (source: `mql5/Include/GBExport.mqh`) knows the indicator's internals. If you change the
  indicator, update that one file and nothing else moves.
* **Adapters** (`gbsystem/adapters/`): live MT5 files, demo data, replay. To use
  another source, add an adapter.
* **Modules** (`gbsystem/modules/`): each one reads the shared context and
  returns a panel. You can switch any module on or off in `config/settings.json`.
* **Generic dashboard**: panels are drawn from the data the modules send.
  Reorder, resize or hide them in `dashboard.layout` without touching HTML.

## Modules

| Module | What it does | Related Claude Trading Skill |
|---|---|---|
| Chart scanner | Lists every scanner symbol, with Ready setups first, the Matrix %, Time Locks and the reason for each state | `technical-analyst` |
| News monitor | Shows high-impact events and blocks symbols during a blackout window around each event. Sources: a calendar feed, a manual CSV, or skill output | `fxmacrodata-calendar`, `economic-calendar-fetcher`, `market-news-analyst` |
| Entry timer | Counts down to the next M15 decision and follows your window: Monday 19:00 Chicago to Friday 08:00 New York, with a 14:00–19:00 Chicago pause | `pre-trade-discipline-gate` |
| Risk manager | Sizes each Ready setup at 1% risk and checks the budget, window, news, spread, open-risk cap, position count and currency exposure | `position-sizer`, `pre-trade-discipline-gate` |
| Decision aid | For each Preview / Ready setup: spread + commission as a share of the stop, session (London / New York open or not), news ahead and your window. It never picks a side; buttons record whether you take or skip and why. See [docs/DECISION_AID.md](docs/DECISION_AID.md) | `pre-trade-discipline-gate` |
| Judgement journal | Logs every Ready signal, links your MT5 trades to it (taken, against, skipped, or your own idea) and scores each against the indicator's plan and a coin flip, so you can see where your judgement beats the indicator | `trade-performance-coach`, `signal-postmortem` |
| Exit planner | Moves the stop to breakeven at 1R and starts trailing at 2R, beyond the last H2 candle. Flags positions without a stop | `exit-manager` |
| Price alerts | Lets you set your own price alerts, and keeps a feed of all system alerts. Optional webhook and sound | – |
| Order execution | Has three modes: off, confirm (a Send button on each ticket, the default) and auto. The EA has its own kill switch and lot cap | – |
| Budget manager | Applies daily, weekly and monthly loss limits, a pause after a losing streak, and a monthly target | `drawdown-circuit-breaker` |
| Learning analyst | Builds the journal from MT5 deals: R multiples, win rate, profit factor, and results by symbol, hour and day. Exports files for the skills | `trade-performance-coach`, `weekly-performance-digest`, `signal-postmortem` |
| Trader tracker | Reads other traders' trade histories as CSV, shows whether they agree with your Ready setups, and shows COT positioning | `cot-contrarian-detector` |
| Time machine | Records every snapshot, replays any recorded day, and scores past Ready setups (target reached before the stop?) | `backtest-expert`, `mt5-robot-tester` |

## Setup

Step-by-step guide: **[docs/INSTALL.md](docs/INSTALL.md)**. On Windows, one PowerShell line installs a **GoldBug Trading** desktop app (no git needed).

1. **Indicator.** Copy `mql5/Indicators/GoldBug_Ultimate_2_v240_gbsys.mq5` to
   `MQL5/Indicators/`, compile it, and attach it to one chart instead of the
   original. It is a single file: your v2.40 with the export code built in (see
   `docs/INDICATOR_PATCH.md`). Your original file is kept unchanged next to it.
2. **Bridge EA.** Copy `mql5/Experts/GB_Bridge.mq5` to `MQL5/Experts/`, compile
   it, and attach it to any chart. By default it is read-only (`InpAllowTrading=false`).
3. **Dashboard.** Install Python 3.10 or newer, then run `pip install -r requirements.txt`
   (this only adds tzdata on Windows). Then run:
   ```
   python -m gbsystem                 # live, from MT5
   python -m gbsystem --source demo   # try it without MT5
   python -m gbsystem --source replay --day 2026-12-08   # time machine
   ```
   On Windows you can double-click `scripts/start_dashboard.bat`.
4. **Skills.** The 11 `gb-*` skills in `skills/` are the day-trader skills
   adapted to MT5 (forex, metals, crypto, NASDAQ, S&P 500, Dow). The install
   script below copies them into Claude Code. You can also run any of them
   from a terminal: `python -m gbsystem.cli scanner`, `plan EURUSD`,
   `risk --record`, and so on.
5. **Claude Trading Skills (optional).** Run `scripts/install_trading_skills.sh`
   (or the `.ps1` on Windows). It runs the clone and copy commands from the
   project brief. `docs/SKILLS.md` shows how to point each skill at this
   system's files.

To change settings for yourself only, put them in `config/settings.local.json`.
That file is git-ignored and merged over `settings.json`.

## Safety

* Orders need **all** of these: execution mode `confirm` or `auto`, the risk
  manager's approval, `InpAllowTrading=true` on the EA, and Algo Trading
  enabled in MT5.
* The EA refuses orders without a stop, caps the lot size (`InpMaxLots`), and
  ignores any command older than 30 seconds.
* The dashboard only listens on 127.0.0.1 and refuses actions sent from other
  websites.
* Test on a demo account first. Nothing here is financial advice.

## Tests

```
python -m unittest discover -s tests
```
