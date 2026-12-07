---
name: gb-traders
description: >-
  Trader Tracker for MT5 markets. Follows other successful traders' trades
  (signal providers, copy-trading or Myfxbook exports saved as CSV) and
  big-money positioning (COT for currencies, gold, Nasdaq, S&P, Dow and
  Bitcoin futures), and shows whether they agree with your Ready GoldBug
  setups. Use when the user says "what are other traders doing", "track this
  trader", "follow the smart money", "COT positioning", "does anyone agree
  with this trade", "add a trader".
---

# gb-traders

Adapted from `trader-pelosi` (day-trader-skill, MIT), which tracks Congress
members' stock trades. Those filings only cover US stocks. For forex, gold,
crypto and index CFDs, the useful "successful traders" are signal providers you
choose to follow and the COT report. The original `trader-pelosi` still works
for US stocks.

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB traders
```

## Adding a trader
Save their history as `data/traders/<name>.csv` with the columns
`time_utc,symbol,side,price,volume,result`. An example is in `examples/traders/`.
Exports from MQL5 Signals, Myfxbook or a copy-trading platform can be reshaped
to this.

## COT positioning
Run the `cot-contrarian-detector` skill and save its JSON into
`data/skills/cot/`. The panel shows it next to the setups.

## Steps
1. Run `GB traders`. Say how many tracked trades fall in the window, then the
   agree or disagree lines for each Ready setup.
2. Treat agreement as context, never as a reason to skip /gb-risk.
