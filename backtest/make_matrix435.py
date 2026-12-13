"""Generate GoldBug Breakout Matrix v4.35 from v4.34: the Matrix as a scanner with a stretch warning.

Research (backtest/lab/IDEAS_LOG.md, ideas 19-30): no Matrix entry beats a coin flip after costs, and the all-5
alignment is the worst moment to enter (-0.10R 2020-24, -0.13R 2025-26) because price tends to drift back over
3-5 days. With InpStretchWarning on (default), the all-5 alert says STRETCHED, don't chase, and the Power cell of
a fully aligned row shows STRETCH. Off = v4.34 behaviour. Boxes, sorting and the link output are unchanged.
"""
import sys
src, dst = sys.argv[1], sys.argv[2]
t = open(src, encoding="utf-8").read()


def rep(old, new, count=1):
    global t
    n = t.count(old)
    if n != count:
        raise SystemExit(f"expected {count} x {old[:60]!r}, found {n}")
    t = t.replace(old, new)


rep('//| GoldBug Breakout Matrix MT5 v4.34 - No CHF Link                                |',
    '//| GoldBug Breakout Matrix MT5 v4.35 - No CHF Link                                |\n'
    '//| v4.35: scanner + stretch warning (all-5 alignment = STRETCHED, don\'t chase)    |')
rep('#property version   "4.34"', '#property version   "4.35"')
rep('"GOLDBUG BREAKOUT MATRIX MT5 v4.34 LINK"', '"GOLDBUG BREAKOUT MATRIX MT5 v4.35 SCANNER"')
rep('"GoldBug Breakout Matrix MT5 v4.34 - No CHF Link"', '"GoldBug Breakout Matrix MT5 v4.35 - No CHF Link"')
rep('input int InpAlertRepeatCooldownSeconds = 60; // Per symbol; requires loss and recovery of alignment',
    'input int InpAlertRepeatCooldownSeconds = 60; // Per symbol; requires loss and recovery of alignment\n'
    'input bool InpStretchWarning = true; // v4.35: all slots at +/-100% = STRETCHED, don\'t chase (2020-26 tests: worst entry moment). Off = v4.34 wording')
rep('      string message="GoldBug "+sym+(d>0 ? " ALL >= +100%" : " ALL <= -100%")+details;',
    '      string message="GoldBug "+sym+(d>0 ? " ALL >= +100%" : " ALL <= -100%")+details;\n'
    '      if(InpStretchWarning)\n'
    '         message="GoldBug "+sym+(d>0 ? " STRETCHED UP" : " STRETCHED DOWN")+" (all slots at +/-100%): don\'t chase."+details;')
rep('"Auto-sort: BREAKOUT POWER (direction neutral)   Symbols="+IntegerToString(rows)',
    '"Auto-sort: BREAKOUT POWER (direction neutral)   Symbols="+IntegerToString(rows)+'
    '(InpStretchWarning ? "   STRETCH = all slots broken: don\'t chase" : "")')
rep('         string pt=StringFormat("%0.1f",pwr);',
    '         string pt=StringFormat("%0.1f",pwr);\n'
    '         if(InpStretchWarning && (allUp || allDn)) pt="STRETCH";')
open(dst, "w", encoding="utf-8").write(t)
print("ok", dst)
