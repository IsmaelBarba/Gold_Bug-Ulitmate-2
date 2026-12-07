# Install and use

## 1. MT5 files

1. In MetaTrader 5, open **File > Open Data Folder**.
2. Copy the files from this repo's `mql5/` folder:
   | File | Copy to |
   |---|---|
   | `mql5/Indicators/GoldBug_Ultimate_2_v240_gbsys.mq5` | `MQL5\Indicators\` |
   | `mql5/Include/GBExport.mqh` | `MQL5\Include\` (the indicator won't compile without it) |
   | `mql5/Experts/GB_Bridge.mq5` | `MQL5\Experts\` |
3. Open both `.mq5` files in MetaEditor and compile each one (F7).

## 2. Attach them

4. Attach **GoldBug_Ultimate_2_v240_gbsys** to one chart **in place of** the
   original v2.40. It works exactly like v2.40, and also writes
   `Common\Files\gbsys\snapshot.json` for the system.
   To scan crypto or the US indices, add their exact broker names to
   `InpSymbols`, for example `BTCUSD`, `US500.cash` or `US30`.
5. Attach **GB_Bridge** to any chart. It starts read-only, with
   `InpAllowTrading = false`. Placing orders also needs **Algo Trading** on in
   the MT5 toolbar. Try it on a **demo account** first.

## 3. Dashboard and skills (Windows)

6. Clone this repo.
7. Install Python 3.10 or newer, ticking "Add python.exe to PATH" during setup.
8. In the repo folder, run `pip install -r requirements.txt`. This only
   installs `tzdata`, which the trading-window clock needs on Windows.
9. Run `scripts\install_trading_skills.ps1` in PowerShell. It installs the
   Claude Trading Skills, the day-trader skills, and the 11 `gb-*` MT5 skills
   into `%USERPROFILE%\.claude\skills`. If Windows blocks the script, run this
   first: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.

## Use

* **Dashboard:** run `python -m gbsystem` (or double-click
  `scripts\start_dashboard.bat`). It opens http://127.0.0.1:8765.
  To try it without MT5, run `python -m gbsystem --source demo`.
* **Panels:** Entry timer, Budget, Risk, Chart scanner, Exit planner,
  Price alerts, Order execution, News, Learning analyst, Trader tracker and
  Time machine. To reorder or hide panels, edit `dashboard.layout` in
  `config/settings.json`. Put your own changes in
  `config/settings.local.json`.
* **Skills in Claude Code:** for example `/gb-scanner`, `/gb-timemachine`,
  `/gb-risk` and `/gb-broker`. The same commands also work in a terminal:
  `python -m gbsystem.cli scanner`, `plan EURUSD`, `risk --record`.
* **Replay a recorded day:** `python -m gbsystem --source replay --day YYYY-MM-DD`.
* **An order is sent only when all of these hold:**
  1. The risk check passes.
  2. You confirm: press Send on the dashboard, or give an explicit yes to `/gb-broker`.
  3. GB_Bridge has `InpAllowTrading = true`.
  4. Algo Trading is on.

  GB_Bridge also refuses any order without a stop, caps the lot size
  (`InpMaxLots`), and ignores any command older than 30 seconds.

## If something is wrong

| You see | Fix |
|---|---|
| "No indicator export at …" | The patched indicator isn't on a chart, or it was compiled without `GBExport.mqh` |
| "No account file at …" | GB_Bridge isn't attached, or MT5 is closed |
| "Indicator export is N s old" | MT5 is closed or disconnected |
| Odds say "waiting for bars from GB_Bridge" | Wait about a minute: GB_Bridge exports bars every 60 seconds |
| MT5 runs on another machine or under Wine | Set `source.common_files_dir` in `config/settings.local.json` |
