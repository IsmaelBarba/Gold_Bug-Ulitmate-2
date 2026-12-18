//+------------------------------------------------------------------+
//| GoldBug Breakout Matrix MT4 v4.38 - No CHF                                     |
//| MQL4 port of the MT5 v4.38 Matrix: same boxes, ranks, power, alerts, display   |
//| v4.35: scanner + stretch warning (all-5 alignment = STRETCHED, don't chase)    |
//| v4.36: Opportunity view: Direction (H4), Stage (H1 box), Assessment per symbol |
//| v4.38: clean compact display in the GoldBug Ultimate 2 dash style (display only) |
//| v4.34: each box computed once per refresh (shared cache), tick redraws at most 1/s |
//| Multi-symbol / configurable 5-slot breakout dashboard            |
//| Independent TF/lookback/signal mode per slot + auto power sort   |
//+------------------------------------------------------------------+
#property copyright "Ismael Barba / OpenAI adaptation"
#property version   "4.38"
#property strict
#property indicator_chart_window
#property indicator_buffers 8

enum ENUM_SIGNAL_MODE
{
   SIGNAL_LIVE_CANDLE=0,
   SIGNAL_CLOSED_CANDLE=1
};

enum ENUM_GOLDBUG_SORT_MODE
{
   GB_SORT_NONE=0,
   GB_SORT_BREAKOUT_POWER=1
};

input string Group1 = "===== Breakout Engine =====";
input bool InpExcludeSignalBarFromBox = true;

input string Group2 = "===== Slot 1 (MT4: use M1,M5,M15,M30,H1,H4,D1,W1,MN1 only) =====";
input bool            InpSlot1Enabled  = true;
input ENUM_TIMEFRAMES InpSlot1TF       = PERIOD_D1;
input int             InpSlot1Lookback = 6;
input ENUM_SIGNAL_MODE InpSlot1Mode    = SIGNAL_LIVE_CANDLE;

input string Group3 = "===== Slot 2 =====";
input bool            InpSlot2Enabled  = true;
input ENUM_TIMEFRAMES InpSlot2TF       = PERIOD_H4;
input int             InpSlot2Lookback = 12;
input ENUM_SIGNAL_MODE InpSlot2Mode    = SIGNAL_CLOSED_CANDLE;

input string Group4 = "===== Slot 3 =====";
input bool            InpSlot3Enabled  = true;
input ENUM_TIMEFRAMES InpSlot3TF       = PERIOD_H1;
input int             InpSlot3Lookback = 16;
input ENUM_SIGNAL_MODE InpSlot3Mode    = SIGNAL_CLOSED_CANDLE;

input string Group5 = "===== Slot 4 =====";
input bool            InpSlot4Enabled  = true;
input ENUM_TIMEFRAMES InpSlot4TF       = PERIOD_H1;
input int             InpSlot4Lookback = 8;
input ENUM_SIGNAL_MODE InpSlot4Mode    = SIGNAL_CLOSED_CANDLE;

input string Group6 = "===== Slot 5 =====";
input bool            InpSlot5Enabled  = true;
input ENUM_TIMEFRAMES InpSlot5TF       = PERIOD_M15;
input int             InpSlot5Lookback = 16;
input ENUM_SIGNAL_MODE InpSlot5Mode    = SIGNAL_CLOSED_CANDLE;

input string Group7 = "===== Symbols =====";
input bool   InpUseMarketWatchSymbols = true;
input bool   InpForexOnlyFromMarketWatch = false;
input string InpCustomSymbols = "NAS100,SPX500,XAUUSD,USEquities";
input bool   InpIncludeCurrentChartSymbol = true;
input int    InpMaxSymbols = 80;
input string InpExcludedSymbols = ""; // Comma-separated names or wildcard patterns, e.g. EURUSD*,*JPY*

input string Group8 = "===== Alignment Alerts =====";
input bool InpAlertsEnabled = true;
input bool InpAlertPopup = true;
input bool InpAlertPush = false; // Phone MT5 app; configure Tools > Options > Notifications
input bool InpAlertEmail = false; // Configure Tools > Options > Email
input bool InpAlertOnInitialAlignment = false;
input int InpAlertRepeatCooldownSeconds = 60; // Per symbol; requires loss and recovery of alignment
input bool InpStretchWarning = true; // v4.35: all slots at +/-100% = STRETCHED, don't chase (2020-26 tests: worst entry moment). Off = v4.34 wording

input string Group9 = "===== Any Three Slots At +/-99 Percent =====";
input bool InpHighlightFirstThree = true; // Legacy name: now highlights ANY 3+ qualifying slots
input color InpFirstThreeUpBackground = C'0,55,110';
input color InpFirstThreeDownBackground = C'100,0,100';
input color InpFirstThreeTextColor = clrWhite;

input string Group10 = "===== Sorting / Ranking =====";
input ENUM_GOLDBUG_SORT_MODE InpSortMode = GB_SORT_BREAKOUT_POWER;
input bool InpShowPowerScore = true;
input bool InpShowPowerRank = true;

input string Group11 = "===== Opportunity view (v4.36) =====";
input bool   InpShowOpportunity = true;   // Direction / Stage / Assessment columns (scanner labels, not entry signals)
input int    InpDirectionSlot = 2;        // Slot that sets direction (default S2 = H4/12)
input int    InpStageBoxSlot = 3;         // Slot whose box compresses and breaks (default S3 = H1/16)
input double InpCompressionWidth = 0.52;  // Box narrower than this x D1 ATR(14) = Compression (narrowest quarter 2020-24)
input int    InpOpportunityColumnWidth = 0;  // Stage and Assess column width in px (0 = auto from font size)
input bool   InpAlertCompressionBreak = false; // Alert when a Compression box breaks (a REVIEW, not an entry: coin flip in 2020-26 tests)

input string Group12 = "===== Matrix Display =====";
input ENUM_BASE_CORNER InpCorner = CORNER_LEFT_UPPER;
input int InpX = 10;
input int InpY = 20;
input int InpFontSize = 10;              // v4.38: every width and the row height scale with this
input string InpFont = "Consolas";       // Monospace keeps the B% and state columns lined up
input int InpRankColumnWidth = 0;        // Widths in px; 0 = auto from font size
input int InpSymbolColumnWidth = 0;
input int InpTimeframeColumnWidth = 0;
input int InpPowerColumnWidth = 0;
input int InpRowHeight = 0;
input bool InpShowBPercent = true;
input bool InpShowRankNumber = false;
input bool InpShowStateText = true;
input bool InpShowLiveMarker = true;
input bool InpCompactStateText = true;
input bool InpShowLegend = true;         // One-line key under the matrix
input color InpBackgroundColor = C'18,23,31';
input color InpCellColor = C'25,32,43';
input color InpCellUpColor = C'24,43,58';
input color InpCellDownColor = C'49,26,47';
input bool  InpHighlightFullAlignment = true;
input color InpAllBreakoutUpBackground = C'137,207,240';   // Full alignment up: edge bar + symbol chip
input color InpAllBreakoutDownBackground = clrMagenta;     // Full alignment down: edge bar + symbol chip
input color InpAlignedSymbolTextColor = clrBlack;

input string Group13 = "===== Six Locks raw data link =====";
input bool InpPublishSixLocksLink=false; // MT4: off by default, no MT4 dashboard reads the GBSL_ globals yet

input string Group14 = "===== Refresh =====";
input int InpRefreshSeconds = 2;

input string Group15 = "===== Chart Box =====";
input bool InpDrawChartBox = false;
input ENUM_TIMEFRAMES InpBoxTimeframe = PERIOD_H1;
input int InpBoxLookback = 16;
input ENUM_SIGNAL_MODE InpBoxSignalMode = SIGNAL_CLOSED_CANDLE;
input int InpProjectionBars = 10;

// Public buffers for current chart symbol/timeframe.
double BufRank[],BufPct[],BufTop[],BufBottom[],BufAvgHigh[],BufAvgLow[],BufTrendHigh[],BufTrendLow[];
string PREFIX="GBM4_";
string g_symbols[];
string g_sorted[];
double g_scores[];
string g_exclusions[];
int g_previousRows=0;
struct AlertState
{
   string symbol;
   bool initialized;
   int direction;
   int pending;
   ulong lastSent;
};
AlertState g_alertStates[];
ulong g_lastDispatch=0;
bool g_hasDispatched=false;

struct BoxState
{
   bool valid;
   int rank;
   double pct;
   double close_price;
   double top;
   double bottom;
   double avgHigh;
   double avgLow;
   double trendHigh;
   double trendLow;
   datetime signal_time;
};

// MQL4: there is no GetTickCount64; GetMicrosecondCount is 64-bit and does not wrap.
ulong NowMs(){ return GetMicrosecondCount()/1000; }

// MQL4: StringTrimLeft/Right return the trimmed copy (MQL5 trims in place).
string Trim(string s)
{
   return StringTrimLeft(StringTrimRight(s));
}

string TfName(ENUM_TIMEFRAMES tf)
{
   string n=EnumToString(tf);
   StringReplace(n,"PERIOD_","");
   return n;
}

string ModeName(ENUM_SIGNAL_MODE m)
{
   return (m==SIGNAL_CLOSED_CANDLE ? "CLOSED" : "LIVE");
}

bool SlotEnabled(int slot)
{
   switch(slot)
   {
      case 0:return InpSlot1Enabled;
      case 1:return InpSlot2Enabled;
      case 2:return InpSlot3Enabled;
      case 3:return InpSlot4Enabled;
      case 4:return InpSlot5Enabled;
   }
   return false;
}

ENUM_TIMEFRAMES SlotTF(int slot)
{
   switch(slot)
   {
      case 0:return InpSlot1TF;
      case 1:return InpSlot2TF;
      case 2:return InpSlot3TF;
      case 3:return InpSlot4TF;
      case 4:return InpSlot5TF;
   }
   return PERIOD_CURRENT;
}

int SlotLookback(int slot)
{
   int v=16;
   switch(slot)
   {
      case 0:v=InpSlot1Lookback;break;
      case 1:v=InpSlot2Lookback;break;
      case 2:v=InpSlot3Lookback;break;
      case 3:v=InpSlot4Lookback;break;
      case 4:v=InpSlot5Lookback;break;
   }
   return MathMax(2,v);
}

ENUM_SIGNAL_MODE SlotMode(int slot)
{
   switch(slot)
   {
      case 0:return InpSlot1Mode;
      case 1:return InpSlot2Mode;
      case 2:return InpSlot3Mode;
      case 3:return InpSlot4Mode;
      case 4:return InpSlot5Mode;
   }
   return SIGNAL_CLOSED_CANDLE;
}

int SlotSignalShift(int slot)
{
   return (SlotMode(slot)==SIGNAL_CLOSED_CANDLE ? 1 : 0);
}

string RankText(int r)
{
   if(InpCompactStateText)
   {
      switch(r)
      {
         case 6:return "BO UP";
         case 5:return "BREAK UP";
         case 4:return "TREND UP";
         case 3:return "RANGE";
         case 2:return "TREND DN";
         case 1:return "BREAK DN";
         case 0:return "BO DN";
      }
   }
   switch(r)
   {
      case 6:return "BREAKOUT UP";
      case 5:return "BREAKING UP";
      case 4:return "TRENDING UP";
      case 3:return "RANGE";
      case 2:return "TRENDING DN";
      case 1:return "BREAKING DN";
      case 0:return "BREAKOUT DN";
   }
   return "N/A";
}

color RankColor(int r)
{
   switch(r)
   {
      case 6:return clrDeepSkyBlue;
      case 5:return clrLimeGreen;
      case 4:return clrGold;
      case 3:return clrSilver;
      case 2:return clrGold;
      case 1:return clrOrangeRed;
      case 0:return clrRed;
   }
   return clrSilver;
}

int DetermineRank(double c,const BoxState &s)
{
   if(c>=s.top)       return 6;
   if(c>=s.trendHigh) return 5;
   if(c>=s.avgHigh)   return 4;
   if(c>s.avgLow)     return 3;
   if(c>s.trendLow)   return 2;
   if(c>s.bottom)     return 1;
   return 0;
}

bool CalculateBox(string symbol,ENUM_TIMEFRAMES tf,int signalShift,int lookback,BoxState &s)
{
   s.valid=false;s.signal_time=0;
   lookback=MathMax(2,lookback);

   int rangeStart=signalShift+(InpExcludeSignalBarFromBox ? 1 : 0);
   int need=rangeStart+lookback+2;

   // MQL4: series access by shift; iBars is 0 while the terminal is still loading that history.
   if(iBars(symbol,tf)<need || iTime(symbol,tf,rangeStart+lookback-1)<=0)
      return false;

   s.top=-DBL_MAX;
   s.bottom=DBL_MAX;
   double sumHigh=0.0;
   double sumLow=0.0;

   for(int i=rangeStart;i<rangeStart+lookback;i++)
   {
      double hi=iHigh(symbol,tf,i);
      double lo=iLow(symbol,tf,i);
      s.top=MathMax(s.top,hi);
      s.bottom=MathMin(s.bottom,lo);
      sumHigh+=hi;
      sumLow+=lo;
   }

   s.avgHigh=sumHigh/lookback;
   s.avgLow=sumLow/lookback;
   s.trendHigh=(s.top+s.avgHigh)/2.0;
   s.trendLow=(s.bottom+s.avgLow)/2.0;
   s.close_price=iClose(symbol,tf,signalShift);
   s.signal_time=iTime(symbol,tf,signalShift);
   if(s.signal_time<=0)
      return false;

   double half=(s.top-s.bottom)/2.0;
   if(half<=0.0)
      return false;

   s.pct=100.0*(s.close_price-(s.top+s.bottom)/2.0)/half;
   s.rank=DetermineRank(s.close_price,s);
   s.valid=true;
   return true;
}

// v4.34: one computation per symbol and slot per refresh, shared by sorting, power, alerts, cells and the link.
struct SymCache
{
   string   symbol;
   bool     ok[5];
   BoxState box[5];      // the slot's own signal candle (closed or live, as set)
   bool     liveOk[5];
   BoxState live[5];     // live candle, closed-mode slots only (">L" marker)
   bool     doneOk[5];
   BoxState done[5];     // last completed candle, live-mode slots only (link CP/CTIME)
   double   atrD1;       // v4.36: D1 ATR(14) of closed days, 0 if unavailable
};
SymCache g_cache[];
ulong g_lastDraw=0;

double AtrD1(string sym)
{
   // Same 14 closed days as MT5 (shift 1..14, previous close from shift 2..15).
   if(iBars(sym,PERIOD_D1)<17 || iTime(sym,PERIOD_D1,15)<=0) return 0.0;
   double sum=0.0;
   for(int k=1;k<=14;k++)
   {
      double pc=iClose(sym,PERIOD_D1,k+1);
      sum+=MathMax(iHigh(sym,PERIOD_D1,k),pc)-MathMin(iLow(sym,PERIOD_D1,k),pc);
   }
   return sum/14.0;
}

void RefreshCache()
{
   int n=ArraySize(g_symbols);
   ArrayResize(g_cache,n);
   for(int i=0;i<n;i++)
   {
      g_cache[i].symbol=g_symbols[i];
      g_cache[i].atrD1=(InpShowOpportunity ? AtrD1(g_symbols[i]) : 0.0);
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

// v4.36 stages: 0 Range, 1 Compression, 2 Breakout, 3 Expansion, 4 Exhaustion. dir: +1 bullish, -1 bearish, 0 mixed.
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

void DeletePrefix()
{
   for(int i=ObjectsTotal(0)-1;i>=0;i--)
   {
      string n=ObjectName(0,i);
      if(StringFind(n,PREFIX)==0)
         ObjectDelete(0,n);
   }
}

// v4.38: signature cache, so an unchanged object is not touched again (keeps the 1/s redraw light).
#define UI_HASH 16384
string g_uiName[UI_HASH];
string g_uiSig[UI_HASH];
ulong  g_uiResetAt=0;
int    g_px=0,g_py=0;   // panel origin (top-left, chart pixels)

void UiResetCache()
{
   for(int i=0;i<UI_HASH;i++){ g_uiName[i]=""; g_uiSig[i]=""; }
   g_uiResetAt=NowMs();
}

int UiSlot(string n)
{
   uint h=7;
   int len=StringLen(n);
   for(int i=0;i<len;i++) h=(h^(uint)StringGetCharacter(n,i))*16777619;
   int k=(int)(h%UI_HASH);
   for(int p=0;p<UI_HASH;p++)
   {
      if(g_uiName[k]==n || g_uiName[k]=="") return k;
      k=(k+1)%UI_HASH;
   }
   return -1;
}

bool UiSame(string n,string sig)
{
   int k=UiSlot(n);
   if(k<0) return false;
   if(g_uiName[k]==n && g_uiSig[k]==sig) return true;
   g_uiName[k]=n; g_uiSig[k]=sig;
   return false;
}

void UiForget(string n)
{
   int k=UiSlot(n);
   if(k>=0 && g_uiName[k]==n) g_uiSig[k]="";
}

// Font points grow with Windows display scaling, pixel distances do not: scale the layout the same way.
int Px(double v)
{
   double dpi=(double)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
   if(dpi<=0) dpi=96.0;
   return (int)MathRound(v*InpFontSize/10.0*dpi/96.0);
}
int AutoW(int inp,int base){ return (inp>0 ? inp : Px(base)); }

void DeleteObj(string id)
{
   string n=PREFIX+id;
   UiForget(n);
   if(ObjectFind(0,n)>=0)
      ObjectDelete(0,n);
}

// x,y are panel coordinates; anchor ANCHOR_LEFT = y is the text's vertical centre.
void Label(string id,int x,int y,string txt,color c,int size=0,ENUM_ANCHOR_POINT anchor=ANCHOR_LEFT)
{
   string n=PREFIX+id;
   if(txt=="") txt=" ";
   int fs=(size>0 ? size : InpFontSize);
   string sig=StringFormat("%d|%d|%d|%d|%d|%s",g_px+x,g_py+y,(int)c,fs,(int)anchor,txt);
   if(UiSame(n,sig)) return;
   if(ObjectFind(0,n)<0)
   {
      ObjectCreate(0,n,OBJ_LABEL,0,0,0);
      ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,n,OBJPROP_BACK,false);
      ObjectSetString(0,n,OBJPROP_FONT,InpFont);
   }
   ObjectSetInteger(0,n,OBJPROP_ANCHOR,anchor);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,g_px+x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE,g_py+y);
   ObjectSetInteger(0,n,OBJPROP_COLOR,c);
   ObjectSetInteger(0,n,OBJPROP_FONTSIZE,fs);
   ObjectSetString(0,n,OBJPROP_TEXT,txt);
}

void Rect(string id,int x,int y,int w,int h,color bg,color border=clrNONE)
{
   string n=PREFIX+id;
   if(border==clrNONE) border=bg;
   string sig=StringFormat("%d|%d|%d|%d|%d|%d",g_px+x,g_py+y,w,h,(int)bg,(int)border);
   if(UiSame(n,sig)) return;
   if(ObjectFind(0,n)<0)
   {
      ObjectCreate(0,n,OBJ_RECTANGLE_LABEL,0,0,0);
      ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,n,OBJPROP_BORDER_TYPE,BORDER_FLAT);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,n,OBJPROP_BACK,false); // v4.38: in front of the candles
   }
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,g_px+x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE,g_py+y);
   ObjectSetInteger(0,n,OBJPROP_XSIZE,MathMax(1,w));
   ObjectSetInteger(0,n,OBJPROP_YSIZE,MathMax(1,h));
   ObjectSetInteger(0,n,OBJPROP_BGCOLOR,bg);
   ObjectSetInteger(0,n,OBJPROP_COLOR,border);
}

// Panel origin for any corner (objects themselves always use the upper-left corner).
void PlacePanel(int width,int height)
{
   int cw=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS,0);
   int ch=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS,0);
   bool right=(InpCorner==CORNER_RIGHT_UPPER || InpCorner==CORNER_RIGHT_LOWER);
   bool lower=(InpCorner==CORNER_LEFT_LOWER || InpCorner==CORNER_RIGHT_LOWER);
   g_px=(right ? MathMax(0,cw-width-InpX) : InpX);
   g_py=(lower ? MathMax(0,ch-height-InpY) : InpY);
}

color AssessFill(int s)
{
   switch(s)
   {
      case 1:return C'20,45,70';
      case 2:return C'22,78,52';
      case 3:return C'69,38,23';
      case 4:return C'86,30,36';
   }
   return clrNONE;
}

color AssessInk(int s)
{
   switch(s)
   {
      case 1:return C'135,206,250';
      case 2:return C'170,235,195';
      case 3:return clrOrange;
      case 4:return C'255,170,170';
   }
   return C'90,96,110';
}

bool IsLikelyForex(string s)
{
   string bases[8]={"USD","EUR","GBP","JPY","CHF","CAD","AUD","NZD"};
   int hits=0;
   for(int i=0;i<8;i++)
      if(StringFind(s,bases[i])>=0)
         hits++;
   return (hits>=2);
}

bool HasSymbol(string s)
{
   for(int i=0;i<ArraySize(g_symbols);i++)
      if(g_symbols[i]==s)
         return true;
   return false;
}

// Case-insensitive glob matching. '*' matches any sequence, '?' one character.
bool MatchesPattern(string value,string pattern)
{
   StringToUpper(value);
   StringToUpper(pattern);
   int v=0,p=0,star=-1,retry=0;
   while(v<StringLen(value))
   {
      if(p<StringLen(pattern) && (StringGetCharacter(pattern,p)=='?' ||
         StringGetCharacter(pattern,p)==StringGetCharacter(value,v))) { v++; p++; }
      else if(p<StringLen(pattern) && StringGetCharacter(pattern,p)=='*') { star=p++; retry=v; }
      else if(star>=0) { p=star+1; v=++retry; }
      else return false;
   }
   while(p<StringLen(pattern) && StringGetCharacter(pattern,p)=='*') p++;
   return p==StringLen(pattern);
}

bool IsExcluded(string symbol)
{
   // This edition always excludes CHF symbols, including broker prefixes/suffixes.
   if(MatchesPattern(symbol,"*CHF*")) return true;
   for(int i=0;i<ArraySize(g_exclusions);i++)
      if(g_exclusions[i]!="" && MatchesPattern(symbol,g_exclusions[i])) return true;
   return false;
}

void AddSymbol(string s)
{
   s=Trim(s);
   if(s=="" || IsExcluded(s) || HasSymbol(s) || ArraySize(g_symbols)>=InpMaxSymbols)
      return;
   if(!SymbolSelect(s,true))
      return;

   int n=ArraySize(g_symbols);
   ArrayResize(g_symbols,n+1);
   g_symbols[n]=s;
}

void BuildSymbolList()
{
   ArrayResize(g_symbols,0);
   StringSplit(InpExcludedSymbols,',',g_exclusions);
   for(int i=0;i<ArraySize(g_exclusions);i++) g_exclusions[i]=Trim(g_exclusions[i]);

   if(InpIncludeCurrentChartSymbol)
      AddSymbol(_Symbol);

   if(InpUseMarketWatchSymbols)
   {
      int total=SymbolsTotal(true);
      for(int i=0;i<total && ArraySize(g_symbols)<InpMaxSymbols;i++)
      {
         string s=SymbolName(i,true);
         if(InpForexOnlyFromMarketWatch && !IsLikelyForex(s))
            continue;
         AddSymbol(s);
      }
   }

   string parts[];
   int n=StringSplit(InpCustomSymbols,',',parts);
   for(int i=0;i<n;i++)
      AddSymbol(parts[i]);
}

string CellText(const BoxState &c,const BoxState &live)
{
   string t="";
   if(InpShowRankNumber)
      t+=IntegerToString(c.rank)+" ";
   if(InpShowBPercent)
      t+=StringFormat("%+0.0f%% ",c.pct);
   if(InpShowStateText)
      t+=RankText(c.rank);
   if(InpShowLiveMarker && live.valid && live.rank!=c.rank)
      t+=StringFormat("  >L%d",live.rank);
   return t;
}

// Breakout Power is direction-neutral. Rank 6 and Rank 0 are both strong.
// Score components (0..100):
//   50 points: average distance from RANGE, discounted when directions conflict
//   20 points: directional coherence across enabled slots
//   10 points: extension beyond +/-100 B% (capped)
//   20 points: all enabled slots are full breakouts in the same direction
// This score is for sorting/scan priority only; it is not a trade signal.
double ComputePower(string sym,bool &allUp,bool &allDn,int &used)
{
   used=0;
   int upBreakouts=0;
   int downBreakouts=0;
   double strengthSum=0.0;
   double signedSum=0.0;
   double absSignedSum=0.0;
   double extensionSum=0.0;

   for(int slot=0;slot<5;slot++)
   {
      if(!SlotEnabled(slot))
         continue;

      BoxState s;
      if(!CachedBox(sym,slot,s))
         continue;

      used++;
      int d=s.rank-3;
      double ad=(double)MathAbs(d);
      strengthSum+=ad/3.0;
      signedSum+=(double)d;
      absSignedSum+=ad;

      if(s.rank==6) upBreakouts++;
      if(s.rank==0) downBreakouts++;

      double ext=(MathAbs(s.pct)-100.0)/100.0;
      if(ext<0.0) ext=0.0;
      if(ext>1.0) ext=1.0;
      extensionSum+=ext;
   }

   int active=0;
   for(int slot=0;slot<5;slot++)
      if(SlotEnabled(slot))
         active++;

   allUp=(active>0 && used==active && upBreakouts==active);
   allDn=(active>0 && used==active && downBreakouts==active);

   if(used<=0)
      return 0.0;

   double avgStrength=strengthSum/(double)used;
   double coherence=(absSignedSum>0.0 ? MathAbs(signedSum)/absSignedSum : 0.0);
   double avgExtension=extensionSum/(double)used;

   double score=0.0;
   score+=50.0*avgStrength*(0.25+0.75*coherence);
   score+=20.0*coherence;
   score+=10.0*avgExtension;
   if(allUp || allDn)
      score+=20.0;

   if(score<0.0) score=0.0;
   if(score>100.0) score=100.0;
   return score;
}

void BuildSortedList()
{
   int n=ArraySize(g_symbols);
   ArrayResize(g_sorted,n);
   ArrayResize(g_scores,n);

   for(int i=0;i<n;i++)
   {
      g_sorted[i]=g_symbols[i];
      bool au=false,ad=false;
      int used=0;
      g_scores[i]=ComputePower(g_symbols[i],au,ad,used);
   }

   if(InpSortMode==GB_SORT_NONE)
      return;

   // Simple stable-ish descending selection sort. Small dashboard arrays only.
   for(int i=0;i<n-1;i++)
   {
      int best=i;
      for(int j=i+1;j<n;j++)
      {
         if(g_scores[j]>g_scores[best]+0.0001)
            best=j;
      }
      if(best!=i)
      {
         double ds=g_scores[i];
         g_scores[i]=g_scores[best];
         g_scores[best]=ds;

         string ss=g_sorted[i];
         g_sorted[i]=g_sorted[best];
         g_sorted[best]=ss;
      }
   }
}

// -2 means unavailable data: never treat it as a genuine alignment loss.
int AlignmentDirection(string sym)
{
   int direction=0,active=0;
   bool conflict=false;
   for(int slot=0;slot<5;slot++)
   {
      if(!SlotEnabled(slot)) continue;
      BoxState b;
      if(!CachedBox(sym,slot,b)) return -2;
      int d=(b.pct>=100.0 ? 1 : (b.pct<=-100.0 ? -1 : 0));
      if(d==0 || (active>0 && d!=direction)) conflict=true;
      direction=d;
      active++;
   }
   return (active>0 && !conflict ? direction : 0);
}

// Returns bit masks for all qualifying slots, only when at least three agree.
// Disabled/unavailable slots never contribute. Uses unrounded B%, not display text.
void AnyThreeAlignment(string sym,int &upMask,int &downMask)
{
   upMask=0;
   downMask=0;
   if(!InpHighlightFirstThree) return;
   int upCount=0,downCount=0;
   for(int slot=0;slot<5;slot++)
   {
      if(!SlotEnabled(slot)) continue;
      BoxState b;
      if(!CachedBox(sym,slot,b)) continue;
      if(b.pct>=99.0) { upCount++; upMask|=(1<<slot); }
      else if(b.pct<=-99.0) { downCount++; downMask|=(1<<slot); }
   }
   if(upCount<3) upMask=0;
   if(downCount<3) downMask=0;
}

void ProcessAlignmentAlerts()
{
   if(!InpAlertsEnabled || !(InpAlertPopup || InpAlertPush || InpAlertEmail)) return;
   ulong now=NowMs();
   for(int i=0;i<ArraySize(g_symbols);i++)
   {
      string sym=g_symbols[i];
      int idx=-1;
      for(int j=0;j<ArraySize(g_alertStates);j++)
         if(g_alertStates[j].symbol==sym) { idx=j; break; }
      if(idx<0)
      {
         idx=ArraySize(g_alertStates);
         ArrayResize(g_alertStates,idx+1);
         g_alertStates[idx].symbol=sym;
         g_alertStates[idx].initialized=false;
         g_alertStates[idx].direction=0;
         g_alertStates[idx].pending=0;
         g_alertStates[idx].lastSent=0;
      }
      int d=AlignmentDirection(sym);
      if(d==-2) continue;
      if(!g_alertStates[idx].initialized)
      {
         g_alertStates[idx].initialized=true;
         if(InpAlertOnInitialAlignment) g_alertStates[idx].pending=d;
      }
      else if(d!=g_alertStates[idx].direction) g_alertStates[idx].pending=d;
      g_alertStates[idx].direction=d;
   }
   // One alert every 7 seconds across this instance, keeping push under 10/minute.
   // Queue is keyed by symbol, unaffected by changing dashboard ranks.
   if(g_hasDispatched && now-g_lastDispatch<7000) return;
   for(int j=0;j<ArraySize(g_alertStates);j++)
   {
      if(g_alertStates[j].pending==0) continue;
      string sym=g_alertStates[j].symbol;
      if(!HasSymbol(sym)) { g_alertStates[j].pending=0; continue; }
      int d=AlignmentDirection(sym);
      if(d==-2) continue;
      if(d!=g_alertStates[j].pending) { g_alertStates[j].pending=0; continue; }
      ulong cooldown=(ulong)MathMax(0,InpAlertRepeatCooldownSeconds)*1000;
      if(g_alertStates[j].lastSent>0 && now-g_alertStates[j].lastSent<cooldown) continue;
      string details="";
      for(int slot=0;slot<5;slot++)
         if(SlotEnabled(slot)) details+=" S"+IntegerToString(slot+1)+":"+TfName(SlotTF(slot))+"/"+ModeName(SlotMode(slot));
      string message="GoldBug "+sym+(d>0 ? " ALL >= +100%" : " ALL <= -100%")+details;
      if(InpStretchWarning)
         message="GoldBug "+sym+(d>0 ? " STRETCHED UP" : " STRETCHED DOWN")+" (all slots at +/-100%): don't chase."+details;
      Print(message);
      if(InpAlertPopup) Alert(message);
      if(InpAlertPush)
      {
         ResetLastError();
         if(!SendNotification(StringSubstr(message,0,255))) Print("GoldBug push failed: ",GetLastError(),". Check Notifications settings.");
      }
      if(InpAlertEmail)
      {
         ResetLastError();
         if(!SendMail("GoldBug alignment: "+sym,message)) Print("GoldBug email queue failed: ",GetLastError(),". Check Email settings.");
      }
      g_alertStates[j].pending=0;
      g_alertStates[j].lastSent=now;
      g_lastDispatch=now;
      g_hasDispatched=true;
      break;
   }
}

// Raw snapshot transport only; the scoring/ranking code is unchanged.
// BEGIN EMBEDDED BreakoutPublisher.mqh
#ifndef TL_BREAKOUT_PUBLISHER_MQH
#define TL_BREAKOUT_PUBLISHER_MQH
// BEGIN EMBEDDED BreakoutWire.mqh
// Exact doubles, bounded terminal-global keys, and a generation-checked snapshot.
#ifndef TL_BREAKOUT_WIRE_MQH
#define TL_BREAKOUT_WIRE_MQH
string BOWirePrefix(const long chart){return "GBSL_"+IntegerToString(chart)+"_";}
string BOWireRow(const long chart,const int row){return BOWirePrefix(chart)+"R"+IntegerToString(row)+"_";}
uint BOHash1(const string text)
{uint h=2166136261;for(int i=0;i<StringLen(text);i++){h^=(uint)StringGetCharacter(text,i);h*=16777619;}return h;}
uint BOHash2(const string text)
{uint h=5381;for(int i=0;i<StringLen(text);i++)h=h*33+(uint)StringGetCharacter(text,i);return h;}
string BOAccount(){return IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))+":"+AccountInfoString(ACCOUNT_SERVER);}
bool BOWireGet(const string key,double &value){return GlobalVariableGet(key,value);}
#endif

// END BreakoutWire.mqh
long g_BOSequence=0;
bool g_BOWriteOK=true;
void BOPut(const string key,const double value)
{if(GlobalVariableSet(key,value)==0)g_BOWriteOK=false;}
void BOPublisherClear(){GlobalVariablesDeleteAll(BOWirePrefix(ChartID()));g_BOSequence=0;}
void BOPublisherBegin(const int rows)
{
   string root=BOWirePrefix(ChartID());g_BOWriteOK=true;
   // Retain a small monotonic counter outside the active snapshot prefix so a
   // reload cannot reuse a generation while a reader is in the middle of a read.
   string counter="GBSLSEQ_"+IntegerToString(ChartID());double reserved=0;
   if(BOWireGet(counter,reserved) && reserved>(double)g_BOSequence)g_BOSequence=(long)reserved;
   g_BOSequence+=1;if(g_BOSequence%2==0)g_BOSequence++;
   BOPut(counter,(double)(g_BOSequence+1));
   BOPut(root+"SEQ",(double)g_BOSequence);
   BOPut(root+"VER",1);BOPut(root+"BUILD",433);BOPut(root+"ROWS",rows); // v4.34: wire format identical to 4.33, BUILD kept
   BOPut(root+"ACCOUNT1",(double)BOHash1(BOAccount()));BOPut(root+"ACCOUNT2",(double)BOHash2(BOAccount()));
   int enabled=0;
   for(int i=0;i<5;i++)
   {
      if(SlotEnabled(i))enabled|=(1<<i);
      BOPut(root+"TF"+IntegerToString(i),(double)SlotTF(i));
      BOPut(root+"LB"+IntegerToString(i),SlotLookback(i));
      BOPut(root+"MODE"+IntegerToString(i),(double)SlotMode(i));
   }
   BOPut(root+"MASK",enabled);
}
void BOPublisherRow(const int row,const string symbol,const bool full_up,const bool full_down)
{
   string key=BOWireRow(ChartID(),row);
   BOPut(key+"HASH1",(double)BOHash1(symbol));BOPut(key+"HASH2",(double)BOHash2(symbol));
   BOPut(key+"FULL",(full_up ? 1:0)+(full_down ? 2:0));
   BOPut(key+"VALID",0);BOPut(key+"CVALID",0);
   for(int i=0;i<5;i++){BOPut(key+"P"+IntegerToString(i),0);BOPut(key+"TIME"+IntegerToString(i),0);BOPut(key+"CP"+IntegerToString(i),0);BOPut(key+"CTIME"+IntegerToString(i),0);}
}
void BOPublisherSlot(const int row,const int slot,const bool valid,const double pct,const datetime signal_time)
{
   string key=BOWireRow(ChartID(),row);double old=0;BOWireGet(key+"VALID",old);
   if(valid)
   {
      BOPut(key+"P"+IntegerToString(slot),pct);BOPut(key+"TIME"+IntegerToString(slot),(double)signal_time);
      BOPut(key+"VALID",(int)old|(1<<slot));
   }
}
void BOPublishClosed(const int row,const int slot,const BoxState &sample)
{
   string key=BOWireRow(ChartID(),row),index=IntegerToString(slot);
   double mask=0;BOWireGet(key+"CVALID",mask);
   BOPut(key+"CP"+index,sample.pct);
   BOPut(key+"CTIME"+index,(double)sample.signal_time);
   BOPut(key+"CVALID",(int)mask|(1<<slot));
}
void BOPublisherEnd()
{
   string root=BOWirePrefix(ChartID());
   if(!g_BOWriteOK){GlobalVariableSet(root+"STAMP",0);return;}
   BOPut(root+"STAMP",(double)TimeLocal());
   if(g_BOWriteOK){g_BOSequence++;BOPut(root+"SEQ",(double)g_BOSequence);}
}
#endif

// END BreakoutPublisher.mqh

void DrawDashboard()
{
   g_lastDraw=NowMs();
   RefreshCache();
   BuildSortedList();
   ProcessAlignmentAlerts();
   if(NowMs()-g_uiResetAt>=30000) UiResetCache(); // repaint everything now and then (objects deleted by hand)

   int active=0;
   for(int i=0;i<5;i++)
      if(SlotEnabled(i))
         active++;

   // ---- geometry (v4.38: everything scales with the font size) ----
   int fs=InpFontSize;
   int small=MathMax(7,fs-1);
   int rh=(InpRowHeight>0 ? InpRowHeight : Px(22));
   int pad=Px(10),gap=Px(3),edgeW=Px(4);
   int rankW=(InpShowPowerRank ? AutoW(InpRankColumnWidth,26) : 0);
   int symW=AutoW(InpSymbolColumnWidth,100);
   int liveW=((InpShowLiveMarker) ? Px(20) : 0);
   int cellW=AutoW(InpTimeframeColumnWidth,(InpCompactStateText ? 116 : 146)+(InpShowRankNumber ? 14 : 0)+liveW);
   int powW=(InpShowPowerScore ? AutoW(InpPowerColumnWidth,66) : 0);
   int dirW=(InpShowOpportunity ? Px(22) : 0);
   int stgW=(InpShowOpportunity ? AutoW(InpOpportunityColumnWidth,100) : 0);
   int assW=(InpShowOpportunity ? AutoW(InpOpportunityColumnWidth,104) : 0);

   int xRank=pad+edgeW+gap;
   int xSym=xRank+rankW;
   int xCells=xSym+symW+gap;
   int xPow=xCells+active*cellW;
   int xDir=xPow+powW+Px(10);
   int xStg=xDir+dirW;
   int xAss=xStg+stgW;
   int width=(InpShowOpportunity ? xAss+assW : xPow+powW)+pad;

   int rows=ArraySize(g_sorted);
   int titleY=Px(8);
   int headY=Px(34),headH=Px(20);
   int rowsTop=headY+headH+Px(4);
   int legendH=(InpShowLegend ? Px(22) : Px(4));
   int height=rowsTop+rows*rh+legendH+Px(4);

   int oldX=g_px,oldY=g_py;
   PlacePanel(width,height);
   if(oldX!=g_px || oldY!=g_py) UiResetCache();

   if(InpPublishSixLocksLink)BOPublisherBegin(rows);
   if(rows<g_previousRows)
   {
      for(int r=rows;r<g_previousRows;r++)
         ObjectsDeleteAll(0,PREFIX+"r"+IntegerToString(r)+"_");
      UiResetCache();
   }
   g_previousRows=rows;

   // ---- panel and header ----
   Rect("BG",0,0,width,height,InpBackgroundColor,C'45,52,63');
   Label("TITLE",pad,titleY,"GOLDBUG MATRIX MT4",clrWhite,fs+2,ANCHOR_LEFT_UPPER);
   Label("VER",pad+Px(185),titleY+Px(3),"v4.38",C'110,118,130',small,ANCHOR_LEFT_UPPER);
   Label("CFG",width-pad,titleY+Px(3),IntegerToString(rows)+" symbols  |  sorted by breakout power",C'150,156,168',small,ANCHOR_RIGHT_UPPER);

   Rect("HBAR",pad,headY,width-2*pad,headH,InpCellColor);
   int hy=headY+headH/2;
   color hc=C'150,156,168';
   if(InpShowPowerRank) Label("HR",xRank+rankW-Px(8),hy,"#",hc,small,ANCHOR_RIGHT);
   Label("HS",xSym+Px(6),hy,"SYMBOL",hc,small);
   int k=0;
   for(int slot=0;slot<5;slot++)
   {
      if(!SlotEnabled(slot)) { DeleteObj("H"+IntegerToString(slot)); continue; }
      string h=TfName(SlotTF(slot))+"/"+IntegerToString(SlotLookback(slot))+(SlotSignalShift(slot)==0 ? " L" : " C");
      Label("H"+IntegerToString(slot),xCells+k*cellW+(cellW-gap)/2,hy,h,hc,small,ANCHOR_CENTER);
      k++;
   }
   if(InpShowPowerScore) Label("HP",xPow+powW-Px(8),hy,"POWER",hc,small,ANCHOR_RIGHT);
   if(InpShowOpportunity)
   {
      Label("HOS",xDir+Px(2),hy,"BIAS  STAGE",hc,small);
      Label("HOA",xAss+(assW-Px(4))/2,hy,"ASSESS",hc,small,ANCHOR_CENTER);
   }

   // ---- rows ----
   for(int r=0;r<rows;r++)
   {
      string sym=g_sorted[r];
      string rk="r"+IntegerToString(r)+"_";
      bool allUp=false,allDn=false;
      int used=0;
      double pwr=ComputePower(sym,allUp,allDn,used);
      int upMask=0,downMask=0;
      AnyThreeAlignment(sym,upMask,downMask);
      bool full=(InpHighlightFullAlignment && (allUp || allDn));

      int y=rowsTop+r*rh;
      int yc=y+rh/2;
      color stripe=(full ? (allUp ? InpCellUpColor : InpCellDownColor) : (r%2==1 ? C'22,28,38' : InpBackgroundColor));
      color accent=(allUp ? InpAllBreakoutUpBackground : InpAllBreakoutDownBackground);

      // Rectangles first (never deleted, only recoloured) so the text always stays on top.
      Rect(rk+"BG",pad,y,width-2*pad,rh-1,stripe);
      Rect(rk+"EDGE",pad,y+1,edgeW,rh-3,(full ? accent : stripe));
      Rect(rk+"SYMBG",xSym+Px(2),y+2,symW-Px(6),rh-5,(full ? accent : stripe));

      if(InpPublishSixLocksLink)BOPublisherRow(r,sym,InpHighlightFullAlignment && allUp,InpHighlightFullAlignment && allDn);

      if(InpShowPowerRank)
         Label(rk+"R",xRank+rankW-Px(8),yc,IntegerToString(r+1),C'110,118,130',small,ANCHOR_RIGHT);
      Label(rk+"S",xSym+Px(6),yc,sym,(full ? InpAlignedSymbolTextColor : clrWhite),fs);

      k=0;
      for(int slot=0;slot<5;slot++)
      {
         string sk=rk+IntegerToString(slot);
         if(!SlotEnabled(slot)) continue;
         int cx=xCells+k*cellW;
         k++;

         BoxState confirmed;
         BoxState live;
         confirmed.valid=false;
         live.valid=false;

         int ci=CacheIndex(sym);
         bool ok=CachedBox(sym,slot,confirmed);
         if(InpPublishSixLocksLink)BOPublisherSlot(r,slot,ok,(ok ? confirmed.pct:0),(ok ? confirmed.signal_time:0));
         if(InpPublishSixLocksLink)
         {
            if(SlotSignalShift(slot)==1){if(ok && SeriesInfoInteger(sym,SlotTF(slot),SERIES_SYNCHRONIZED)!=0 && iTime(sym,SlotTF(slot),0)<=TimeCurrent())BOPublishClosed(r,slot,confirmed);}
            else
            {
               BoxState completed;
               bool cok=(ci>=0 && g_cache[ci].doneOk[slot]);
               if(cok) completed=g_cache[ci].done[slot];
               if(cok &&
                  SeriesInfoInteger(sym,SlotTF(slot),SERIES_SYNCHRONIZED)!=0 && iTime(sym,SlotTF(slot),0)<=TimeCurrent())
                  BOPublishClosed(r,slot,completed);
            }
         }
         bool highlightUp=(ok && (upMask & (1<<slot))!=0 && confirmed.pct>=99.0);
         bool highlightDown=(ok && (downMask & (1<<slot))!=0 && confirmed.pct<=-99.0);
         bool highlighted=(highlightUp || highlightDown);

         if(InpShowLiveMarker && SlotSignalShift(slot)==1)
            { if(ci>=0 && g_cache[ci].liveOk[slot]) live=g_cache[ci].live[slot]; }

         color fill=InpCellColor;
         if(highlighted) fill=(highlightUp ? InpFirstThreeUpBackground : InpFirstThreeDownBackground);
         else if(ok && confirmed.rank>=4) fill=InpCellUpColor;
         else if(ok && confirmed.rank<=2) fill=InpCellDownColor;
         Rect(sk+"BG",cx,y+2,cellW-gap,rh-5,fill);

         string txt="--";
         string lv="";
         color ink=C'90,96,110';
         if(ok)
         {
            txt="";
            if(InpShowRankNumber) txt+=IntegerToString(confirmed.rank)+" ";
            if(InpShowBPercent)   txt+=StringFormat("%5s ",StringFormat("%+.0f%%",confirmed.pct));
            if(InpShowStateText)  txt+=RankText(confirmed.rank);
            ink=(highlighted ? InpFirstThreeTextColor : RankColor(confirmed.rank));
            if(InpShowLiveMarker && live.valid && live.rank!=confirmed.rank)
               lv="L"+IntegerToString(live.rank);
         }
         Label(sk+"T",cx+Px(5),yc,txt,ink,fs);
         if(InpShowLiveMarker)
            Label(sk+"L",cx+cellW-gap-Px(5),yc,lv,C'150,156,168',small,ANCHOR_RIGHT);
      }

      if(InpShowPowerScore)
      {
         string pt=StringFormat("%0.1f",pwr);
         color pc=C'150,156,168';
         if(pwr>=80.0) pc=clrLimeGreen;
         else if(pwr>=55.0) pc=clrGold;
         else if(pwr>=30.0) pc=clrOrange;
         if(InpStretchWarning && (allUp || allDn)) { pt="STRETCH"; pc=C'255,170,170'; }
         Label(rk+"P",xPow+powW-Px(8),yc,pt,pc,fs,ANCHOR_RIGHT);
      }
      if(InpShowOpportunity)
      {
         int odir=0;
         int stg=OpportunityStage(sym,allUp,allDn,odir);
         CompressionBreakAlert(sym,stg,odir);
         string arrow=(odir>0 ? ShortToString(0x25B2) : (odir<0 ? ShortToString(0x25BC) : ShortToString(0x00B7)));
         color dcol=(odir>0 ? clrDodgerBlue : (odir<0 ? clrMagenta : C'90,96,110'));
         color af=AssessFill(stg);
         Rect(rk+"OABG",xAss,y+2,assW-Px(4),rh-5,(af==clrNONE ? stripe : af));
         Label(rk+"OD",xDir+Px(4),yc,arrow,dcol,fs);
         Label(rk+"OS",xStg,yc,StageName(stg),(stg==0 ? C'90,96,110' : C'176,180,190'),small);
         Label(rk+"OA",xAss+(assW-Px(4))/2,yc,(stg==0 ? "skip" : AssessName(stg)),AssessInk(stg),small,ANCHOR_CENTER);
      }
   }

   // ---- legend ----
   if(InpShowLegend)
   {
      string lg="cells: B% + state  (C closed, L live)";
      if(InpShowOpportunity) lg+="   |   bias = S"+IntegerToString(MathMax(1,MathMin(5,InpDirectionSlot)))+", stage = S"+IntegerToString(MathMax(1,MathMin(5,InpStageBoxSlot)))+" box";
      lg+="   |   scanner labels, not entries";
      if(InpStretchWarning) lg+="   |   STRETCH = all slots broken: don't chase";
      Label("LEGEND",pad,rowsTop+rows*rh+legendH/2+Px(2),lg,C'110,118,130',MathMax(7,fs-2));
   }
   else DeleteObj("LEGEND");

   if(InpPublishSixLocksLink)BOPublisherEnd();
}

void DrawChartBox(const BoxState &s,ENUM_TIMEFRAMES tf)
{
   if(!InpDrawChartBox || !s.valid)
      return;

   datetime t1=iTime(_Symbol,tf,0);
   int sec=PeriodSeconds(tf);
   datetime t2=t1+(datetime)(sec*MathMax(1,InpProjectionBars));

   string ids[6]={"TOP","TH","AH","AL","TL","BOT"};
   double ps[6]={s.top,s.trendHigh,s.avgHigh,s.avgLow,s.trendLow,s.bottom};
   color cs[6]={clrDeepSkyBlue,clrLimeGreen,clrGold,clrGold,clrOrangeRed,clrRed};

   for(int i=0;i<6;i++)
   {
      string n=PREFIX+"LINE_"+ids[i];
      if(ObjectFind(0,n)<0)
         ObjectCreate(0,n,OBJ_TREND,0,t1,ps[i],t2,ps[i]);
      ObjectMove(0,n,0,t1,ps[i]);
      ObjectMove(0,n,1,t2,ps[i]);
      ObjectSetInteger(0,n,OBJPROP_RAY_RIGHT,false);
      ObjectSetInteger(0,n,OBJPROP_COLOR,cs[i]);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   }
}

int FirstMatchingSlot(ENUM_TIMEFRAMES tf)
{
   for(int i=0;i<5;i++)
      if(SlotEnabled(i) && SlotTF(i)==tf)
         return i;
   for(int i=0;i<5;i++)
      if(SlotEnabled(i))
         return i;
   return -1;
}

int OnInit()
{
   int active=0;
   for(int i=0;i<5;i++) if(SlotEnabled(i)) active++;
   if(active==0 || InpMaxSymbols<1)
   { Print("GoldBug: enable at least one slot and set MaxSymbols >= 1."); return INIT_PARAMETERS_INCORRECT; }
   ArrayResize(g_alertStates,0);
   g_hasDispatched=false;
   g_previousRows=0;
   g_lastDraw=0;
   ArrayResize(g_cache,0);
   SetIndexBuffer(0,BufRank,INDICATOR_DATA);
   SetIndexBuffer(1,BufPct,INDICATOR_DATA);
   SetIndexBuffer(2,BufTop,INDICATOR_DATA);
   SetIndexBuffer(3,BufBottom,INDICATOR_DATA);
   SetIndexBuffer(4,BufAvgHigh,INDICATOR_DATA);
   SetIndexBuffer(5,BufAvgLow,INDICATOR_DATA);
   SetIndexBuffer(6,BufTrendHigh,INDICATOR_DATA);
   SetIndexBuffer(7,BufTrendLow,INDICATOR_DATA);
   string bufNames[8]={"Rank","B%","Top","Bottom","AvgHigh","AvgLow","TrendHigh","TrendLow"};
   for(int b=0;b<8;b++)
   {
      SetIndexStyle(b,DRAW_NONE);   // data only (Data Window / iCustom), nothing drawn
      SetIndexLabel(b,bufNames[b]);
      SetIndexEmptyValue(b,EMPTY_VALUE);
   }

   ArraySetAsSeries(BufRank,true);
   ArraySetAsSeries(BufPct,true);
   ArraySetAsSeries(BufTop,true);
   ArraySetAsSeries(BufBottom,true);
   ArraySetAsSeries(BufAvgHigh,true);
   ArraySetAsSeries(BufAvgLow,true);
   ArraySetAsSeries(BufTrendHigh,true);
   ArraySetAsSeries(BufTrendLow,true);

   IndicatorSetString(INDICATOR_SHORTNAME,"GoldBug Breakout Matrix MT4 v4.38 - No CHF");
   DeletePrefix();
   UiResetCache();
   BOPublisherClear();
   BuildSymbolList();
   EventSetTimer(MathMax(1,InpRefreshSeconds));
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   BOPublisherClear();
   DeletePrefix();
}

void OnTimer()
{
   BuildSymbolList();
   DrawDashboard();
   ChartRedraw(0);
}

int g_chartW=0,g_chartH=0;
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   if(id!=CHARTEVENT_CHART_CHANGE || InpCorner==CORNER_LEFT_UPPER) return;
   int cw=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS,0);
   int ch=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS,0);
   if(cw==g_chartW && ch==g_chartH) return; // scrolling: nothing to move
   g_chartW=cw; g_chartH=ch;
   DrawDashboard();
   ChartRedraw(0);
}

int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   int slot=FirstMatchingSlot((ENUM_TIMEFRAMES)_Period);
   if(slot>=0)
   {
      BoxState s;
      if(CalculateBox(_Symbol,(ENUM_TIMEFRAMES)_Period,SlotSignalShift(slot),SlotLookback(slot),s))
      {
         BufRank[0]=s.rank;
         BufPct[0]=s.pct;
         BufTop[0]=s.top;
         BufBottom[0]=s.bottom;
         BufAvgHigh[0]=s.avgHigh;
         BufAvgLow[0]=s.avgLow;
         BufTrendHigh[0]=s.trendHigh;
         BufTrendLow[0]=s.trendLow;
      }
   }

   if(g_lastDraw==0 || NowMs()-g_lastDraw>=1000)
      DrawDashboard(); // v4.34: the timer refreshes too

   if(InpDrawChartBox)
   {
      BoxState b;
      int shift=(InpBoxSignalMode==SIGNAL_CLOSED_CANDLE ? 1 : 0);
      if(CalculateBox(_Symbol,InpBoxTimeframe,shift,MathMax(2,InpBoxLookback),b))
         DrawChartBox(b,InpBoxTimeframe);
   }

   return rates_total;
}
//+------------------------------------------------------------------+
