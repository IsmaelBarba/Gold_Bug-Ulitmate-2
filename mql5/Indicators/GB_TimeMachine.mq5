//+------------------------------------------------------------------+
//| GB_TimeMachine.mq5 - standalone Time Machine for GoldBug Ult. 2  |
//|                                                                  |
//| Scores every GoldBug "Ready" setup against what price did next   |
//| and shows the results in a panel on the chart. Needs no Python.  |
//|                                                                  |
//| Where the setups come from                                       |
//|  * GoldBug_Ultimate_2_v240_gbsys logs every Ready setup, for     |
//|    every scanner symbol, to                                      |
//|    <Common Files>\gbsys\timemachine\journal.csv                  |
//|  * Live: setups are added as they happen.                        |
//|  * History: run THIS indicator in the Strategy Tester (visual    |
//|    mode, 1 minute OHLC) over past months. It loads GoldBug, which |
//|    replays the scanner bar by bar and logs every past Ready      |
//|    setup with the tag "tester". Back on a live chart, the panel  |
//|    shows them all.                                               |
//|  * Fallback: with an unpatched GoldBug on the chart, the chart   |
//|    symbol is recorded from GoldBug's buffers 35-42.              |
//|                                                                  |
//| How a setup is scored (both shown)                               |
//|  * Your rules: stop, breakeven at BE R, then from Target R trail |
//|    just beyond the trail-TF candle(s), as in GoldBug's manager.  |
//|  * Fixed: Target R or stop, whichever is touched first.          |
//|  Entry = GoldBug's entry price at the moment it turned Ready.    |
//|  Price is walked forward on M1 bars; a bar that touches stop and |
//|  target counts as the stop (conservative). Sells exit on the ask.|
//+------------------------------------------------------------------+
#property copyright "GoldBug trading system"
#property version   "1.00"
#property description "Time Machine for GoldBug Ultimate 2: scores every Ready setup (your BE + trail rules and a fixed target), win rate, average R, by symbol, and steps the chart back to any past setup."
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0
// The Strategy Tester copies this file to the test agent. Change it if your GoldBug file has another name.
#property tester_indicator "GoldBug_Ultimate_2_v240_gbsys.ex5"

enum TM_SOURCE
{
   TM_SRC_ALL    = 0,  // Live and Strategy Tester setups
   TM_SRC_LIVE   = 1,  // Live setups only
   TM_SRC_TESTER = 2   // Strategy Tester setups only
};
enum TM_EXIT
{
   TM_EXIT_MANAGED = 0, // Your rules: breakeven, then trail from Target R
   TM_EXIT_FIXED   = 1  // Fixed: Target R or stop, whichever first
};
enum TM_SCOPE
{
   TM_SCOPE_ALL   = 0,  // All symbols
   TM_SCOPE_CHART = 1   // This chart's symbol only
};

input group "Where the setups come from"
input string          InpJournalFile   = "gbsys\\timemachine\\journal.csv"; // Journal in Common Files (written by GoldBug gbsys)
input string          InpGoldBugName   = "GoldBug_Ultimate_2_v240_gbsys";  // GoldBug file name (loaded in the Strategy Tester)
input bool            InpRecordChart   = true;        // Also record this chart's symbol from GoldBug's buffers
input TM_SOURCE       InpSource        = TM_SRC_ALL;  // Which setups to use
input int             InpDaysBack      = 0;           // Only setups from the last N days (0 = all)
input group "How each setup is scored"
input TM_EXIT         InpExit          = TM_EXIT_MANAGED; // Headline exit model (by symbol, markers)
input double          InpBreakevenR    = 1.0;         // Move the stop to entry at this R
input ENUM_TIMEFRAMES InpTrailTF       = PERIOD_H2;   // Trail beyond candles of this timeframe
input int             InpTrailBars     = 1;           // Trail beyond this many candles (1 = current candle)
input double          InpTrailBufferATR= 0.05;        // Trail sits this x ATR(14) of the trail TF beyond the candle
input double          InpDefaultTargetR= 2.0;         // Target R when a setup has no target price
input int             InpHorizonHours  = 72;          // Close a setup still open after this many hours
input ENUM_TIMEFRAMES InpPriceTF       = PERIOD_M1;   // Bars used to walk price forward
input group "Panel"
input TM_SCOPE        InpScope         = TM_SCOPE_ALL; // Stats for
input int             InpPanelX        = 12;          // Panel left edge (px)
input int             InpPanelY        = 28;          // Panel top edge (px)
input int             InpFontSize      = 9;           // Font size
input int             InpSymbolRows    = 8;           // Rows in the by-symbol table
input bool            InpDrawMarkers   = true;        // Arrow at every past setup of this symbol (click one to open it)
input bool            InpWriteResults  = true;        // Write gbsys\timemachine\results.csv for the dashboard and analyst
input color           InpBgColor       = C'22,27,34';
input color           InpBorderColor   = C'48,54,61';
input color           InpTextColor     = C'230,237,243';
input color           InpMutedColor    = C'139,148,158';
input color           InpWinColor      = C'63,185,80';
input color           InpLossColor     = C'248,81,73';
input color           InpAccentColor   = clrGold;

#define TM_PFX      "GBTM_"
#define OUT_OPEN    0
#define OUT_TARGET  1
#define OUT_STOP    2
#define OUT_BE      3
#define OUT_TRAIL   4
#define OUT_TIMEOUT 5
#define OUT_NODATA  6

struct TMSetup
{
   string   key, sym, source, trigger;
   int      side, digits, tries;
   datetime t, event;
   double   entry, stop, target, targetR;
   int      out[2];          // [0] your rules, [1] fixed target
   double   r[2];
   datetime exit_t[2];
   double   exit_px[2];
   double   mfe, mae;
   bool     closed;
};

struct TMStat
{
   int    n, win, loss, flat;
   double sum, gw, gl, best, worst, mfe, mae;
};

TMSetup  S[];
int      N = 0;
int      Ord[];            // indices of S sorted by time
int      Nav[];            // setups in the step-through list
int      NavCount = 0;
int      Sel = -1;         // index into S
bool     NavAll = true;    // step through all symbols (else this chart only)
long     JournalSize = -1;
int      GBHandle = INVALID_HANDLE;
int      LastRecSide = 0;
datetime LastRecEvent = 0;
datetime LastWork = 0;
bool     Dirty = true;
int      LineH = 15;
int      PanelW = 430;
string   Status = "";

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
string OutName(const int o)
{
   switch(o)
   {
      case OUT_TARGET:  return "target";
      case OUT_STOP:    return "stop";
      case OUT_BE:      return "breakeven";
      case OUT_TRAIL:   return "trail";
      case OUT_TIMEOUT: return "timeout";
      case OUT_NODATA:  return "no data";
   }
   return "open";
}
string Side(const int s) { return s == 1 ? "BUY" : (s == -1 ? "SELL" : "-"); }
string RText(const double r) { return StringFormat("%+.2fR", r); }
string Pad(const string s, const int w)
{
   string o = s;
   if(StringLen(o) > w) o = StringSubstr(o, 0, w);
   while(StringLen(o) < w) o += " ";
   return o;
}
string LPad(const string s, const int w)
{
   string o = s;
   while(StringLen(o) < w) o = " " + o;
   return o;
}
string TfName(const ENUM_TIMEFRAMES tf)
{
   string s = EnumToString(tf);
   StringReplace(s, "PERIOD_", "");
   return s;
}
bool Usable(const int i) { return S[i].out[0] != OUT_NODATA && S[i].out[0] != OUT_OPEN; }
bool InScope(const int i) { return InpScope == TM_SCOPE_ALL || S[i].sym == _Symbol; }

//+------------------------------------------------------------------+
//| Journal                                                          |
//+------------------------------------------------------------------+
void AppendJournal(const string src, const datetime logged, const string sym, const int side, const datetime event,
                   const double entry, const double stop, const double target, const int d)
{
   FolderCreate("gbsys", FILE_COMMON);
   FolderCreate("gbsys\\timemachine", FILE_COMMON);
   int h = FileOpen(InpJournalFile, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE) return;
   if(FileSize(h) == 0)
      FileWriteString(h, "source,logged,symbol,side,event,entry,stop,target,digits,trigger,profile\r\n");
   FileSeek(h, 0, SEEK_END);
   FileWriteString(h, src + "," + IntegerToString((long)logged) + "," + sym + "," + IntegerToString(side) + "," +
                      IntegerToString((long)event) + "," + DoubleToString(entry, d) + "," + DoubleToString(stop, d) + "," +
                      DoubleToString(target, d) + "," + IntegerToString(d) + ",chart,GoldBug buffers\r\n");
   FileClose(h);
}

int FindKey(const string key)
{
   for(int i = N - 1; i >= 0; i--)
      if(S[i].key == key) return i;
   return -1;
}

bool AddSetup(const string src, const datetime t, const string sym, const int side, const datetime event,
              const double entry, const double stop, const double target, const int digits, const string trigger)
{
   if(sym == "" || (side != 1 && side != -1) || entry <= 0 || stop <= 0 || t <= 0) return false;
   string key = sym + "|" + IntegerToString(side) + "|" + IntegerToString((long)(event > 0 ? event : t));
   if(FindKey(key) >= 0) return false;
   ArrayResize(S, N + 1, 256);
   S[N].key = key;       S[N].sym = sym;       S[N].source = src;    S[N].trigger = trigger;
   S[N].side = side;     S[N].digits = digits; S[N].tries = 0;
   S[N].t = t;           S[N].event = event;
   S[N].entry = entry;   S[N].stop = stop;     S[N].target = target;
   double risk = MathAbs(entry - stop);
   S[N].targetR = (risk > 0 && target > 0 ? MathAbs(target - entry) / risk : 0);
   if(S[N].targetR < 0.1) S[N].targetR = InpDefaultTargetR;
   for(int m = 0; m < 2; m++) { S[N].out[m] = OUT_OPEN; S[N].r[m] = 0; S[N].exit_t[m] = 0; S[N].exit_px[m] = 0; }
   S[N].mfe = 0; S[N].mae = 0; S[N].closed = false;
   N++;
   return true;
}

bool LoadJournal()
{
   int h = FileOpen(InpJournalFile, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE) return false;
   long size = (long)FileSize(h);
   if(size == JournalSize) { FileClose(h); return false; }
   JournalSize = size;
   datetime cutoff = (InpDaysBack > 0 ? (datetime)((long)TimeCurrent() - (long)InpDaysBack * 86400) : 0);
   int added = 0;
   while(!FileIsEnding(h))
   {
      string line = FileReadString(h);
      StringTrimLeft(line);
      StringTrimRight(line);
      if(line == "" || StringFind(line, "source,") == 0) continue;
      string f[];
      if(StringSplit(line, ',', f) < 9) continue;
      string src = f[0];
      if(InpSource == TM_SRC_LIVE && src == "tester") continue;
      if(InpSource == TM_SRC_TESTER && src != "tester") continue;
      datetime t = (datetime)StringToInteger(f[1]);
      if(t < cutoff) continue;
      string trig = (ArraySize(f) > 9 ? f[9] : "");
      if(AddSetup(src, t, f[2], (int)StringToInteger(f[3]), (datetime)StringToInteger(f[4]),
                  StringToDouble(f[5]), StringToDouble(f[6]), StringToDouble(f[7]), (int)StringToInteger(f[8]), trig))
         added++;
   }
   FileClose(h);
   if(added > 0) SortByTime();
   return added > 0;
}

void SortByTime()
{
   ArrayResize(Ord, N);
   for(int i = 0; i < N; i++) Ord[i] = i;
   for(int i = 1; i < N; i++)   // insertion sort: the journal is nearly in order already
   {
      int v = Ord[i], j = i - 1;
      while(j >= 0 && S[Ord[j]].t > S[v].t) { Ord[j + 1] = Ord[j]; j--; }
      Ord[j + 1] = v;
   }
}

//+------------------------------------------------------------------+
//| Recording from GoldBug's buffers (chart symbol, any GoldBug)     |
//+------------------------------------------------------------------+
void FindGoldBug()
{
   if(GBHandle != INVALID_HANDLE) return;
   if(MQLInfoInteger(MQL_TESTER))
   {
      GBHandle = iCustom(_Symbol, _Period, InpGoldBugName);
      if(GBHandle == INVALID_HANDLE) Status = "Could not load " + InpGoldBugName + " in the tester";
      return;
   }
   int total = ChartIndicatorsTotal(0, 0);
   for(int i = 0; i < total; i++)
   {
      string name = ChartIndicatorName(0, 0, i);
      if(StringFind(name, "GoldBug Ultimate") == 0) { GBHandle = ChartIndicatorGet(0, 0, name); return; }
   }
}

double Buf(const int b)
{
   double v[1];
   if(CopyBuffer(GBHandle, b, 0, 1, v) != 1) return EMPTY_VALUE;
   return v[0];
}

void RecordFromBuffers()
{
   if(!InpRecordChart) return;
   FindGoldBug();
   if(GBHandle == INVALID_HANDLE) return;
   double state = Buf(35);
   if(state == EMPTY_VALUE || (int)state != 3) { if(LastRecEvent == 0) LastRecSide = 0; return; }
   int side = (int)Buf(36);
   double ev = Buf(37), entry = Buf(40), stop = Buf(41), target = Buf(42);
   if(side == 0 || entry == EMPTY_VALUE || stop == EMPTY_VALUE || entry <= 0 || stop <= 0) return;
   datetime event = (ev == EMPTY_VALUE ? 0 : (datetime)(long)ev);
   if(side == LastRecSide && event == LastRecEvent) return;
   LastRecSide = side; LastRecEvent = event;
   if(target == EMPTY_VALUE) target = 0;
   string src = (MQLInfoInteger(MQL_TESTER) ? "tester" : "live");
   AppendJournal(src, TimeCurrent(), _Symbol, side, event, entry, stop, target, _Digits);
}

//+------------------------------------------------------------------+
//| Scoring                                                          |
//+------------------------------------------------------------------+
double TrailATR(const string sym, const datetime t)
{
   MqlRates h[];
   int got = CopyRates(sym, InpTrailTF, t, 16, h);   // the 16 candles up to t, oldest first
   if(got < 3) return 0;
   double sum = 0; int n = 0;
   for(int j = 1; j < got; j++)
   {
      sum += MathMax(h[j].high, h[j - 1].close) - MathMin(h[j].low, h[j - 1].close);
      n++;
   }
   return n > 0 ? sum / n : 0;
}

void CloseLeg(TMSetup &s, const int m, const int out, const double r, const datetime t, const double px)
{
   s.out[m] = out; s.r[m] = NormalizeDouble(r, 2); s.exit_t[m] = t; s.exit_px[m] = px;
}

// Returns true when the setup changed.
bool ScoreOne(TMSetup &s)
{
   if(s.closed) return false;
   double risk = MathAbs(s.entry - s.stop);
   if(risk <= 0) { s.out[0] = OUT_NODATA; s.out[1] = OUT_NODATA; s.closed = true; return true; }
   datetime now = TimeCurrent();
   datetime horizon = (datetime)((long)s.t + (long)InpHorizonHours * 3600);
   SymbolSelect(s.sym, true);
   int tsec = PeriodSeconds(InpTrailTF);
   datetime cs = iTime(s.sym, InpTrailTF, iBarShift(s.sym, InpTrailTF, s.t));   // trail candle holding the entry
   if(cs <= 0) cs = (datetime)((long)s.t - (long)s.t % tsec);
   MqlRates b[];
   int n = CopyRates(s.sym, InpPriceTF, cs, (horizon < now ? horizon : now), b);
   if(n <= 0 || !SeriesInfoInteger(s.sym, InpPriceTF, SERIES_SYNCHRONIZED))
   {
      s.tries++;
      if(s.tries > 30 && horizon < now) { s.out[0] = OUT_NODATA; s.out[1] = OUT_NODATA; s.closed = true; return true; }
      return false;   // history still loading: try again later
   }
   double point = SymbolInfoDouble(s.sym, SYMBOL_POINT);
   double buf = InpTrailBufferATR * TrailATR(s.sym, s.t);
   int side = s.side;
   bool done[2] = {false, false};
   double sl = s.stop;
   bool be_done = false, trailing = false;
   double mfe = 0, mae = 0;
   datetime candle = 0, next_candle = 0;
   double run_lo = DBL_MAX, run_hi = -DBL_MAX, prev_lo = DBL_MAX, prev_hi = -DBL_MAX;
   double last_close = s.entry;
   datetime last_t = s.t;
   for(int k = 0; k < n; k++)
   {
      double spr = (side == -1 ? b[k].spread * point : 0);   // sells exit on the ask
      double hi = b[k].high + spr, lo = b[k].low + spr;
      // the trail candle (current one plus InpTrailBars-1 closed ones)
      if(b[k].time >= next_candle)
      {
         int sh = iBarShift(s.sym, InpTrailTF, b[k].time);
         candle = iTime(s.sym, InpTrailTF, sh);
         if(candle <= 0) candle = (datetime)((long)b[k].time - (long)b[k].time % tsec);
         next_candle = candle + tsec;
         run_lo = DBL_MAX; run_hi = -DBL_MAX; prev_lo = DBL_MAX; prev_hi = -DBL_MAX;
         for(int j = 1; j < InpTrailBars; j++)
         {
            prev_lo = MathMin(prev_lo, iLow(s.sym, InpTrailTF, sh + j));
            prev_hi = MathMax(prev_hi, iHigh(s.sym, InpTrailTF, sh + j));
         }
      }
      run_lo = MathMin(run_lo, lo);
      run_hi = MathMax(run_hi, hi);
      if(b[k].time <= s.t) continue;   // before (or the bar of) the entry: only builds the trail candle
      double fav = (side == 1 ? hi - s.entry : s.entry - lo) / risk;
      double adv = (side == 1 ? lo - s.entry : s.entry - hi) / risk;
      if(!(done[0] && done[1])) { mfe = MathMax(mfe, fav); mae = MathMin(mae, adv); }
      // Fixed: Target R or stop
      if(!done[1])
      {
         if(adv <= -1.0)               { CloseLeg(s, 1, OUT_STOP, -1.0, b[k].time, s.stop); done[1] = true; }
         else if(fav >= s.targetR)     { CloseLeg(s, 1, OUT_TARGET, s.targetR, b[k].time, s.target > 0 ? s.target : s.entry + side * s.targetR * risk); done[1] = true; }
      }
      // Your rules: stop -> breakeven at BE R -> trail from Target R
      if(!done[0])
      {
         bool hit = (side == 1 ? lo <= sl : hi >= sl);
         if(hit)
         {
            double r = side * (sl - s.entry) / risk;
            int out = (trailing && r > 0.01 ? OUT_TRAIL : (be_done && MathAbs(r) <= 0.01 ? OUT_BE : (r > 0.01 ? OUT_TRAIL : OUT_STOP)));
            CloseLeg(s, 0, out, r, b[k].time, sl);
            done[0] = true;
         }
         else
         {
            // changes apply from the next bar
            if(!be_done && fav >= InpBreakevenR) { be_done = true; if(side * (s.entry - sl) > 0) sl = s.entry; }
            if(fav >= s.targetR) trailing = true;
            if(trailing)
            {
               double lvl = (side == 1 ? MathMin(run_lo, prev_lo) - buf : MathMax(run_hi, prev_hi) + buf);
               bool better = (side == 1 ? lvl > sl : lvl < sl);
               bool profit = (side == 1 ? lvl > s.entry : lvl < s.entry);
               if(better && profit) sl = lvl;
            }
         }
      }
      last_close = b[k].close + spr;
      last_t = b[k].time;
      if(done[0] && done[1]) break;
   }
   s.mfe = NormalizeDouble(mfe, 2);
   s.mae = NormalizeDouble(mae, 2);
   bool window_done = (horizon <= now);
   double r_now = side * (last_close - s.entry) / risk;
   for(int m = 0; m < 2; m++)
      if(!done[m])
      {
         if(window_done) { CloseLeg(s, m, OUT_TIMEOUT, r_now, last_t, last_close); done[m] = true; }
         else            { s.out[m] = OUT_OPEN; s.r[m] = NormalizeDouble(r_now, 2); }
      }
   s.closed = (done[0] && done[1]);
   return true;
}

// Scores up to `budget` setups that are not closed yet; returns true if any changed.
bool ScoreSome(const int budget)
{
   bool changed = false;
   int used = 0;
   for(int k = N - 1; k >= 0 && used < budget; k--)
   {
      int i = (ArraySize(Ord) == N ? Ord[k] : k);
      if(S[i].closed) continue;
      int o0 = S[i].out[0], o1 = S[i].out[1];
      double r0 = S[i].r[0], r1 = S[i].r[1];
      if(ScoreOne(S[i]) && (S[i].closed || o0 != S[i].out[0] || o1 != S[i].out[1] || r0 != S[i].r[0] || r1 != S[i].r[1]))
         changed = true;
      used++;
   }
   return changed;
}

void WriteResults()
{
   if(!InpWriteResults || MQLInfoInteger(MQL_TESTER) || N == 0) return;
   int h = FileOpen("gbsys\\timemachine\\results.tmp", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE) return;
   FileWriteString(h, "time,symbol,side,source,entry,stop,target,target_r,rules_outcome,rules_r,rules_exit,fixed_outcome,fixed_r,best_r,worst_r\r\n");
   for(int k = 0; k < N; k++)
   {
      int i = Ord[k];
      int d = S[i].digits;
      FileWriteString(h, IntegerToString((long)S[i].t) + "," + S[i].sym + "," + Side(S[i].side) + "," + S[i].source + "," +
                         DoubleToString(S[i].entry, d) + "," + DoubleToString(S[i].stop, d) + "," + DoubleToString(S[i].target, d) + "," +
                         DoubleToString(S[i].targetR, 2) + "," + OutName(S[i].out[0]) + "," + DoubleToString(S[i].r[0], 2) + "," +
                         IntegerToString((long)S[i].exit_t[0]) + "," + OutName(S[i].out[1]) + "," + DoubleToString(S[i].r[1], 2) + "," +
                         DoubleToString(S[i].mfe, 2) + "," + DoubleToString(S[i].mae, 2) + "\r\n");
   }
   FileClose(h);
   FileMove("gbsys\\timemachine\\results.tmp", FILE_COMMON, "gbsys\\timemachine\\results.csv", FILE_COMMON | FILE_REWRITE);
}

//+------------------------------------------------------------------+
//| Statistics                                                       |
//+------------------------------------------------------------------+
void StatReset(TMStat &st)
{
   st.n = 0; st.win = 0; st.loss = 0; st.flat = 0;
   st.sum = 0; st.gw = 0; st.gl = 0; st.best = 0; st.worst = 0; st.mfe = 0; st.mae = 0;
}
void StatAdd(TMStat &st, const double r, const double mfe, const double mae)
{
   if(st.n == 0) { st.best = r; st.worst = r; }
   st.n++; st.sum += r; st.mfe += mfe; st.mae += mae;
   st.best = MathMax(st.best, r); st.worst = MathMin(st.worst, r);
   if(r > 0.01) { st.win++; st.gw += r; }
   else if(r < -0.01) { st.loss++; st.gl -= r; }
   else st.flat++;
}
string WinPct(const TMStat &st) { return st.n > 0 ? StringFormat("%.0f%%", 100.0 * st.win / st.n) : "-"; }
string AvgR(const TMStat &st)   { return st.n > 0 ? StringFormat("%+.2f", st.sum / st.n) : "-"; }
string PF(const TMStat &st)     { return st.gl > 0 ? StringFormat("%.2f", st.gw / st.gl) : (st.gw > 0 ? "inf" : "-"); }

//+------------------------------------------------------------------+
//| Drawing                                                          |
//+------------------------------------------------------------------+
string Lines[];
color  LineColors[];
int    LineCount = 0;
int    ButtonRow = -1;

void Add(const string text, const color c)
{
   ArrayResize(Lines, LineCount + 1, 64);
   ArrayResize(LineColors, LineCount + 1, 64);
   Lines[LineCount] = text; LineColors[LineCount] = c;
   LineCount++;
}

void Label(const string name, const int x, const int y, const string text, const color c, const int size, const string font)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 10);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, name, OBJPROP_TEXT, text == "" ? " " : text);
   ObjectSetString(0, name, OBJPROP_FONT, font);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, c);
}

void Button(const string name, const int x, const int y, const int w, const string text)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 11);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, LineH + 4);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, "Segoe UI");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, InpFontSize);
   ObjectSetInteger(0, name, OBJPROP_COLOR, InpTextColor);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, InpBorderColor);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, InpMutedColor);
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
}

void BuildNav()
{
   ArrayResize(Nav, 0);
   NavCount = 0;
   for(int k = 0; k < N; k++)
   {
      int i = Ord[k];
      if(!NavAll && S[i].sym != _Symbol) continue;
      ArrayResize(Nav, NavCount + 1, 256);
      Nav[NavCount++] = i;
   }
}
int NavPos()
{
   for(int k = 0; k < NavCount; k++) if(Nav[k] == Sel) return k;
   return -1;
}

void BuildLines()
{
   LineCount = 0;
   ButtonRow = -1;
   TMStat rules, fixed, buys, sells;
   StatReset(rules); StatReset(fixed); StatReset(buys); StatReset(sells);
   int live = 0, tester = 0, open = 0, nodata = 0, total = 0;
   datetime first = 0, last = 0;
   string syms[]; int nsym = 0;
   for(int k = 0; k < N; k++)
   {
      int i = Ord[k];
      if(!InScope(i)) continue;
      total++;
      if(S[i].source == "tester") tester++; else live++;
      if(first == 0) first = S[i].t;
      last = S[i].t;
      if(S[i].out[0] == OUT_NODATA) { nodata++; continue; }
      if(S[i].out[0] == OUT_OPEN) { open++; continue; }
      StatAdd(rules, S[i].r[0], S[i].mfe, S[i].mae);
      if(S[i].out[1] != OUT_OPEN && S[i].out[1] != OUT_NODATA) StatAdd(fixed, S[i].r[1], S[i].mfe, S[i].mae);
      if(S[i].side == 1) StatAdd(buys, S[i].r[InpExit], S[i].mfe, S[i].mae);
      else               StatAdd(sells, S[i].r[InpExit], S[i].mfe, S[i].mae);
      bool seen = false;
      for(int j = 0; j < nsym; j++) if(syms[j] == S[i].sym) { seen = true; break; }
      if(!seen) { ArrayResize(syms, nsym + 1); syms[nsym++] = S[i].sym; }
   }

   Add("TIME MACHINE  -  GoldBug Ultimate 2" + (InpScope == TM_SCOPE_CHART ? "  (" + _Symbol + ")" : ""), InpAccentColor);
   if(total == 0)
   {
      Add("No Ready setups yet.", InpTextColor);
      Add("Live: keep GoldBug gbsys on a chart; it logs each Ready setup.", InpMutedColor);
      Add("History: run GB_TimeMachine in the Strategy Tester", InpMutedColor);
      Add("(visual mode, 1 minute OHLC) over past months.", InpMutedColor);
      if(Status != "") Add(Status, InpLossColor);
      return;
   }
   Add(StringFormat("%d setups (%d live, %d tester)  %d open%s", total, live, tester, open,
                    nodata > 0 ? StringFormat(", %d no data", nodata) : ""), InpTextColor);
   Add(TimeToString(first, TIME_DATE) + " to " + TimeToString(last, TIME_DATE) + StringFormat("   horizon %dh", InpHorizonHours), InpMutedColor);
   Add("", InpTextColor);
   Add(Pad("Exit model", 20) + LPad("Trades", 7) + LPad("Win", 6) + LPad("Avg R", 8) + LPad("Total", 8) + LPad("PF", 6), InpMutedColor);
   string rules_name = StringFormat("Your rules BE%.0fR", InpBreakevenR);
   Add(Pad(rules_name, 20) + LPad(IntegerToString(rules.n), 7) + LPad(WinPct(rules), 6) + LPad(AvgR(rules), 8) +
       LPad(StringFormat("%+.1f", rules.sum), 8) + LPad(PF(rules), 6), rules.sum >= 0 ? InpWinColor : InpLossColor);
   Add(Pad("Fixed target", 20) + LPad(IntegerToString(fixed.n), 7) + LPad(WinPct(fixed), 6) + LPad(AvgR(fixed), 8) +
       LPad(StringFormat("%+.1f", fixed.sum), 8) + LPad(PF(fixed), 6), fixed.sum >= 0 ? InpWinColor : InpLossColor);
   Add(StringFormat("Trail: %d x %s candle, from Target R. Breakevens: %d", InpTrailBars, TfName(InpTrailTF), rules.flat), InpMutedColor);
   if(rules.n > 0)
      Add(StringFormat("Best %+.2fR  Worst %+.2fR  Avg run-up %+.2fR  Avg dip %+.2fR",
                       rules.best, rules.worst, rules.mfe / rules.n, rules.mae / rules.n), InpTextColor);
   Add("Buys  " + IntegerToString(buys.n) + "  win " + WinPct(buys) + "  avg " + AvgR(buys) +
       "    Sells  " + IntegerToString(sells.n) + "  win " + WinPct(sells) + "  avg " + AvgR(sells), InpTextColor);

   // by symbol, sorted by total R of the headline model
   if(nsym > 0)
   {
      Add("", InpTextColor);
      Add(Pad("By symbol (" + (InpExit == TM_EXIT_MANAGED ? "your rules" : "fixed") + ")", 20) + LPad("Trades", 7) + LPad("Win", 6) +
          LPad("Avg R", 8) + LPad("Total", 8), InpMutedColor);
      double tot[]; ArrayResize(tot, nsym);
      TMStat st[]; ArrayResize(st, nsym);
      for(int j = 0; j < nsym; j++) StatReset(st[j]);
      for(int k = 0; k < N; k++)
      {
         int i = Ord[k];
         if(!InScope(i) || !Usable(i)) continue;
         for(int j = 0; j < nsym; j++) if(syms[j] == S[i].sym) { StatAdd(st[j], S[i].r[InpExit], S[i].mfe, S[i].mae); break; }
      }
      for(int j = 0; j < nsym; j++) tot[j] = st[j].sum;
      int order[]; ArrayResize(order, nsym);
      for(int j = 0; j < nsym; j++) order[j] = j;
      for(int a = 1; a < nsym; a++)
      {
         int v = order[a], b = a - 1;
         while(b >= 0 && tot[order[b]] < tot[v]) { order[b + 1] = order[b]; b--; }
         order[b + 1] = v;
      }
      int rows = (InpSymbolRows < 1 ? 1 : InpSymbolRows);
      if(rows > nsym) rows = nsym;
      for(int a = 0; a < rows; a++)
      {
         int j = order[a];
         Add(Pad(syms[j], 20) + LPad(IntegerToString(st[j].n), 7) + LPad(WinPct(st[j]), 6) + LPad(AvgR(st[j]), 8) +
             LPad(StringFormat("%+.1f", st[j].sum), 8), st[j].sum >= 0 ? InpWinColor : InpLossColor);
      }
      if(nsym > rows) Add(StringFormat("... %d more symbols in results.csv", nsym - rows), InpMutedColor);
   }

   // step-through
   Add("", InpTextColor);
   ButtonRow = LineCount;
   Add("", InpTextColor);   // the buttons sit on this row
   int pos = NavPos();
   if(Sel < 0 || pos < 0)
   {
      Add(NavCount > 0 ? StringFormat("%d setups to step through. Press Latest.", NavCount)
                       : "No setups on " + _Symbol + " yet. Press All.", InpMutedColor);
      return;
   }
   int i = Sel, d = S[i].digits;
   Add(StringFormat("#%d of %d   %s %s   %s", pos + 1, NavCount, S[i].sym, Side(S[i].side), TimeToString(S[i].t, TIME_DATE | TIME_MINUTES)),
       InpAccentColor);
   Add("Entry " + DoubleToString(S[i].entry, d) + "  Stop " + DoubleToString(S[i].stop, d) + "  Target " +
       DoubleToString(S[i].target, d) + StringFormat(" (%.1fR)", S[i].targetR), InpTextColor);
   for(int m = 0; m < 2; m++)
   {
      string nm = (m == 0 ? "Your rules" : "Fixed     ");
      string tx = nm + ": " + OutName(S[i].out[m]) + " " + RText(S[i].r[m]);
      if(S[i].exit_t[m] > 0) tx += "  at " + TimeToString(S[i].exit_t[m], TIME_DATE | TIME_MINUTES);
      color c = (S[i].out[m] == OUT_OPEN || S[i].out[m] == OUT_NODATA ? InpMutedColor : (S[i].r[m] > 0.01 ? InpWinColor : (S[i].r[m] < -0.01 ? InpLossColor : InpTextColor)));
      Add(tx, c);
   }
   Add(StringFormat("Best %+.2fR  Worst %+.2fR  Trigger %s  Source %s", S[i].mfe, S[i].mae, S[i].trigger, S[i].source), InpMutedColor);
   if(S[i].sym != _Symbol) Add("Press Open chart to see it on " + S[i].sym + ".", InpMutedColor);
}

void DrawPanel()
{
   BuildNav();
   BuildLines();
   LineH = (int)MathRound(InpFontSize * 1.75);
   PanelW = (int)MathRound(InpFontSize * 49);
   int pad = 8;
   int h = pad * 2 + LineCount * LineH;
   string bg = TM_PFX + "BG";
   if(ObjectFind(0, bg) < 0)
   {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, bg, OBJPROP_ZORDER, 9);
   }
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, InpPanelX);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, InpPanelY);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, PanelW);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, InpBgColor);
   ObjectSetInteger(0, bg, OBJPROP_COLOR, InpBorderColor);
   for(int k = 0; k < LineCount; k++)
      Label(TM_PFX + "L" + IntegerToString(k), InpPanelX + pad, InpPanelY + pad + k * LineH, Lines[k], LineColors[k],
            InpFontSize, k == 0 ? "Segoe UI Semibold" : "Consolas");
   for(int k = LineCount; k < 80; k++) ObjectDelete(0, TM_PFX + "L" + IntegerToString(k));
   string names[] = {"PREV", "NEXT", "LATEST", "SCOPE", "OPEN"};
   if(ButtonRow >= 0)
   {
      int y = InpPanelY + pad + ButtonRow * LineH - 2;
      int x = InpPanelX + pad, w = (PanelW - pad * 2 - 16) / 5;
      Button(TM_PFX + "PREV", x, y, w, "< Prev");                     x += w + 4;
      Button(TM_PFX + "NEXT", x, y, w, "Next >");                     x += w + 4;
      Button(TM_PFX + "LATEST", x, y, w, "Latest");                   x += w + 4;
      Button(TM_PFX + "SCOPE", x, y, w, NavAll ? "All" : _Symbol);    x += w + 4;
      if(Sel >= 0 && S[Sel].sym != _Symbol) Button(TM_PFX + "OPEN", x, y, w, "Open chart");
      else ObjectDelete(0, TM_PFX + "OPEN");
   }
   else
      for(int k = 0; k < 5; k++) ObjectDelete(0, TM_PFX + names[k]);
   DrawMarkers();
   DrawSelected();
   ChartRedraw();
}

void DrawMarkers()
{
   ObjectsDeleteAll(0, TM_PFX + "M_");
   if(!InpDrawMarkers) return;
   for(int i = 0; i < N; i++)
   {
      if(S[i].sym != _Symbol) continue;
      string name = TM_PFX + "M_" + IntegerToString(i);
      ObjectCreate(0, name, S[i].side == 1 ? OBJ_ARROW_BUY : OBJ_ARROW_SELL, 0, S[i].t, S[i].entry);
      int m = InpExit;
      color c = (S[i].out[m] == OUT_OPEN || S[i].out[m] == OUT_NODATA ? InpMutedColor : (S[i].r[m] > 0.01 ? InpWinColor : (S[i].r[m] < -0.01 ? InpLossColor : InpTextColor)));
      ObjectSetInteger(0, name, OBJPROP_COLOR, c);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetString(0, name, OBJPROP_TOOLTIP, "Time Machine: " + Side(S[i].side) + " " + TimeToString(S[i].t, TIME_DATE | TIME_MINUTES) +
                      " | your rules " + OutName(S[i].out[0]) + " " + RText(S[i].r[0]) + " | fixed " + OutName(S[i].out[1]) + " " + RText(S[i].r[1]));
   }
}

void Seg(const string name, const datetime t1, const datetime t2, const double p, const color c, const ENUM_LINE_STYLE style, const string tip)
{
   ObjectCreate(0, name, OBJ_TREND, 0, t1, p, t2, p);
   ObjectSetInteger(0, name, OBJPROP_COLOR, c);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, tip);
}

void DrawSelected()
{
   ObjectsDeleteAll(0, TM_PFX + "S_");
   if(Sel < 0 || Sel >= N || S[Sel].sym != _Symbol) return;
   int i = Sel, d = S[i].digits;
   datetime t2 = (S[i].exit_t[0] > S[i].exit_t[1] ? S[i].exit_t[0] : S[i].exit_t[1]);
   if(t2 <= S[i].t)
   {
      datetime hz = (datetime)((long)S[i].t + (long)InpHorizonHours * 3600);
      t2 = (TimeCurrent() < hz ? TimeCurrent() : hz);
   }
   double risk = MathAbs(S[i].entry - S[i].stop);
   double tgt = (S[i].target > 0 ? S[i].target : S[i].entry + S[i].side * S[i].targetR * risk);
   double be = S[i].entry + S[i].side * InpBreakevenR * risk;
   Seg(TM_PFX + "S_E", S[i].t, t2, S[i].entry, InpTextColor, STYLE_SOLID, "Entry " + DoubleToString(S[i].entry, d));
   Seg(TM_PFX + "S_SL", S[i].t, t2, S[i].stop, InpLossColor, STYLE_SOLID, "Stop " + DoubleToString(S[i].stop, d));
   Seg(TM_PFX + "S_TP", S[i].t, t2, tgt, InpWinColor, STYLE_SOLID, StringFormat("Target %.1fR (trail from here) ", S[i].targetR) + DoubleToString(tgt, d));
   Seg(TM_PFX + "S_BE", S[i].t, t2, be, InpMutedColor, STYLE_DOT, StringFormat("Breakeven at %.1fR ", InpBreakevenR) + DoubleToString(be, d));
   string mk = TM_PFX + "S_IN";
   ObjectCreate(0, mk, OBJ_ARROW, 0, S[i].t, S[i].entry);
   ObjectSetInteger(0, mk, OBJPROP_ARROWCODE, S[i].side == 1 ? 233 : 234);
   ObjectSetInteger(0, mk, OBJPROP_COLOR, InpAccentColor);
   ObjectSetInteger(0, mk, OBJPROP_WIDTH, 3);
   ObjectSetInteger(0, mk, OBJPROP_ANCHOR, S[i].side == 1 ? ANCHOR_TOP : ANCHOR_BOTTOM);
   ObjectSetInteger(0, mk, OBJPROP_HIDDEN, true);
   for(int m = 0; m < 2; m++)
   {
      if(S[i].exit_t[m] <= 0) continue;
      string ex = TM_PFX + "S_X" + IntegerToString(m);
      ObjectCreate(0, ex, OBJ_ARROW_RIGHT_PRICE, 0, S[i].exit_t[m], S[i].exit_px[m]);
      ObjectSetInteger(0, ex, OBJPROP_COLOR, S[i].r[m] > 0.01 ? InpWinColor : (S[i].r[m] < -0.01 ? InpLossColor : InpTextColor));
      ObjectSetInteger(0, ex, OBJPROP_HIDDEN, true);
      string tx = TM_PFX + "S_T" + IntegerToString(m);
      ObjectCreate(0, tx, OBJ_TEXT, 0, S[i].exit_t[m], S[i].exit_px[m]);
      ObjectSetString(0, tx, OBJPROP_TEXT, (m == 0 ? "  rules " : "  fixed ") + OutName(S[i].out[m]) + " " + RText(S[i].r[m]));
      ObjectSetInteger(0, tx, OBJPROP_COLOR, S[i].r[m] > 0.01 ? InpWinColor : (S[i].r[m] < -0.01 ? InpLossColor : InpTextColor));
      ObjectSetInteger(0, tx, OBJPROP_FONTSIZE, InpFontSize);
      ObjectSetInteger(0, tx, OBJPROP_ANCHOR, m == 0 ? ANCHOR_LEFT_LOWER : ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, tx, OBJPROP_HIDDEN, true);
   }
}

void GoTo(const int i)
{
   Sel = i;
   if(Sel < 0) return;
   GlobalVariableSet(TM_PFX + "T_" + IntegerToString(ChartID()), (double)S[Sel].t);
   GlobalVariableSet(TM_PFX + "D_" + IntegerToString(ChartID()), (double)S[Sel].side);
   if(S[Sel].sym == _Symbol && !MQLInfoInteger(MQL_TESTER))
   {
      ChartSetInteger(0, CHART_AUTOSCROLL, false);
      int shift = iBarShift(_Symbol, _Period, S[Sel].t);
      int visible = (int)ChartGetInteger(0, CHART_VISIBLE_BARS);
      ChartNavigate(0, CHART_END, -shift + visible / 2);
   }
}

void RestoreSelection()
{
   string kt = TM_PFX + "T_" + IntegerToString(ChartID()), kd = TM_PFX + "D_" + IntegerToString(ChartID());
   if(!GlobalVariableCheck(kt)) return;
   datetime t = (datetime)(long)GlobalVariableGet(kt);
   int side = (int)GlobalVariableGet(kd);
   for(int i = 0; i < N; i++)
      if(S[i].sym == _Symbol && S[i].t == t && S[i].side == side) { GoTo(i); return; }
}

//+------------------------------------------------------------------+
//| Work loop                                                        |
//+------------------------------------------------------------------+
void Work(const int budget)
{
   RecordFromBuffers();
   bool loaded = LoadJournal();
   bool restore = (loaded && Sel < 0);
   bool scored = ScoreSome(budget);
   if(restore) RestoreSelection();
   if(loaded || scored) { Dirty = true; WriteResults(); }
   if(Dirty) { DrawPanel(); Dirty = false; }
}

int OnInit()
{
   IndicatorSetString(INDICATOR_SHORTNAME, "GB Time Machine");
   FolderCreate("gbsys", FILE_COMMON);
   FolderCreate("gbsys\\timemachine", FILE_COMMON);
   if(InpHorizonHours < 1 || InpTrailBars < 1 || InpBreakevenR <= 0) { Print("GB Time Machine: check the scoring inputs."); return INIT_PARAMETERS_INCORRECT; }
   if(MQLInfoInteger(MQL_TESTER)) FindGoldBug();   // the tester must load GoldBug for it to run at all
   if(!MQLInfoInteger(MQL_TESTER)) EventSetTimer(2);
   Dirty = true;
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   if(GBHandle != INVALID_HANDLE) IndicatorRelease(GBHandle);
   ObjectsDeleteAll(0, TM_PFX);
   ChartRedraw();
}

void OnTimer()
{
   Work(40);
}

int OnCalculate(const int rates_total, const int prev_calculated, const datetime &time[], const double &open[],
                const double &high[], const double &low[], const double &close[], const long &tick_volume[],
                const long &volume[], const int &spread[])
{
   if(MQLInfoInteger(MQL_TESTER))
   {
      // keep GoldBug ticking (it logs the setups) and refresh the panel once a simulated minute
      if(GBHandle != INVALID_HANDLE) { double v[1]; CopyBuffer(GBHandle, 35, 0, 1, v); }
      datetime now = TimeCurrent();
      if(now - LastWork >= 60) { LastWork = now; Work(20); }
   }
   else if(prev_calculated == 0)
      Work(40);
   return rates_total;
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id != CHARTEVENT_OBJECT_CLICK || StringFind(sparam, TM_PFX) != 0) return;
   ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
   BuildNav();
   int pos = NavPos();
   int prev = (pos < 0 ? NavCount - 1 : (pos > 0 ? pos - 1 : 0));
   int next = (pos < 0 ? NavCount - 1 : (pos < NavCount - 1 ? pos + 1 : NavCount - 1));
   if(sparam == TM_PFX + "PREV")        { if(NavCount > 0) GoTo(Nav[prev]); }
   else if(sparam == TM_PFX + "NEXT")   { if(NavCount > 0) GoTo(Nav[next]); }
   else if(sparam == TM_PFX + "LATEST") { if(NavCount > 0) GoTo(Nav[NavCount - 1]); }
   else if(sparam == TM_PFX + "SCOPE")  { NavAll = !NavAll; BuildNav(); if(NavPos() < 0) Sel = -1; }
   else if(sparam == TM_PFX + "OPEN")
   {
      if(Sel >= 0 && S[Sel].sym != _Symbol)
      {
         GlobalVariableSet(TM_PFX + "T_" + IntegerToString(ChartID()), (double)S[Sel].t);
         GlobalVariableSet(TM_PFX + "D_" + IntegerToString(ChartID()), (double)S[Sel].side);
         ChartSetSymbolPeriod(0, S[Sel].sym, _Period);   // reloads this indicator; the selection is restored
         return;
      }
   }
   else if(StringFind(sparam, TM_PFX + "M_") == 0)
   {
      int i = (int)StringToInteger(StringSubstr(sparam, StringLen(TM_PFX + "M_")));
      if(i >= 0 && i < N) GoTo(i);
   }
   DrawPanel();
}
//+------------------------------------------------------------------+
