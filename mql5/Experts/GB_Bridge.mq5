//+------------------------------------------------------------------+
//| GB_Bridge.mq5 - account bridge for the GoldBug trading system     |
//|                                                                  |
//| Writes to <Common Files>\gbsys\ :                                 |
//|   account.json   balance, equity, open positions, recent deals,  |
//|                  last stop-TF candles for every open symbol       |
//| Reads  <Common Files>\gbsys\cmd\*.cmd  (one order per file,      |
//|   key=value lines written by the Python engine) and answers in   |
//|   <Common Files>\gbsys\results\<id>.res                          |
//|                                                                  |
//| SAFETY: InpAllowTrading is false by default. With it off the EA  |
//| only reports; every command is answered "rejected: trading off". |
//| Algo Trading must also be enabled in the terminal.               |
//+------------------------------------------------------------------+
#property copyright "GoldBug trading system"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>

input group "Bridge"
input bool            InpAllowTrading   = false;        // Execute commands from the dashboard (off = read-only)
input long            InpMagic          = 240240;       // Magic number for system orders
input double          InpMaxLots        = 1.00;         // Hard cap per order, whatever the engine asks
input int             InpMaxSlippagePts = 20;           // Max deviation in points
input int             InpTimerSec       = 1;            // Poll / export interval
input int             InpDealsDays      = 120;          // Closed deals exported for the journal
input ENUM_TIMEFRAMES InpStopTF         = PERIOD_H2;    // Candles exported for the exit planner (indicator: InpRRStopTF)
input int             InpStopBars       = 10;           // How many of those candles per open symbol
input string          InpExtraSymbols   = "";           // Also export candles for these symbols (comma list)
input ENUM_TIMEFRAMES InpReplayTF       = PERIOD_M15;   // Bars for the time machine's odds (dashboard asks per symbol)
input int             InpReplayBars     = 3000;         // About 6 weeks of M15

CTrade Trade;

int OnInit()
{
   FolderCreate("gbsys", FILE_COMMON);
   FolderCreate("gbsys\\cmd", FILE_COMMON);
   FolderCreate("gbsys\\results", FILE_COMMON);
   FolderCreate("gbsys\\bars", FILE_COMMON);
   Trade.SetExpertMagicNumber(InpMagic);
   Trade.SetDeviationInPoints(InpMaxSlippagePts);
   if(!EventSetTimer(MathMax(1, InpTimerSec))) return INIT_FAILED;
   return INIT_SUCCEEDED;
}
void OnDeinit(const int reason) { EventKillTimer(); }
datetime LastBarsExport = 0;
void OnTimer()
{
   ProcessCommands();
   ExportAccount();
   if(TimeCurrent() - LastBarsExport >= 60) { ExportRequestedBars(); LastBarsExport = TimeCurrent(); }
}

//--- tiny helpers ---------------------------------------------------
string Esc(const string s)
{ string o = s; StringReplace(o, "\\", "\\\\"); StringReplace(o, "\"", "\\\""); StringReplace(o, "\n", " "); StringReplace(o, "\r", " "); return o; }
string Q(const string s) { return "\"" + Esc(s) + "\""; }
string N(const double v, const int d = 5) { return DoubleToString(v, d); }

string CandlesJson(const string sym)
{
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int got = CopyRates(sym, InpStopTF, 0, InpStopBars, r);
   if(got <= 0) return "[]";
   int d = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   string s = "[";
   for(int i = 0; i < got; i++)
      s += (i > 0 ? "," : "") + "[" + IntegerToString((long)r[i].time) + "," + N(r[i].open, d) + "," + N(r[i].high, d) + "," + N(r[i].low, d) + "," + N(r[i].close, d) + "]";
   return s + "]";
}

void ExportAccount()
{
   string tmp = "gbsys\\account.tmp";
   int h = FileOpen(tmp, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE) return;
   FileWriteString(h, "{\"schema\":\"gb.account/1\",");
   FileWriteString(h, "\"server_time\":" + IntegerToString((long)TimeCurrent()) + ",\"gmt_time\":" + IntegerToString((long)TimeGMT()) + ",");
   FileWriteString(h, "\"trading_allowed\":" + (InpAllowTrading && TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ? "true" : "false") + ",");
   FileWriteString(h, "\"magic\":" + IntegerToString(InpMagic) + ",\"stop_tf\":" + Q(StringSubstr(EnumToString(InpStopTF), 7)) + ",");
   FileWriteString(h, "\"account\":{\"login\":" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) +
                      ",\"currency\":" + Q(AccountInfoString(ACCOUNT_CURRENCY)) +
                      ",\"balance\":" + N(AccountInfoDouble(ACCOUNT_BALANCE), 2) +
                      ",\"equity\":" + N(AccountInfoDouble(ACCOUNT_EQUITY), 2) +
                      ",\"margin\":" + N(AccountInfoDouble(ACCOUNT_MARGIN), 2) +
                      ",\"free_margin\":" + N(AccountInfoDouble(ACCOUNT_MARGIN_FREE), 2) +
                      ",\"leverage\":" + IntegerToString(AccountInfoInteger(ACCOUNT_LEVERAGE)) + "},");

   // Open positions (all magics: manual trades count toward risk too)
   string syms = "," + InpExtraSymbols + ",";
   FileWriteString(h, "\"positions\":[");
   int total = PositionsTotal(), written = 0;
   for(int i = 0; i < total; i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      int d = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      if(StringFind(syms, "," + sym + ",") < 0) syms += sym + ",";
      string p = (written > 0 ? "," : "");
      p += "{\"ticket\":" + IntegerToString((long)t) + ",\"symbol\":" + Q(sym) +
           ",\"side\":" + (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? "1" : "-1") +
           ",\"volume\":" + N(PositionGetDouble(POSITION_VOLUME), 2) +
           ",\"open_price\":" + N(PositionGetDouble(POSITION_PRICE_OPEN), d) +
           ",\"price\":" + N(PositionGetDouble(POSITION_PRICE_CURRENT), d) +
           ",\"sl\":" + N(PositionGetDouble(POSITION_SL), d) +
           ",\"tp\":" + N(PositionGetDouble(POSITION_TP), d) +
           ",\"profit\":" + N(PositionGetDouble(POSITION_PROFIT), 2) +
           ",\"swap\":" + N(PositionGetDouble(POSITION_SWAP), 2) +
           ",\"open_time\":" + IntegerToString(PositionGetInteger(POSITION_TIME)) +
           ",\"magic\":" + IntegerToString(PositionGetInteger(POSITION_MAGIC)) +
           ",\"comment\":" + Q(PositionGetString(POSITION_COMMENT)) +
           ",\"tick_value\":" + N(SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE), 6) +
           ",\"tick_size\":" + N(SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE), 8) + "}";
      FileWriteString(h, p);
      written++;
   }
   FileWriteString(h, "],");

   // Symbol specs + stop-TF candles for open and extra symbols
   FileWriteString(h, "\"symbols\":{");
   string list[]; int n = StringSplit(syms, ',', list), w = 0;
   for(int i = 0; i < n; i++)
   {
      string sym = list[i]; StringTrimLeft(sym); StringTrimRight(sym);
      if(sym == "" || !SymbolSelect(sym, true)) continue;
      int d = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      FileWriteString(h, (w > 0 ? "," : "") + Q(sym) + ":{\"digits\":" + IntegerToString(d) +
         ",\"point\":" + N(SymbolInfoDouble(sym, SYMBOL_POINT), 8) +
         ",\"tick_value\":" + N(SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE), 6) +
         ",\"tick_size\":" + N(SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE), 8) +
         ",\"vol_min\":" + N(SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN), 2) +
         ",\"vol_step\":" + N(SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP), 2) +
         ",\"vol_max\":" + N(SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX), 2) +
         ",\"spread_points\":" + IntegerToString(SymbolInfoInteger(sym, SYMBOL_SPREAD)) +
         ",\"candles\":" + CandlesJson(sym) + "}");
      w++;
   }
   FileWriteString(h, "},");

   // Closed deals for the learning analyst / budget manager
   FileWriteString(h, "\"deals\":[");
   if(HistorySelect(TimeCurrent() - InpDealsDays * 86400, TimeCurrent() + 60))
   {
      int dn = HistoryDealsTotal(), dw = 0;
      for(int i = 0; i < dn; i++)
      {
         ulong t = HistoryDealGetTicket(i);
         if(t == 0) continue;
         long entry = HistoryDealGetInteger(t, DEAL_ENTRY);
         long type = HistoryDealGetInteger(t, DEAL_TYPE);
         if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL && type != DEAL_TYPE_BALANCE) continue;
         string sym = HistoryDealGetString(t, DEAL_SYMBOL);
         FileWriteString(h, (dw > 0 ? "," : "") + "{\"ticket\":" + IntegerToString((long)t) +
            ",\"position\":" + IntegerToString(HistoryDealGetInteger(t, DEAL_POSITION_ID)) +
            ",\"symbol\":" + Q(sym) + ",\"type\":" + IntegerToString(type) + ",\"entry\":" + IntegerToString(entry) +
            ",\"volume\":" + N(HistoryDealGetDouble(t, DEAL_VOLUME), 2) +
            ",\"price\":" + N(HistoryDealGetDouble(t, DEAL_PRICE), 6) +
            ",\"profit\":" + N(HistoryDealGetDouble(t, DEAL_PROFIT), 2) +
            ",\"commission\":" + N(HistoryDealGetDouble(t, DEAL_COMMISSION), 2) +
            ",\"swap\":" + N(HistoryDealGetDouble(t, DEAL_SWAP), 2) +
            ",\"sl\":" + N(HistoryDealGetDouble(t, DEAL_SL), 6) +
            ",\"time\":" + IntegerToString(HistoryDealGetInteger(t, DEAL_TIME)) +
            ",\"magic\":" + IntegerToString(HistoryDealGetInteger(t, DEAL_MAGIC)) +
            ",\"comment\":" + Q(HistoryDealGetString(t, DEAL_COMMENT)) + "}");
         dw++;
      }
   }
   FileWriteString(h, "]}");
   FileClose(h);
   FileMove(tmp, FILE_COMMON, "gbsys\\account.json", FILE_COMMON | FILE_REWRITE);
}

//--- command processing --------------------------------------------
string Val(string &keys[], string &vals[], const string k)
{ for(int i = 0; i < ArraySize(keys); i++) if(keys[i] == k) return vals[i]; return ""; }

void Answer(const string id, const bool ok, const string msg, const ulong ticket)
{
   int h = FileOpen("gbsys\\results\\" + id + ".res", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE) return;
   FileWriteString(h, "id=" + id + "\nok=" + (ok ? "1" : "0") + "\nticket=" + IntegerToString((long)ticket) +
                      "\nretcode=" + IntegerToString(Trade.ResultRetcode()) + "\nmessage=" + msg + "\ntime=" + IntegerToString((long)TimeCurrent()) + "\n");
   FileClose(h);
}

double NormalizeLots(const string sym, double lots)
{
   double step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP), vmin = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN), vmax = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   lots = MathMin(lots, InpMaxLots);
   if(step > 0) lots = MathFloor(lots / step) * step;
   if(lots < vmin) return 0;
   return MathMin(lots, vmax);
}

void Execute(const string file)
{
   int h = FileOpen("gbsys\\cmd\\" + file, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE) return;
   string keys[], vals[];
   while(!FileIsEnding(h))
   {
      string line = FileReadString(h);
      int eq = StringFind(line, "=");
      if(eq <= 0) continue;
      int n = ArraySize(keys); ArrayResize(keys, n + 1); ArrayResize(vals, n + 1);
      keys[n] = StringSubstr(line, 0, eq); vals[n] = StringSubstr(line, eq + 1);
   }
   FileClose(h);
   FileDelete("gbsys\\cmd\\" + file, FILE_COMMON);

   string id = Val(keys, vals, "id"), action = Val(keys, vals, "action"), sym = Val(keys, vals, "symbol");
   if(id == "") id = StringSubstr(file, 0, StringLen(file) - 4);
   if(!InpAllowTrading) { Answer(id, false, "rejected: trading off in GB_Bridge (InpAllowTrading=false)", 0); return; }
   // Stale commands are never executed.
   long created = StringToInteger(Val(keys, vals, "created_gmt"));
   if(created > 0 && TimeGMT() - created > 30) { Answer(id, false, "rejected: command older than 30 s", 0); return; }

   double sl = StringToDouble(Val(keys, vals, "sl")), tp = StringToDouble(Val(keys, vals, "tp"));
   string comment = Val(keys, vals, "comment");
   bool ok = false; ulong ticket = 0;
   if(action == "BUY" || action == "SELL")
   {
      if(!SymbolSelect(sym, true)) { Answer(id, false, "unknown symbol " + sym, 0); return; }
      double lots = NormalizeLots(sym, StringToDouble(Val(keys, vals, "volume")));
      if(lots <= 0) { Answer(id, false, "volume below broker minimum", 0); return; }
      if(sl <= 0) { Answer(id, false, "rejected: every system order needs a stop", 0); return; }
      ok = (action == "BUY" ? Trade.Buy(lots, sym, 0, sl, tp, comment) : Trade.Sell(lots, sym, 0, sl, tp, comment));
      ticket = Trade.ResultOrder();
   }
   else if(action == "MODIFY")
   {
      ticket = (ulong)StringToInteger(Val(keys, vals, "ticket"));
      ok = Trade.PositionModify(ticket, sl, tp);
   }
   else if(action == "CLOSE")
   {
      ticket = (ulong)StringToInteger(Val(keys, vals, "ticket"));
      double vol = StringToDouble(Val(keys, vals, "volume"));
      ok = (vol > 0 ? Trade.PositionClosePartial(ticket, vol) : Trade.PositionClose(ticket));
   }
   else { Answer(id, false, "unknown action " + action, 0); return; }
   Answer(id, ok, Trade.ResultRetcodeDescription(), ticket);
}

void ProcessCommands()
{
   string name;
   long finder = FileFindFirst("gbsys\\cmd\\*.cmd", name, FILE_COMMON);
   if(finder == INVALID_HANDLE) return;
   string files[];
   do { int n = ArraySize(files); ArrayResize(files, n + 1); files[n] = name; } while(FileFindNext(finder, name));
   FileFindClose(finder);
   for(int i = 0; i < ArraySize(files); i++) Execute(files[i]);
}

// The dashboard lists symbols in gbsys\bars_request.txt; answer with gbsys\bars\<SYM>.csv
// (time,open,high,low,close; oldest first). Used for the Monte Carlo odds.
void ExportRequestedBars()
{
   int h = FileOpen("gbsys\\bars_request.txt", FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE) return;
   string line = FileReadString(h);
   FileClose(h);
   string list[]; int n = StringSplit(line, ',', list);
   for(int i = 0; i < n && i < 20; i++)
   {
      string sym = list[i]; StringTrimLeft(sym); StringTrimRight(sym);
      if(sym == "" || !SymbolSelect(sym, true)) continue;
      MqlRates r[];
      int got = CopyRates(sym, InpReplayTF, 1, InpReplayBars, r); // closed bars only, oldest first
      if(got <= 0) continue;
      int d = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      string tmp = "gbsys\\bars\\" + sym + ".tmp";
      int f = FileOpen(tmp, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(f == INVALID_HANDLE) continue;
      for(int k = 0; k < got; k++)
         FileWriteString(f, IntegerToString((long)r[k].time) + "," + N(r[k].open, d) + "," + N(r[k].high, d) + "," + N(r[k].low, d) + "," + N(r[k].close, d) + "\n");
      FileClose(f);
      FileMove(tmp, FILE_COMMON, "gbsys\\bars\\" + sym + ".csv", FILE_COMMON | FILE_REWRITE);
   }
}
