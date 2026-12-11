# GoldBug Matrix backtest

Replays the GoldBug Ultimate 2 v2.40 setup logic on M5 history, deciding at every
M15 close like the indicator, and scores trades with the Time Machine's exits
(stop beyond the last 3 H2 candles, breakeven at 1R, trail beyond the current H2
candle from 2R, 72 h horizon). It also scores a fixed 2R target and random entries
with the same stop and exits, as a baseline.

1. In MT5 run `mql5/Scripts/GB_ExportHistory.mq5` (Max bars in chart: Unlimited).
   It writes `Common\Files\gbsys\history\<NAME>_M5.csv` (server time).
2. `python -m backtest.matrix_bt <history folder> <output folder> [--from 2024-01-01] [--to 2026-12-01]`

Outputs: `summary.csv` (one row per variant), `trades.csv`, `candidates.csv.gz`
(every decision with a Matrix side and the pass/fail of each filter and gate).

Variants: a ladder that adds one filter at a time to the raw Matrix signal, and
"FULL without X" for each filter, so you can see what each one adds.

Not modelled: CFB gate (off by default), session filter (off), live-tick timing
inside the M15 bar (the decision price is the open of the next M15 bar).
