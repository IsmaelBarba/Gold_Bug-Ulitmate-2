# Install and use

## Desktop app (Windows, no git needed)

Open **PowerShell** (Start menu, type "PowerShell") and paste:

```
irm https://raw.githubusercontent.com/IsmaelBarba/Gold_Bug-Ulitmate-2/claude/project-thread-4t7brh/scripts/setup_goldbug.ps1 | iex
```

The script:

* downloads the system to `%LOCALAPPDATA%\GoldBug\app`
* installs Python 3.12 if you don't have 3.10 or newer (through winget)
* installs the Claude skills (the `gb-*` skills, the `trader-*` skills and the Claude Trading Skills)
* puts a **GoldBug Trading** icon on your desktop and in the Start menu

Double-click the icon. The dashboard opens in its own window, and closing the
window stops it. The Start menu also has **GoldBug Trading (demo data)** and
**Update GoldBug Trading**. To update, run the script again: it keeps your
`data` folder and your `settings.local.json`.

In the app, the **Tools** panel runs any skill's tool with one click: scan,
plan a trade (entry, stop, size, risk check and odds), risk check, news,
budget, managing open trades, reviewing your trading, and other traders.

You still need the MT5 part below (steps 1 to 5).

## 1. MT5 files

The export code is built into the indicator file, so you need just two files.

1. In MetaTrader 5, open **File > Open Data Folder**.
2. Copy the files from this repo's `mql5/` folder:
   | File | Copy to |
   |---|---|
   | `mql5/Indicators/GoldBug_Ultimate_2_v240_gbsys.mq5` | `MQL5\Indicators\` |
   | `mql5/Experts/GB_Bridge.mq5` | `MQL5\Experts\` |
   | `mql5/Indicators/GB_TimeMachine.mq5` (optional) | `MQL5\Indicators\` |
3. Open the `.mq5` files in MetaEditor and compile each one (F7).
   The Time Machine indicator is explained in [TIME_MACHINE.md](TIME_MACHINE.md).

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
* **Time Machine in MT5:** attach `GB_TimeMachine` to a second chart, or run
  it in the Strategy Tester to score months of past setups. See
  [TIME_MACHINE.md](TIME_MACHINE.md).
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
| "No indicator export at …" | The patched indicator (`_gbsys`) isn't on a chart, or the original v2.40 is attached instead |
| "No account file at …" | GB_Bridge isn't attached, or MT5 is closed |
| "Indicator export is N s old" | MT5 is closed or disconnected |
| Odds say "waiting for bars from GB_Bridge" | Wait about a minute: GB_Bridge exports bars every 60 seconds |
| MT5 runs on another machine or under Wine | Set `source.common_files_dir` in `config/settings.local.json` |
