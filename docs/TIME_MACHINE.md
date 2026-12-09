# Time Machine for MT5 (GB_TimeMachine)

`mql5/Indicators/GB_TimeMachine.mq5` is a standalone Time Machine. It runs in
MT5 on its own and needs no Python. It scores every GoldBug **Ready** setup
against what price did next and shows the results in a panel on the chart:

* trades, win rate, average R, total R and profit factor, under **your rules**
  (breakeven at 1R, then trail beyond the H2 candle from Target R) and under a
  **fixed target** (Target R or stop, whichever comes first)
* best and worst result, average run-up and dip, buys against sells
* a table by symbol
* **< Prev / Next > / Latest** buttons that step the chart back to any past
  setup and draw its entry, stop, breakeven, target and exit. **All** switches
  between every symbol and this chart's symbol only. **Open chart** switches
  the chart to the setup's symbol. Clicking an arrow on the chart opens that
  setup.

## Why GoldBug has to log the setups

GoldBug decides Ready only for the live bar. It never writes past bars
(`OnCalculate` says so: "Historical chart bars do not represent a scanner
backtest"). So no indicator can read old Ready setups off the chart.
Instead, `GoldBug_Ultimate_2_v240_gbsys` now logs every Ready setup, for every
scanner symbol, to:

```
%APPDATA%\MetaQuotes\Terminal\Common\Files\gbsys\timemachine\journal.csv
```

The Time Machine reads that file. Results go to `results.csv` in the same
folder, and the dashboard's Time machine card shows a summary of them.

## Install

1. Copy `mql5/Indicators/GB_TimeMachine.mq5` and the updated
   `mql5/Indicators/GoldBug_Ultimate_2_v240_gbsys.mq5` to `MQL5\Indicators\`.
2. Compile both in MetaEditor (F7).
3. Keep **GoldBug_Ultimate_2_v240_gbsys** on its chart as before. From now on
   it logs each Ready setup.
4. Open a **second chart** (any symbol) and attach **GB_TimeMachine** there.
   GoldBug's dashboard and the Time Machine panel would cover each other on
   one chart.

## Fill it with history (Strategy Tester)

Live logging starts empty. To score past months straight away:

1. **View > Strategy Tester**. Choose **Indicator** and select
   `GB_TimeMachine`.
2. Pick a symbol from your scanner list and the **M15** timeframe. Choose a date
   range, for example the last 3 months.
3. Set Modelling to **1 minute OHLC** (Every tick is much slower). Turn on
   **Visual mode**: MT5 tests indicators only in visual mode.
4. Press **Start**, then drag the speed slider to the right.

The tester loads GoldBug, which replays its scanner bar by bar. GoldBug's
Ready decisions need the other scanner symbols too, so the first run downloads
their history and is slow. Every Ready setup it finds, on every scanner symbol,
is logged with the tag `tester`. The panel updates as the test runs. When it
finishes, the Time Machine on your live chart shows those setups next to the
live ones.

Running the same range twice does not double-count: setups are matched by
symbol, side and breakout time.

## Inputs worth knowing

| Input | Default | What it does |
|---|---|---|
| Which setups to use | Live and tester | Or live only, or tester only |
| Only the last N days | 0 (all) | Limits the stats to recent setups |
| Headline exit model | Your rules | Drives the by-symbol table and the arrow colours |
| Breakeven R | 1.0 | Stop moves to entry at this R |
| Trail TF / Trail bars | H2 / 1 | Trail just beyond the current H2 candle, as GoldBug manages trades |
| Horizon hours | 72 | A setup still open after this long is closed at the last price |
| Stats for | All symbols | Or this chart's symbol only |
| Panel X / Y | 12 / 28 | Move the panel |

## How scoring works

* Entry is GoldBug's entry price at the moment it turned Ready (the ask for a
  buy, the bid for a sell). The stop and target are GoldBug's own.
* Price is walked forward on M1 bars from the bar after the entry. Sells exit
  on the ask (bid plus the bar's spread).
* If one bar touches both the stop and the target, it counts as the stop.
* Your rules: the stop moves to entry at the breakeven R. From Target R the
  stop trails just beyond the low (buy) or high (sell) of the current H2
  candle, plus 0.05 ATR. It only moves when it locks in profit. A change made
  on one bar applies from the next bar.
* M1 history decides the results. If your broker keeps little M1 history,
  old setups show as "no data".

## Limits

* Neither file has been compiled here. Compile both in MetaEditor and send the
  error lines if any appear.
* In the tester, GoldBug uses the default inputs saved in its file, not the
  inputs on your live chart. If you changed inputs on the chart, change the
  defaults in the `.mq5` to match before testing.
* The tester replay of GoldBug follows its own code, but it uses simulated
  quotes, and other symbols only tick when the tester feeds them. So a tester
  Ready setup is a close estimate of what the live dashboard would have shown.
