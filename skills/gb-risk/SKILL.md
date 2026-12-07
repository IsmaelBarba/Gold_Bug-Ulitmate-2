---
name: gb-risk
description: >-
  Risk Manager for MT5. Checks every GoldBug ticket against your limits and
  prints PASS or BLOCK with the reason: budget open, trading window for the
  asset class, news blackout, spread vs stop, total open risk, max positions
  (overall and per class: crypto, indices), same-currency exposure, one trade
  per side per symbol. Records verdicts so /gb-broker only sends what passed.
  Use when the user says "check my order", "is this safe", "risk check", "can
  I take this trade", "how much risk is open", or before /gb-broker, always.
---

# gb-risk

Adapted from `trader-risk` (day-trader-skill, MIT).

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB risk --record      # PASS/BLOCK for every Ready ticket, saved for gb-broker
```

## Steps
1. Run `GB risk --record`. For each ticket say PASS, or BLOCK and every reason
   exactly as printed ("OK" in the Checks column means PASS).
2. Report the open risk against the cap, and the positions count.
3. PASS: hand off to /gb-broker. BLOCK: stop there, and don't suggest ways
   around the limit.

## Rules
- Verdicts last for the UTC day and are tied to the exact ticket. A changed
  setup is a new ticket and needs a new check.
- Closing a trade is never blocked.
