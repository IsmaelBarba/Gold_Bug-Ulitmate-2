"""Generate GoldBug Breakout Matrix v4.34 from v4.33: same signals and same bridge output, less work per refresh.

v4.33 recomputed every box up to six times per symbol per refresh (sorting, power, any-3, alignment alert twice,
cell, live marker) and redrew the whole matrix on every tick. v4.34 computes each box once per refresh into a cache
that all readers share, and redraws on ticks at most once a second (the timer still refreshes every InpRefreshSeconds).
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


rep('//| GoldBug Breakout Matrix MT5 v4.33 - No CHF Link                                |',
    '//| GoldBug Breakout Matrix MT5 v4.34 - No CHF Link                                |\n'
    '//| v4.34: each box computed once per refresh (shared cache), tick redraws at most 1/s |')
rep('#property version   "4.33"', '#property version   "4.34"')
rep('"GOLDBUG BREAKOUT MATRIX MT5 v4.33 LINK"', '"GOLDBUG BREAKOUT MATRIX MT5 v4.34 LINK"')
rep('"GoldBug Breakout Matrix MT5 v4.33 - No CHF Link"', '"GoldBug Breakout Matrix MT5 v4.34 - No CHF Link"')
# the wire format is unchanged, so readers that check BUILD keep working
rep('BOPut(root+"VER",1);BOPut(root+"BUILD",433);BOPut(root+"ROWS",rows);', 'BOPut(root+"VER",1);BOPut(root+"BUILD",433);BOPut(root+"ROWS",rows); // v4.34: wire format identical to 4.33, BUILD kept')

# ---- cache, placed right after CalculateBox
anchor = "void DeletePrefix()\n"
cache = r'''// v4.34: one computation per symbol and slot per refresh, shared by sorting, power, alerts, cells and the link.
struct SymCache
{
   string   symbol;
   bool     ok[5];
   BoxState box[5];      // the slot's own signal candle (closed or live, as set)
   bool     liveOk[5];
   BoxState live[5];     // live candle, closed-mode slots only (">L" marker)
   bool     doneOk[5];
   BoxState done[5];     // last completed candle, live-mode slots only (link CP/CTIME)
};
SymCache g_cache[];
ulong g_lastDraw=0;

void RefreshCache()
{
   int n=ArraySize(g_symbols);
   ArrayResize(g_cache,n);
   for(int i=0;i<n;i++)
   {
      g_cache[i].symbol=g_symbols[i];
      for(int slot=0;slot<5;slot++)
      {
         g_cache[i].ok[slot]=false; g_cache[i].liveOk[slot]=false; g_cache[i].doneOk[slot]=false;
         g_cache[i].box[slot].valid=false; g_cache[i].live[slot].valid=false; g_cache[i].done[slot].valid=false;
         if(!SlotEnabled(slot)) continue;
         ENUM_TIMEFRAMES tf=SlotTF(slot);
         int lb=SlotLookback(slot);
         int shift=SlotSignalShift(slot);
         g_cache[i].ok[slot]=CalculateBox(g_symbols[i],tf,shift,lb,g_cache[i].box[slot]);
         if(InpShowLiveMarker && shift==1)
            g_cache[i].liveOk[slot]=CalculateBox(g_symbols[i],tf,0,lb,g_cache[i].live[slot]);
         if(InpPublishSixLocksLink && shift==0)
            g_cache[i].doneOk[slot]=CalculateBox(g_symbols[i],tf,1,lb,g_cache[i].done[slot]);
      }
   }
}

int CacheIndex(string sym)
{
   for(int i=0;i<ArraySize(g_cache);i++)
      if(g_cache[i].symbol==sym)
         return i;
   return -1;
}

bool CachedBox(string sym,int slot,BoxState &s)
{
   int ci=CacheIndex(sym);
   if(ci<0 || !g_cache[ci].ok[slot]) { s.valid=false; return false; }
   s=g_cache[ci].box[slot];
   return true;
}

'''
rep(anchor, cache + anchor)

# ---- readers use the cache
rep('      if(!CalculateBox(sym,SlotTF(slot),SlotSignalShift(slot),SlotLookback(slot),s))\n         continue;',
    '      if(!CachedBox(sym,slot,s))\n         continue;')
rep('      if(!CalculateBox(sym,SlotTF(slot),SlotSignalShift(slot),SlotLookback(slot),b)) return -2;',
    '      if(!CachedBox(sym,slot,b)) return -2;')
rep('      if(!CalculateBox(sym,SlotTF(slot),SlotSignalShift(slot),SlotLookback(slot),b)) continue;',
    '      if(!CachedBox(sym,slot,b)) continue;')
rep('         bool ok=CalculateBox(sym,SlotTF(slot),SlotSignalShift(slot),SlotLookback(slot),confirmed);',
    '         int ci=CacheIndex(sym);\n'
    '         bool ok=CachedBox(sym,slot,confirmed);')
rep('               BoxState completed;\n               if(CalculateBox(sym,SlotTF(slot),1,SlotLookback(slot),completed) &&',
    '               BoxState completed;\n               bool cok=(ci>=0 && g_cache[ci].doneOk[slot]);\n'
    '               if(cok) completed=g_cache[ci].done[slot];\n               if(cok &&')
rep('            CalculateBox(sym,SlotTF(slot),0,SlotLookback(slot),live);',
    '            { if(ci>=0 && g_cache[ci].liveOk[slot]) live=g_cache[ci].live[slot]; }')

# ---- one refresh of the cache per drawing, and tick redraws at most once a second
rep('void DrawDashboard()\n{\n   BuildSortedList();',
    'void DrawDashboard()\n{\n   g_lastDraw=GetTickCount64();\n   RefreshCache();\n   BuildSortedList();')
rep('   DrawDashboard();\n\n   if(InpDrawChartBox)',
    '   if(g_lastDraw==0 || GetTickCount64()-g_lastDraw>=1000)\n      DrawDashboard(); // v4.34: the timer refreshes too\n\n   if(InpDrawChartBox)')
rep('   g_previousRows=0;\n   SetIndexBuffer', '   g_previousRows=0;\n   g_lastDraw=0;\n   ArrayResize(g_cache,0);\n   SetIndexBuffer')
open(dst, "w", encoding="utf-8").write(t)
print("ok", dst)
