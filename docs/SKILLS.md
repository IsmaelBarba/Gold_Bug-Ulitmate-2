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
