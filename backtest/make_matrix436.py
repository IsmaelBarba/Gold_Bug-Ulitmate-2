"""Generate GoldBug Breakout Matrix v4.36 from v4.35: the Opportunity view (Direction, Stage, Assessment per symbol).

Each timeframe gets one job: the H4 slot gives direction, the H1/16 slot is the box that compresses and breaks, all
slots together mark exhaustion. Stages (tested 2020-26, backtest/lab/m433/r7.py and r8.py, ideas 32-33):
  Compression  H1 box inside and narrow (width <= InpCompressionWidth x D1 ATR14). Next 24 h moves ~10% LESS than
               average (volatility clusters); its breakouts are a coin flip after costs.        -> Watch
  Breakout     H1 box broken, H4 not yet. Direction: coin flip.                                  -> Review
  Expansion    H1 and H4 broken the same way, not all slots. Drifts back a little.               -> Late
  Exhaustion   all slots broken (STRETCH). Drifts back.                                          -> Don't chase
  Range        anything else.                                                                    -> Skip
None of these is an entry signal. Boxes, sort, alerts and the link output are unchanged.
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


rep('//| v4.35: scanner + stretch warning (all-5 alignment = STRETCHED, don\'t chase)    |',
    '//| v4.35: scanner + stretch warning (all-5 alignment = STRETCHED, don\'t chase)    |\n'
    '//| v4.36: Opportunity view: Direction (H4), Stage (H1 box), Assessment per symbol |')
rep('//| GoldBug Breakout Matrix MT5 v4.35 - No CHF Link', '//| GoldBug Breakout Matrix MT5 v4.36 - No CHF Link')
rep('#property version   "4.35"', '#property version   "4.36"')
rep('"GOLDBUG BREAKOUT MATRIX MT5 v4.35 SCANNER"', '"GOLDBUG OPPORTUNITY MATRIX MT5 v4.36"')
rep('"GoldBug Breakout Matrix MT5 v4.35 - No CHF Link"', '"GoldBug Breakout Matrix MT5 v4.36 - No CHF Link"')

rep('input group "Matrix Display"\n',
    'input group "Opportunity view (v4.36)"\n'
    'input bool   InpShowOpportunity = true;   // Direction / Stage / Assessment columns (scanner labels, not entry signals)\n'
    'input int    InpDirectionSlot = 2;        // Slot that sets direction (default S2 = H4/12)\n'
    'input int    InpStageBoxSlot = 3;         // Slot whose box compresses and breaks (default S3 = H1/16)\n'
    'input double InpCompressionWidth = 0.52;  // Box narrower than this x D1 ATR(14) = Compression (narrowest quarter 2020-24)\n'
    'input int    InpOpportunityColumnWidth = 170;\n'
    'input bool   InpAlertCompressionBreak = false; // Alert when a Compression box breaks (a REVIEW, not an entry: coin flip in 2020-26 tests)\n\n'
    'input group "Matrix Display"\n')

# D1 ATR(14) per symbol in the cache
rep('   BoxState done[5];     // last completed candle, live-mode slots only (link CP/CTIME)\n',
    '   BoxState done[5];     // last completed candle, live-mode slots only (link CP/CTIME)\n'
    '   double   atrD1;       // v4.36: D1 ATR(14) of closed days, 0 if unavailable\n')
rep('      g_cache[i].symbol=g_symbols[i];\n',
    '      g_cache[i].symbol=g_symbols[i];\n'
    '      g_cache[i].atrD1=(InpShowOpportunity ? AtrD1(g_symbols[i]) : 0.0);\n')
rep('void RefreshCache()\n',
    '''double AtrD1(string sym)
{
   MqlRates d[];
   ArraySetAsSeries(d,true);
   if(CopyRates(sym,PERIOD_D1,1,15,d)<15) return 0.0;
   double sum=0.0;
   for(int k=0;k<14;k++)
      sum+=MathMax(d[k].high,d[k+1].close)-MathMin(d[k].low,d[k+1].close);
   return sum/14.0;
}

void RefreshCache()
''')

rep('void DeletePrefix()\n', '''// v4.36 stages: 0 Range, 1 Compression, 2 Breakout, 3 Expansion, 4 Exhaustion. dir: +1 bullish, -1 bearish, 0 mixed.
int OpportunityStage(string sym,bool allUp,bool allDn,int &dir)
{
   dir=0;
   int ds=MathMax(1,MathMin(5,InpDirectionSlot))-1;
   int bs=MathMax(1,MathMin(5,InpStageBoxSlot))-1;
   BoxState d,b;
   bool dok=(SlotEnabled(ds) && CachedBox(sym,ds,d));
   bool bok=(SlotEnabled(bs) && CachedBox(sym,bs,b));
   if(dok && d.pct>=50.0) dir=1;
   if(dok && d.pct<=-50.0) dir=-1;
   if(allUp || allDn) { dir=(allUp ? 1 : -1); return 4; }
   if(!bok) return 0;
   if(MathAbs(b.pct)>=99.0)
   {
      int bd=(b.pct>0 ? 1 : -1);
      bool htf=(dok && MathAbs(d.pct)>=99.0 && (d.pct>0 ? 1 : -1)==bd);
      dir=bd;
      return (htf ? 3 : 2);
   }
   int ci=CacheIndex(sym);
   double atr=(ci>=0 ? g_cache[ci].atrD1 : 0.0);
   if(atr>0.0 && (b.top-b.bottom)<=InpCompressionWidth*atr) return 1;
   return 0;
}

string StageName(int s)
{
   switch(s)
   {
      case 1:return "COMPRESSION";
      case 2:return "BREAKOUT";
      case 3:return "EXPANSION";
      case 4:return "EXHAUSTION";
   }
   return "RANGE";
}

string AssessName(int s)
{
   switch(s)
   {
      case 1:return "WATCH";        // quiet: smaller moves ahead, break is a coin flip
      case 2:return "REVIEW";       // fresh break, no direction edge: your call
      case 3:return "LATE";         // H1 and H4 broken: tends to drift back
      case 4:return "DON'T CHASE";  // all slots broken: stretched
   }
   return "SKIP";
}

color AssessColor(int s)
{
   switch(s)
   {
      case 1:return clrDeepSkyBlue;
      case 2:return clrLimeGreen;
      case 3:return clrOrange;
      case 4:return clrRed;
   }
   return clrDimGray;
}

string g_stgSym[];
int    g_stgPrev[];

// Alert once when a symbol goes from COMPRESSION to BREAKOUT/EXPANSION (uses the Matrix alert channels).
void CompressionBreakAlert(string sym,int stg,int dir)
{
   int k=-1;
   for(int i=0;i<ArraySize(g_stgSym);i++) if(g_stgSym[i]==sym) { k=i; break; }
   if(k<0) { k=ArraySize(g_stgSym); ArrayResize(g_stgSym,k+1); ArrayResize(g_stgPrev,k+1); g_stgSym[k]=sym; g_stgPrev[k]=stg; return; }
   int prev=g_stgPrev[k];
   g_stgPrev[k]=stg;
   if(!InpAlertCompressionBreak || prev!=1 || (stg!=2 && stg!=3)) return;
   string msg="GoldBug "+sym+" broke out of COMPRESSION "+(dir>0 ? "UP" : "DOWN")+": review only (coin flip in 2020-26 tests).";
   Print(msg);
   if(InpAlertPopup) Alert(msg);
   if(InpAlertPush) SendNotification(StringSubstr(msg,0,255));
}

'''+'void DeletePrefix()\n')

# layout
rep('   int width=rankW+InpSymbolColumnWidth+active*InpTimeframeColumnWidth+powerW+30;',
    '   int oppW=(InpShowOpportunity ? 3*InpOpportunityColumnWidth : 0);\n'
    '   int width=rankW+InpSymbolColumnWidth+active*InpTimeframeColumnWidth+powerW+oppW+30;')
rep('DeleteObj("ROW"+n); DeleteObj("R"+n); DeleteObj("S"+n); DeleteObj("P"+n);',
    'DeleteObj("ROW"+n); DeleteObj("R"+n); DeleteObj("S"+n); DeleteObj("P"+n); DeleteObj("OD"+n); DeleteObj("OS"+n); DeleteObj("OA"+n);')
rep('   if(InpShowPowerScore)\n      Label("HP",x,y,"POWER",clrWhite,InpFontSize);\n',
    '   if(InpShowPowerScore)\n   {\n      Label("HP",x,y,"POWER",clrWhite,InpFontSize);\n      x+=InpPowerColumnWidth;\n   }\n'
    '   if(InpShowOpportunity)\n   {\n'
    '      Label("HOD",x,y,"DIRECTION",clrWhite,InpFontSize);\n'
    '      Label("HOS",x+InpOpportunityColumnWidth,y,"STAGE",clrWhite,InpFontSize);\n'
    '      Label("HOA",x+2*InpOpportunityColumnWidth,y,"ASSESS",clrWhite,InpFontSize);\n   }\n')
rep('         Label("P"+IntegerToString(r),x,y,pt,(allUp||allDn ? clrWhite : pc),InpFontSize);\n      }\n',
    '         Label("P"+IntegerToString(r),x,y,pt,(allUp||allDn ? clrWhite : pc),InpFontSize);\n'
    '         x+=InpPowerColumnWidth;\n      }\n'
    '      if(InpShowOpportunity)\n      {\n'
    '         int odir=0;\n'
    '         int stg=OpportunityStage(sym,allUp,allDn,odir);\n'
    '         CompressionBreakAlert(sym,stg,odir);\n'
    '         string dtxt=(odir>0 ? "BULLISH" : (odir<0 ? "BEARISH" : "MIXED"));\n'
    '         color dcol=(odir>0 ? clrDeepSkyBlue : (odir<0 ? clrMagenta : clrSilver));\n'
    '         Label("OD"+IntegerToString(r),x,y,dtxt,(allUp||allDn ? clrWhite : dcol),InpFontSize);\n'
    '         Label("OS"+IntegerToString(r),x+InpOpportunityColumnWidth,y,StageName(stg),(allUp||allDn ? clrWhite : clrSilver),InpFontSize);\n'
    '         Label("OA"+IntegerToString(r),x+2*InpOpportunityColumnWidth,y,AssessName(stg),(allUp||allDn ? clrWhite : AssessColor(stg)),InpFontSize);\n'
    '      }\n')
open(dst, "w", encoding="utf-8").write(t)
print("ok", dst)
