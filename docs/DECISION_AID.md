# Decision aid and judgement journal

Six years of backtests (2020-2026, 25 FX pairs, gold and indices, each signal
compared with a coin flip taken at the same moment with the same stop) found
that GoldBug, traded mechanically, does not pick direction better than chance.
Those tests never measured **you**. These two panels do. Nothing in them sends,
changes or closes an order.

## Decision aid

One row per Preview or Ready setup, showing only what the tests found changes a
breakout's result:

| Column | What it shows | Why |
|---|---|---|
| Cost of stop | (spread + commission) / stop distance | You pay it on every trade, win or lose. At 5% or less trades lost about half as much; above 10% every rule lost. |
| Session | London open (03-05 New York), New York open (08-10 NY), or other | Breaks at the two opens lost about -0.025R against -0.055R at other hours: tighter spreads, real liquidity. |
| News ahead | Next high-impact release for either currency, from the News monitor | A release can jump the stop, so the loss is no longer capped at 1R. Warns within 4 hours. For 30 minutes after a release it says "don't chase the spike": following the first 15-30 min move after US releases (NFP, CPI, PPI, PCE, retail sales, GDP, FOMC) lost about 0.12R a trade against the coin flip in 2020-24 and 2025-26. |
| Your window | Your own trading hours from the Entry timer | Your rule. |
| Flags | Which of the above are not clear | "all clear" is cheap, not a prediction. |
| Your record here | Your average R on signals you took with the same cost band or session, once there are 10 | Your own evidence. |

Buttons on Ready rows: **Taking it**, or **Skip: cost / news / chart** (more reasons on the journal rows).
They only write to the journal.

Settings: `modules.decision_aid` in `config/settings.json`. `commission_bp` is the
round-trip commission in basis points of price (0.7 = about $7 per lot on a raw
spread account; set `fx` to 0 on a spread-only account). `cost_good_pct` and
`cost_bad_pct` set the bands.

## Judgement journal

Every Ready signal (entry and stop from the indicator) is logged once, with the
facts the decision aid showed at that moment. From then on the dashboard follows
two paper trades on its live quotes:

* **Plan**: the indicator's side and stop, a 2R target, 72 hour limit, costs included.
* **Mirror**: the other side, same stop distance and exits. This is the coin flip.

Your MT5 trades are matched to signals automatically (same symbol, opened from 5
minutes before to 120 minutes after the signal):

* same side = **taken**, other side = **against**
* no trade after 120 minutes = **skipped** (the reason is the Skip button you pressed, if any)
* a trade with no signal = **your own idea** (type a reason in the form under the table)

Trades opened before the journal started are history and are not judged. A
breakout that re-fires within 60 minutes counts once.

### The report

| Question | Compares | Your judgement is adding value when |
|---|---|---|
| Indicator vs coin flip | Plan R against mirror R on all signals | (This is the indicator, not you.) |
| Your selection | Plan R of signals you took minus plan R of signals you skipped | Positive: you pick the better signals |
| Your exits | Your real R minus the plan R on the same trades | Positive: your management beats the fixed plan |
| Against the signal | Your real R when you traded the other way | Positive |
| Your own ideas | Your real R on trades with no signal | Positive |
| Why you skipped | Plan R of skipped signals, per reason | Negative: that reason saved you money |

Each line says **Too early** until both groups have 30 finished trades, then
only calls a difference when it is larger than two standard errors. With 30
trades a side that means a gap of about 0.7R; with 100, about 0.35R. Small
real differences need a few hundred trades, so keep pressing the buttons.

Real R comes from the Learning analyst, which needs a stop on each position when
it opens (it reads your first stop as 1R).

Files: `data/judgement_journal.json` (the journal) and
`data/skills/exports/judgement_journal.csv` (one row per signal and own trade,
for Excel or the `trade-performance-coach` skill). Settings: `modules.judgement`.

### Limits

* Paper trades only move while the dashboard runs. If it is closed and price gaps
  through a stop, that trade counts as -1R (the stop held).
* The plan is one fixed exit. If you manage trades very differently, read
  "Your exits" together with "Your selection".
