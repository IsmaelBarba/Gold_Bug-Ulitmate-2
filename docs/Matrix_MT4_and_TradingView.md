# GoldBug Breakout Matrix v4.38 on MT4 and TradingView

Both are ports of `mql5/Indicators/GoldBug_Breakout_Matrix_MT5_v4_38_No_CHF_Ultimate_Link.mq5`.
Same 5 slots and defaults (D1/6 live, H4/12, H1/16, H1/8, M15/16 closed), same box, B%, rank,
breakout power, any-3 highlight, full alignment, STRETCH warning, Bias/Stage/Assess columns and alerts.
They are scanner labels, not entry signals (2020-26 tests: coin flip after costs).

## MT4: `mql4/Indicators/GoldBug_Breakout_Matrix_MT4_v4_38_No_CHF.mq4`
1. Copy it to `MQL4\Indicators` (File > Open Data Folder in MT4), open it in MetaEditor 4, press F7.
2. Drag it onto any chart. Symbols come from Market Watch, CHF pairs skipped, like MT5.

Changes from MT5 (code only, same results):
- bars read with iHigh/iLow/iClose/iTime instead of CopyRates; MT4 loads other symbols' history
  on first request, so a cell may show `--` for a refresh or two;
- `input group` headings become separator inputs; GetTickCount64 becomes GetMicrosecondCount;
- use only MT4 timeframes in the slots (M1, M5, M15, M30, H1, H4, D1, W1, MN1);
- the GBSL_ link to the Ultimate 2 dashboard is off by default (no MT4 dashboard reads it).

## TradingView: `tradingview/GoldBug_Breakout_Matrix_v4_38.pine`
1. Pine Editor > New > paste the file > Save > Add to chart (Pine Script v6).
2. Edit the Symbols list in the settings (EXCHANGE:TICKER, comma-separated).
3. Alerts: Create alert > condition "GB Matrix 4.38" > "Any alert() function call".

Differences:
- TradingView allows 40 unique data requests per script (64 on Expert/Ultimate). The script uses
  one per symbol per distinct slot timeframe (+ D for the ATR): defaults use 4, so 10 symbols fit
  (chart symbol + 9 in the list). Extra symbols are dropped and the title says how many.
  Set "Data request limit" to 64 on a professional plan.
- Values update on live data; while the market is closed the last bar shows the last session.
- No GBSL_ link (TradingView cannot reach MT5).
