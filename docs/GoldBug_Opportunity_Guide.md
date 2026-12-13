# GoldBug Opportunity edition

Research release for Ismael Barba · December 2026

Both indicators run independently. They share the same calculations. Existing GoldBug files, prior presets, exported buffers, bridge and dashboard integrations are left alone. This edition uses chart objects only. It does not produce the old EA signals, export commands or modify any trades.

## Install in MetaTrader 5

1. Choose **File > Open Data Folder** in MT5. Open **MQL5 > Indicators**.
2. Copy both .mq5 files there. No include file or DLL is required.
3. Press F4 to open MetaEditor. Open each source and press F7. Check the Errors tab. The builds provided are source files. Compilation and visual behavior in MT5 still need terminal verification.
4. Refresh Navigator in MT5. Attach **GoldBug_Opportunity_Matrix_v500** to a dedicated chart. Use a second chart for **GoldBug_Ultimate_2_v300**. M15 is a convenient view for the levels. The calculations use fixed timeframes on any chart.
5. Keep the same UseM5 and ExtraCostBps settings on both charts for matching assessments. Leave popups enabled on at most one chart to avoid duplicate notices. They start off.
6. Allow MT5 time to load several timeframes. A closed market, missing bars, an unrecognized name or a stale quote can prevent an assessment. Check the reason on the panel.

## Watchlist and chart

Matrix loads visible Market Watch symbols when attached. Reattach after changing the list. To override it, type exact broker symbols into SymbolsToScan, separated by commas. Include any suffix such as .FX or .IDX. Explicit names may be added to Market Watch. The scanner visits up to eight symbols per second in the listed order. The full list refreshes over several seconds. For 80 symbols a full pass takes about 10 seconds when the timer keeps up.

Use the page arrows to browse and click a symbol button to inspect it in the footer. This selects a row without changing your chart symbol. Hover over a row for the full reading. Enlarge the chart to see additional columns. At about 960 pixels all columns fit. A green stripe means Review. Blue means Watch. Amber flags cost or extension. Pink flags caution or invalidation.

Ultimate 2 follows the current chart symbol. Blue dashed lines mark the six-hour range. The pink dotted line is the M15 close that would cancel the active breakout hypothesis. The lines show current context, not historical recommendations. Collapse the panel with the minus button. ShowLevels switches lines off. Use a separate chart to avoid covering the watchlist.

## What the numbers mean

| Question | Reading |
|---|---|
| Direction | H4 Bullish or Bearish requires a three-bar net change exceeding half of the 14-bar H4 average true range in that direction. Otherwise Mixed. M15 Up or Down identifies the actual break and can disagree. |
| Structure | D1 Upper, Middle or Lower locates the last completed daily close inside its trailing 20-day high-low range. |
| Movement | Typical H4 is the median high-low range of the last 20 completed broker H4 candles with positive range. It is a historical reference in broker points. It is neither a target nor a forecast of remaining movement. |
| Efficiency | Absolute net movement over 16 closed M15 bars divided by their entire high-low range. 100% means the open and close lie at opposite extremes. It does not measure every intrabar reversal. |
| Location | Early is up to 0.35 H1 ATR beyond the frozen edge, Outside is 0.35 to under 1, Extended starts at 1. Retest means price is back at or slightly inside the edge. Room is the distance in points from the M15 close to the prior 20-day extreme in the break direction, or H4 direction without a break. Beyond means the reference has been passed. |
| Cost | Live ask minus bid, plus ExtraCostBps times bid divided by 10,000, expressed as a percentage of Typical H4. At zero the display is spread only. A positive input is one round-trip allowance for commission and slippage across all symbols. No swap is modeled. This is a comparison with a whole historical range, not a return calculation. |
| Invalidation | A closed M15 candle 0.15 H1 ATR back inside the broken edge, using ATR fixed at the event. It is a reference level, not a broker stop. The stage becomes Failed until a new qualifying break or expiry. |

## Stage rules

- **Compression** requires average true range over three H1 bars below 75% of the previous 14, with six-hour width at most 2.5 times that previous average. H1 Tight means this condition holds. Wide means the three-bar average exceeds 120% of the previous 14. Other conditions are Normal.
- **Breakout** begins with an M15 close crossing a boundary made from six H1 candles completed before that M15 candle opened. The box freezes for up to eight M15 readings including the crossing. A breakout can occur without prior compression. A break that has yet to qualify for expansion stays labeled Breakout. The age is measured at the last M15 close.
- **Expansion** needs a prior breakout, at least 0.35 H1 ATR extension, positive one-bar and two-bar progress in its direction, and either a Wide H1 reading or accelerating M15 progress.
- **Exhaustion** requires a prior breakout, an excursion of at least 0.75 H1 ATR, a retreat of at least 0.35 ATR from that extreme and a counter-directional latest close. It is a caution flag, not proof of reversal.
- **Range** is the fallback without a recent active break, failed break or compression. After two hours the indicator forgets an old crossing. An Outside reading alone cannot revive it.

## What deserves attention

**Review** requires a break younger than one hour that agrees with H4, is still outside the box and is under one H1 ATR extended. Efficiency must reach 30%, cost must be at most 10% of the typical H4 range and any unbroken daily extreme must be at least 25% of that typical range away. A session gap in the last 16 M15 bars blocks Review. UseM5 optionally requires the last completed M5 body to agree. Caution, Extended, Failed and stale readings take priority. Watch means a condition is forming or a requirement is pending. Skip means no recent trigger or conflicting direction.

ReviewAlerts enables local popups on transitions into Review, at most once per observed break per running instance. First load and recovery from stale data are silent. Price bars are closed, but live spread and optional M5 changes can change the assessment between M15 closes. Quotes older than three minutes are treated as stale when sampled. Times are broker time.

## Evidence and limits

This is a new experimental display. The stage thresholds are design choices. Neither the earlier directional tests nor the small improvements in efficiency forecasting validated these rules as a profitable strategy. The panels use descriptive statistics and do not run a machine-learning forecast.

A portable C++ replay of the calculation code checked 640,340 M15 observations from EURUSD, GBPJPY, USDJPY, XAUUSD and USATECH in the supplied 2020–2026 data. It exercised all six stage labels and checked direction, age and extension boundaries, freshness, M5 disagreement, cost blocking and invalidation placement. Separate synthetic checks covered popup suppression on start and reconnect and duplicate transitions. These are behavior checks only. They do not establish performance, pixel layout, terminal execution or MetaEditor compilation.
