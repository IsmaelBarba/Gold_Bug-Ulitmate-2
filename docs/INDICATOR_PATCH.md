# Indicator patch (v2.40 → trading-system export)

`GoldBug_Ultimate_2_v240_gbsys.mq5` is your v2.40 file with the export code
added. It is **one self-contained file**: the contents of `GBExport.mqh` are
pasted in where the `#include` used to be. An `#include <GBExport.mqh>` failed
to compile when the .mqh wasn't in `MQL5\Include`. `mql5/Include/GBExport.mqh`
stays in the repo as the readable source of that block.

The changes are as follows, with the include replaced by the pasted block:

```diff
+#include <GBExport.mqh> // just after the closing brace of void Snapshot()
 ...
-   DrawPlan();Snapshot();
+   DrawPlan();Snapshot();GBExportAll();   // in OnTimer
 ...
    IndicatorSetString(INDICATOR_SHORTNAME,...);
+   FolderCreate("gbsys",FILE_COMMON);     // in OnInit
```

`GBExport.mqh` adds two inputs (`InpExportEnabled`, `InpExportEverySec`). Every
couple of seconds it writes **all** scanner rows to
`%APPDATA%\MetaQuotes\Terminal\Common\Files\gbsys\snapshot.json`.

For each row it writes: the setup state, side, reason, trigger, entry, stop and
trail-start price, the Time Lock directions and opportunities, the Matrix %,
the colour code, and the bid and ask. It also writes the R and trading-window
settings, so the Python side follows your indicator inputs.

## Time Machine journal and Strategy Tester (added for GB_TimeMachine)

* `GBJournalSetup(i,state);` is called in OnTimer right after
  `EvaluateSetup(i,now);`. It appends each new Ready setup (every scanner
  symbol) to `Common\Files\gbsys\timemachine\journal.csv`. Input:
  `InpJournalReady`.
* In the Strategy Tester, `OnCalculate` calls `OnTimer()` every
  `InpRefreshSeconds` of simulated time, a failed `EventSetTimer` no longer
  stops the indicator, and the quote check does not need a terminal connection.
  Live behaviour is unchanged.

See [TIME_MACHINE.md](TIME_MACHINE.md).

## If you change the dashboard indicator

* Apply the same three lines to the new version. If a field was renamed (for
  example `SetupRows`), fix it in `GBExport.mqh`.
* If the new indicator is very different, write it out in the same JSON shape
  (`gb.snapshot/1`), or add a new adapter in `gbsystem/adapters/`. The modules
  and the dashboard do not change either way.

## Why not iCustom?

The indicator's 43 buffers describe only the **chart symbol**, and each copy
scans the whole symbol list. Reading 23 symbols that way would run 23 full
scanners. `contract.BUFFERS` still maps those buffers, if you ever want a
chart-only fallback.
