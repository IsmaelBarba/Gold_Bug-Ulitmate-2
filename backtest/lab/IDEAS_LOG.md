# GoldBug improvement loop: ideas log

Every idea tested, win or lose, so nothing is tested twice. Data: DATA1-8 M1 exports (Dec 2020 to Dec 2026),
25 FX pairs + XAUUSD + USATECH (USA500/USA30 for index studies), converted to M5 by `scripts/conv.py`.
Tune on 2020-2024 (IS), confirm on 2025-2026 (OOS).

**Costs**: the bar's spread (median of the M1 spreads in the M5 bar, floored for indices/gold) on every round trip,
plus 0.7 bp of price commission for FX and gold (raw-spread account, about $7 per lot round turn). The earlier
studies charged spread only, so their numbers read about 0.03-0.04R better than these.

**Matched random control**: every signal trade is replayed on the other side at the same moment, same symbol, same
stop distance and the same exits. `rand` = average of both sides = what a coin flip would have earned there.
`edge` = signal minus rand. A rule only has information if its edge is clearly above zero in both periods.
Filters that pick wider stops or cheaper moments improve R for the coin flip too, so they show no edge.

| # | Idea (why it could work) | Result | Verdict |
|---|---|---|---|
| 1 | Re-test v2.50 best preset against the matched control | v2.50 best: IS -0.042R (rand -0.041, edge -0.001±0.009), OOS -0.061R (rand -0.056, edge -0.005±0.012). Raw Matrix V0: edge -0.017 / -0.011. Removing quality, currency map or ADX changes edge by <1.5 SE. All of v2.50's gain over V0 is matched by the coin flip: it comes from picking trades with wider stops (lower cost per R) and earlier exits, not from direction. | No directional information. Components do not earn their place as signals. |
| 2 | Cost gate: trade only when spread+commission ≤ 5% (or 3%) of the stop (costs are certain, edge is not) | V0 ≤5%: IS -0.067 / OOS -0.068 (edge -0.008 / +0.007). v2.50 best ≤5%: IS -0.016 / OOS -0.039 (edge +0.011 / -0.002). Lifts R about as much as all of v2.50's filters, with one setting, but the coin flip improves equally. | Reduces losses, no edge. Candidate simplification, not an edge. |
| 3 | Screen 18 features (each Matrix slot, momentum 15m-5d, previous-day levels, currency strength) × 3 horizons for any predictive power (rank IC, top-minus-bottom fifth) | Largest consistent effect: 15-minute reversal (IC -0.017 IS, -0.010 OOS, negative on all 29 symbols), worth about 0.02-0.03 H1 ATR. Round-trip cost is about 0.10 H1 ATR (FX median). Matrix slot readings: IC -0.002 to -0.009, slightly contrarian. | Real but 3-5x too small to pay costs. Fail. |
| 4 | Hour-of-day seasonality (currencies weaken in their home session, Breedon & Ranaldo 2013) | Hourly profiles repeat in a few crosses (EURGBP corr 0.77 IS vs OOS, GBPCHF 0.67) but about 0.03 H1 ATR per hour vs 0.10 cost. Note: 17:00 NY rollover spread widening fakes a large "drop" in mid-price returns; the user's pause already avoids it. | Too small. Fail. |
| 5 | Index intraday momentum (morning move predicts last half hour; Gao et al. 2018, Baltussen et al. 2021: dealer gamma hedging) | US500/USTEC/US30: 09:30-15:00 predicts 15:00-16:00 with corr 0.17-0.22 OOS but -0.01 to +0.10 IS; other splits flip sign. | Not stable. Fail. |
| 6 | Machine learning on all features (LightGBM, trained 2020-23, checked 2024 and 2025-26) | 4 h horizon: IC +0.005, top-minus-bottom 10% ≈ 0.02 vs 0.12 cost. 24 h horizon, FX only: IC +0.024 (2024) / +0.019 (2025-26), long top 10% / short bottom 10% ≈ +0.12 H1 ATR vs 0.135-0.146 cost. Driven by 5-day pair and currency momentum interactions. | Faint daily-horizon information, still below costs. Fail (lead noted). |
| 7 | Daily trend following (time-series momentum 20/60/120 d, Donchian 20/55 with half-length exits; decades of evidence) | Vol-scaled, costs on every change. Mean Sharpe per instrument IS -0.10 to -0.30, OOS -0.57 to +0.07; gross returns ≈ 0 or negative. FX trends were absent in 2020-2026. | Fail. |
| 8 | Matrix geometry: ±99 threshold 90/99/110, 2/3/4 slots, box lengths halved/doubled, whole stack one level up (H4/D1) | 12 settings. Edge from -0.026 to -0.003 IS and -0.022 to -0.003 OOS, all ≤ 0. Nothing beats the coin flip at any setting; v2.40 defaults are as good as any. | No setting has information. Fail. |
| 9 | Fade the Matrix in quiet markets (H4 ADX < 20/25/any), stop 1.5 H1 ATR, 1-1.5R target, 24 h (range traders fade box edges) | Edge -0.010 to -0.001 IS, -0.018 to +0.014 OOS. R -0.07 to -0.11. | Fail. |
| 10 | Wide stops and long holds (1-3 D1 ATR stop, 3-10 days, no target), normal and one-level-up Matrix (costs shrink per R) | 3 D1 ATR / 10 days: R -0.019 IS / -0.017 OOS (closest to zero of any rule), but edge +0.003 / +0.000: the coin flip does the same. | Reduces cost only. Fail. |
| 11 | Gold and Nasdaq only, buys or sells only | XAUUSD buys: +0.052R IS (n=482) / +0.067R OOS (n=215), edge +0.07±0.05 / +0.09±0.075: about 1.3 SE, and it is gold's 2020-26 bull market, not the Matrix. USATECH: nothing. | Too thin and regime-bound. Fail. |
| 12 | Matrix by session (London open, NY open, Asia, midday), breakout and fade | Breakouts: edge -0.041 to -0.001 in every session. Fades: few trades pass the spread rule (186-1,167), signs flip between periods. | Fail. |
| 13 | Enter on the first 15-minute pullback after the break (uses the 15-min reversal from #3) | Edge -0.021 IS / -0.036 OOS: worse; the pullbacks that come are the breaks that fail. | Fail. |
| 14 | Fade the weekend gap (thin Sunday-open liquidity overshoots) | Gap direction carries information (edge +0.23 to +0.40 at the open, both periods) but the Sunday-open spread eats it: R -0.10 to -0.29. Entering 60 min after the open: R -0.02 IS / +0.07 OOS, edge +0.07 / +0.15. At 120 min the edge is gone (-0.06 IS). Works at one narrow delay only, outside your trading window, and depends on Sunday spreads being priced right in M5 data. | Overfit risk; lead only. Fail. |

## Stop rule

Ideas 2-14 are thirteen different, reasoned ideas in a row without a validated improvement. What is left needs data
these files do not have: swap rates (carry), an economic calendar (news), real traded volume or order book.

## Round 4-5: new information (Dec 12)

New data, all lined up so nothing is used before it was public:
- **US news calendar** (`ext/us_calendar.csv`): release times of NFP, CPI, PPI, PCE, retail sales and GDP from the
  St. Louis Fed's ALFRED vintage dates (08:30 New York), and FOMC decisions (14:00) from federalreserve.gov. 551 events, 2020-2026.
- **Interest rates** (`ext/rates_monthly.csv`): FRED. Fed funds, ECB deposit rate, 3-month interbank rates for GBP, JPY, CHF,
  CAD, AUD and NZD, used one month late. Swap modelled as the rate difference minus a 0.75%/year broker markup.
- **COT positioning** (`ext/cot_net.csv`): CFTC legacy futures report, large speculators' net position as a share of open
  interest, for the 7 currency futures, gold and the dollar index. Used from the Monday after each report, as a 52-week z-score.
- **Related markets**: Yahoo daily US 10-year yield, dollar index, VIX, from the day before.

| # | Idea (why it could work) | Result | Verdict |
|---|---|---|---|
| 15 | Matrix breakouts timed around US news (news moves are real information) | Within 2 h before: edge -0.074 IS / +0.160 OOS. 0-60 min after: -0.040 / +0.021. 1-4 h after: -0.018 / +0.135. Away from news: -0.014 / -0.014. Signs flip. | Fail. |
| 15b | Follow the first 15-30 min news move (post-news drift) | Edge -0.080 / -0.093 (+15 min), -0.083 / -0.093 (+30 min): following the news move loses about 0.12R per trade in both periods. | Fail, and the opposite is worth testing (16b). |
| 16 | Carry: Matrix breakouts in the high-yield direction, or simply holding the high-yielder each week, swap included | With your exits: edge -0.028 / -0.007. With 3 D1 ATR stops and 10 days: +0.008 / +0.002. Weekly carry hold: +0.005 / +0.007, R -0.04 / -0.05. Swap gains are too small against daily-ATR risk, and carry pairs did not trend. | Fail. |
| 16b | Fade the first 30-min move after US news (stop 1.5 H1 ATR, 4 h): thin liquidity overshoots and partly reverses | USD pairs + gold + Nasdaq: R +0.060 IS (2,150 trades) / +0.084 OOS (1,043), edge +0.081 / +0.110. Holds across nearby settings (delay 15-30 min, threshold 0.2-0.5 ATR, stop 1-2 ATR, horizon 2-8 h); fades out at 60 min delay. 5 of 7 event types positive both periods (CPI, NFP, PCE, PPI, GDP); FOMC flat, retail sales negative. But one news release moves all USD pairs together: counted per event, R is +0.025 ± 0.047 IS (365 events) and +0.070 ± 0.080 OOS (129 events), edge +0.058 ± 0.042 / +0.111 ± 0.068: about 1.5 standard errors in each period. | Strongest lead so far. Not proven: too few independent events. |
| 17 | COT positioning: trade with or against the crowd, or fade crowded positions weekly | Matrix with crowd: edge -0.031 / -0.010; against: +0.003 / -0.017. Weekly fade of |z| ≥ 1.5: +0.023 / +0.007, R -0.017 / -0.041. | Fail. |
| 18 | Related markets: yesterday's US 10-year yield move, 5-day dollar trend, VIX level | 10y agree: -0.082 / -0.040; 10y against: -0.015 / +0.100; dollar trend agree: -0.031 / +0.064; against: -0.031 / -0.049; VIX > 20: -0.027 / +0.014; VIX < 15: -0.031 / -0.063. Signs flip between periods. | Fail. |
| 16c | Confirm 16b on new events with the rules fixed in advance (+30 min, 0.3 ATR, 1.5 ATR stop, 4 h): ECB (13:45 Frankfurt, 55), BoE (12:00 London, 55) and RBA (14:30 Sydney, 68) decisions, on that currency's pairs. Dates from ecb.europa.eu, the BoE's mpcvoting.xlsx and rba.gov.au (`ext/cb_calendar.csv`). BoC and BoJ left out: no reliable historical announcement times. | Per event: BoE +0.30 IS / -0.20 OOS, ECB +0.06 / -0.29, RBA -0.20 / -0.05. All 156 events: R -0.024 ± 0.094, edge +0.027 ± 0.074. | Not confirmed. The US result was chance or US-specific. Dropped. |

The loop stopped again after this round: 17 ideas tested, none validated. Following the first news move did lose money
(-0.12R per trade on US events), but only as the mirror of a fade that does not hold up, so it supports "don't
chase" and nothing stronger.
