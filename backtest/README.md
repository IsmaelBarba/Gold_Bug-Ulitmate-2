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

## Classic methods and combinations

`python -m backtest.compare <history folder> <output folder> --matrix-candidates <matrix output>/candidates.csv.gz`

Scores the Matrix, the GoldBug full setup and ten classic methods (Stochastic, Williams %R,
Bollinger %B, Donchian/Turtle 20 and 55 day, Darvas, London and New York opening ranges,
Elder Triple Screen, H4+H1+M15 20-bar break, TTM Squeeze, NR7) with identical exits, window and
spread filter, then every pair and triple of them (ranked on data before `--split`, checked after).
Needs `numba`. M1 MT5 exports convert to the M5 input with a short groupby (see the thread notes).
