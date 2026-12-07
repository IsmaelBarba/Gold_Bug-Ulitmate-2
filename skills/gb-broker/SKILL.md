---
name: gb-broker
description: >-
  Order Executor for MT5. Sends a risk-approved GoldBug order, a stop move or
  a close to MetaTrader 5 through the GB_Bridge EA, never without the user's
  explicit yes for that one order. Every order carries a stop; the EA caps the
  lot size and ignores stale commands. Works for forex, gold, crypto and index
  CFDs. Use when the user says "place the order", "buy it", "sell it",
  "execute", "send it", "close my position", "get me out", "flatten", or after
  /gb-risk passes.
---

# gb-broker

Adapted from `trader-broker` (day-trader-skill, MIT), which sends to Alpaca.
This one writes a command file that the GB_Bridge EA executes in MT5.

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB plan EURUSD                                          # show the ticket first
GB send EURUSD --confirm "<the user's exact words>"     # needs a PASS from /gb-risk today
GB close <ticket> --confirm "<the user's exact words>"
GB move-stop <ticket> <price> --confirm "<the user's exact words>"
```

## Steps
1. Run `GB plan SYMBOL` and show the ticket: symbol, BUY/SELL, lots, entry,
   stop, money at risk.
2. Ask: "Send BUY 0.29 GBPJPY with stop 191.515?" Wait for an explicit yes in
   the chat. Silence, "maybe" or a yes to something else is not a yes.
3. Run `send` with `--confirm` set to the user's words, word for word. Report
   the result line (FILLED with the ticket, or REJECTED and why).
4. Afterwards, /gb-exit manages the trade.

## Safety
- One yes, one order. Never batch orders under one approval.
- The tool refuses when: there is no PASS from today, the risk check now
  blocks, GB_Bridge has `InpAllowTrading=false` or Algo Trading is off, or no stop.
- Every send is logged with the user's words in `data/skills/orders_log.jsonl`.
- Test on a demo account first. Not financial advice.
