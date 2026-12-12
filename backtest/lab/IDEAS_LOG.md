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
