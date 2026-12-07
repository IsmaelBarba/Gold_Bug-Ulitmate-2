# Using Claude Trading Skills with this system

[tradermonty/claude-trading-skills](https://github.com/tradermonty/claude-trading-skills)
(MIT licence) gives Claude Code about 80 trading skills. Install them with
`scripts/install_trading_skills.sh` (or `.ps1`). That script runs:

```
git clone https://github.com/tradermonty/claude-trading-skills.git
cp -r claude-trading-skills/skills/* ~/.claude/skills/
```

Most of the skills target US stocks. The ones below fit an FX, gold and index
breakout system. The Python engine writes files these skills can read, and it
reads files the skills write. Each side works without the other.

| Need | Skill | How it connects |
|---|---|---|
| Economic calendar | `fxmacrodata-calendar`, `economic-calendar-fetcher` | Save the skill's JSON output into `data/skills/calendar/`. The News monitor merges it with the feed and blocks symbols during the blackout window. |
| News context | `market-news-analyst` | Ask Claude for a pre-session brief. Copy any event worth blocking into `data/news_manual.csv` (see `examples/`). |
| Position sizing | `position-sizer` | The Risk manager already sizes FX and CFDs from tick value. Use the skill for what-if questions. |
| Pre-trade checklist | `pre-trade-discipline-gate` | The Risk manager checks match its gate: plan, size, cooldown, regime. Use the skill to journal decisions you take by hand. |
| Loss limits | `drawdown-circuit-breaker` | The Budget manager applies the same daily, weekly and monthly limits and the streak cooldown, live from MT5 deals. |
| Exits | `exit-manager` | The Exit planner applies your BE-at-1R and trail-from-2R rule. Ask the skill to review exits that don't follow it. |
| Journal review | `trade-performance-coach`, `weekly-performance-digest`, `signal-postmortem` | The Learning analyst writes `data/skills/exports/trades.csv` and `trades.json` (with R multiples). Point the skill at them: "Run weekly-performance-digest on data/skills/exports/trades.csv". |
| Positioning of big traders | `cot-contrarian-detector` | Save its JSON into `data/skills/cot/`. The Trader tracker shows it next to the setups. |
| Backtesting | `backtest-expert`, `mt5-robot-tester` | The time machine scores the indicator's own Ready setups from recordings. For Strategy Tester runs of an EA built on these rules, use `mt5-robot-tester`. Use `backtest-expert` to check robustness. |

## gb-* skills: the 11 day-trader skills, adapted to MT5

`skills/gb-*` holds the 11 skills from day-trader-skill, rewritten for MT5. They
cover forex, gold and silver, crypto CFDs, and the NASDAQ, S&P 500 and Dow
index CFDs. They read GoldBug and your MT5 account through `gbsystem.cli`
instead of Yahoo, and the install scripts copy them into `~/.claude/skills`.

| Original (US stocks) | MT5 version | What changed |
|---|---|---|
| trader-scanner | gb-scanner | Reads GoldBug's Ready, Preview and Blocked setups instead of scanning stocks |
| trader-news | gb-news | Uses the economic calendar instead of stock headlines. USD news also blocks gold, crypto and the US indices |
| trader-entry | gb-entry | Times the M15 decision instead of the opening range, with a trading window per asset class (crypto runs 24/7) |
| trader-exit | gb-exit | Uses GoldBug's stop and 2R target, breakeven at 1R and an H2 trail, for long and short trades |
| trader-timemachine | gb-timemachine | Runs on MT5 M15 bars around the clock, and adds scoring of recorded setups and day replay |
| trader-budget | gb-budget | Sizes in lots from each symbol's tick value, with daily, weekly and monthly limits |
| trader-risk | gb-risk | Prints PASS or BLOCK per ticket, adds limits per asset class, and saves verdicts for gb-broker |
| trader-broker | gb-broker | Sends through the GB_Bridge EA instead of Alpaca. You approve each order, and your words are logged |
| trader-alerts | gb-alerts | Uses MT5 prices for any symbol, shown on the dashboard, with an optional webhook |
| trader-analyst | gb-analyst | Reviews your own MT5 journal instead of SEC earnings. FX, crypto and index CFDs have no company earnings |
| trader-pelosi | gb-traders | Follows signal providers and COT positioning instead of Congress stock trades |

To use a skill, ask Claude, or call it by name, for example `/gb-scanner` or
`/gb-timemachine`. Each skill runs `skills/gb-common/gb.py`, which finds this
folder through `gb_home.txt` (written by the installer) or the `GB_SYSTEM_DIR`
variable.

### Index and crypto symbols

Add the exact broker names, for example `US500.cash` or `BTCUSD`, to the
indicator input `InpSymbols`. Each symbol's asset class is detected from its
name (`gbsystem/contract.py`). Window, position and sizing limits per class are
in `config/settings.json` (`entry_timer.asset_classes`,
`risk.max_positions_per_class`).

## day-trader-skill (trader-timemachine and friends)

The install scripts also install the 11 `trader-*` skills from
[Jakeschincariol/day-trader-skill](https://github.com/Jakeschincariol/day-trader-skill)
(MIT). I read every script before adding them. They use only the Python
standard library. Their network calls go to Yahoo Finance, Stooq, SEC and the
House disclosures site. The only order-placing skill is `trader-broker`, and it
needs explicit approval for each order.

They are built for **US stocks in the New York session**. For example,
`trader-timemachine` only accepts stock tickers and 9:30 to 4:00 5-minute bars
from Yahoo, so it cannot read EURUSD or XAUUSD. Its Monte Carlo method is
ported into this system instead (`gbsystem/modules/replay_odds.py`). That port
runs on MT5 M15 bars around the clock, and the Time machine panel shows the
odds (target first, stop first, neither, average R, verdict) for every Ready
setup. GB_Bridge supplies the bars when the dashboard asks for them.

You can still use the trader-* skills directly for US stocks or ETFs (for
example QQQ or GLD).

## Suggested daily routine in Claude Code

1. Before the session: run `fxmacrodata-calendar` for the week, then save its output to `data/skills/calendar/`.
2. While trading: keep the dashboard open. Take Ready setups that the Risk manager approves.
3. Every Friday: run `weekly-performance-digest` on `data/skills/exports/trades.csv`, then `trade-performance-coach` on the same file.
