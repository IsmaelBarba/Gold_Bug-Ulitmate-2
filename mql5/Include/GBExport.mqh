//+------------------------------------------------------------------+
//| GBExport.mqh - GoldBug Ultimate 2 -> trading system data export   |
//|                                                                  |
//| Writes every scanner row (not only the chart symbol) to          |
//|   <Common Files>\gbsys\snapshot.json                             |
//| once per refresh, so the Python engine and dashboard can read    |
//| the whole scanner without 23 iCustom copies of the indicator.    |
//|                                                                  |
//| HOW TO WIRE IT IN (two lines in the indicator, see               |
//| docs/INDICATOR_PATCH.md):                                        |
//|   1. Right after the closing brace of `void Snapshot()` add:     |
//|        #include <GBExport.mqh>                                   |
//|   2. In OnTimer, change `DrawPlan();Snapshot();` to              |
//|        `DrawPlan();Snapshot();GBExportAll();`                    |
//|   3. In OnTimer, after `EvaluateSetup(i,now);SetupReading state= |
//|      SetupRows[i];` add `GBJournalSetup(i,state);` (Time Machine)|
//|                                                                  |
//| This file only READS the indicator's globals. If the dashboard   |
//| changes, this is the one MQL file to update; the JSON schema     |
//| (schema = "gb.snapshot/1") is what the rest of the system uses.  |
//+------------------------------------------------------------------+
#ifndef GB_EXPORT_MQH
#define GB_EXPORT_MQH

input group "Trading system export"
input bool   InpExportEnabled = true;          // Write gbsys\snapshot.json (Common Files)
input int    InpExportEverySec = 2;            // Minimum seconds between writes

datetime GBExportLast = 0;

string GBJsonEscape(const string s)
{
   string out = s;
   StringReplace(out, "\\", "\\\\");
   StringReplace(out, "\"", "\\\"");
   StringReplace(out, "\r", " ");
   StringReplace(out, "\n", " ");
   StringReplace(out, "\t", " ");
   return out;
}
string GBJsonNum(const double v, const int digits)
{
   if(v == EMPTY_VALUE || v != v) return "null";
   return DoubleToString(v, digits);
}
string GBJsonStr(const string s) { return "\"" + GBJsonEscape(s) + "\""; }

void GBExportAll()
{
   if(!InpExportEnabled || MQLInfoInteger(MQL_TESTER)) return;
   datetime now = TimeLocal();
   if(GBExportLast != 0 && now - GBExportLast < InpExportEverySec) return;
   GBExportLast = now;

   string tmp = "gbsys\\snapshot.tmp";
   int h = FileOpen(tmp, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE) return;

   string tfs = "";
   for(int k = 0; k < SlotCount; k++) tfs += (k > 0 ? "," : "") + GBJsonStr(TFName(Config.tf[k]));

   FileWriteString(h, "{\"schema\":\"gb.snapshot/1\",");
   FileWriteString(h, "\"indicator\":\"GoldBug Ultimate 2\",\"version\":\"2.40\",");
   FileWriteString(h, "\"profile\":" + GBJsonStr(ProfileName()) + ",");
   FileWriteString(h, "\"server_time\":" + IntegerToString((long)TimeCurrent()) + ",");
   FileWriteString(h, "\"local_time\":" + IntegerToString((long)TimeLocal()) + ",");
   FileWriteString(h, "\"gmt_time\":" + IntegerToString((long)TimeGMT()) + ",");
   FileWriteString(h, "\"chart_symbol\":" + GBJsonStr(_Symbol) + ",");
   FileWriteString(h, "\"lock_timeframes\":[" + tfs + "],");
   FileWriteString(h, "\"settings\":{\"target_r\":" + DoubleToString(InpRRTargetR, 2) +
                      ",\"breakeven_r\":" + DoubleToString(InpRRBreakevenR, 2) +
                      ",\"trail_bars\":" + IntegerToString(InpTrailBars) +
                      ",\"stop_tf\":" + GBJsonStr(TFName(InpRRStopTF)) +
                      ",\"rearm_tf\":" + GBJsonStr(TFName(InpRearmTF)) +
                      ",\"m15_close_delay_sec\":" + IntegerToString(InpM15CloseDelaySec) +
                      ",\"week_open_chicago\":" + GBJsonStr(InpWeekOpenChicago) +
                      ",\"friday_close_ny\":" + GBJsonStr(InpFridayCloseNY) +
                      ",\"pause_start_chicago\":" + GBJsonStr(InpPauseStartChicago) +
                      ",\"pause_end_chicago\":" + GBJsonStr(InpPauseEndChicago) + "},");
   FileWriteString(h, "\"rows\":[");

   for(int i = 0; i < RowCount; i++)
   {
      string sym = Rows[i].Symbol();
      if(sym == "") continue;
      int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      string dirs = "", opps = "";
      for(int k = 0; k < SlotCount; k++)
      {
         dirs += (k > 0 ? "," : "") + IntegerToString(Rows[i].Direction(k));
         opps += (k > 0 ? "," : "") + IntegerToString(Rows[i].Opportunity(k));
      }
      string mpct = "null", color_code = "0", conflict = "false";
      BOPacket packet;
      if(GoldBug.Get(sym, packet))
      {
         mpct = "[";
         for(int k = 0; k < 5; k++)
            mpct += (k > 0 ? "," : "") + (packet.enabled[k] && packet.valid[k] ? DoubleToString(packet.pct[k], 1) : "null");
         mpct += "]";
         color_code = IntegerToString((int)BOClassify(packet));
         conflict = (BOClassify(packet) == BO_CONFLICT ? "true" : "false");
      }
      SetupReading s = SetupRows[i];
      string row = (i > 0 ? "," : "");
      row += "{\"symbol\":" + GBJsonStr(sym);
      row += ",\"digits\":" + IntegerToString(digits);
      row += ",\"bid\":" + GBJsonNum(SymbolInfoDouble(sym, SYMBOL_BID), digits);
      row += ",\"ask\":" + GBJsonNum(SymbolInfoDouble(sym, SYMBOL_ASK), digits);
      row += ",\"setup\":{\"state\":" + IntegerToString((int)s.state) +
             ",\"label\":" + GBJsonStr(SetupLabel(s.state)) +
             ",\"side\":" + IntegerToString(s.side) +
             ",\"reason\":" + GBJsonStr(s.reason) +
             ",\"trigger\":" + GBJsonStr(s.trigger) +
             ",\"brief\":" + GBJsonStr(s.brief) +
             ",\"event\":" + IntegerToString((long)s.event) +
             ",\"since\":" + IntegerToString((long)SetupSince[i]) +
             ",\"entry\":" + (s.entry > 0 ? GBJsonNum(s.entry, digits) : "null") +
             ",\"stop\":" + (s.entry > 0 ? GBJsonNum(s.stop, digits) : "null") +
             ",\"target\":" + (s.entry > 0 ? GBJsonNum(s.target, digits) : "null") + "}";
      row += ",\"locks\":{\"directions\":[" + dirs + "],\"opportunities\":[" + opps + "]" +
             ",\"full_opportunity\":" + IntegerToString(Rows[i].FullOpportunity()) +
             ",\"stage\":" + IntegerToString((int)Rows[i].Stage()) +
             ",\"bias\":" + IntegerToString(Rows[i].Bias()) +
             ",\"ready\":" + (Rows[i].Ready() ? "true" : "false") +
             ",\"full_signal_time\":" + IntegerToString((long)Rows[i].FullSignalTime()) + "}";
      row += ",\"matrix\":{\"pct\":" + mpct + ",\"color_code\":" + color_code + ",\"conflict\":" + conflict + "}";
      row += ",\"error\":" + GBJsonStr(Rows[i].Error()) + "}";
      FileWriteString(h, row);
   }
   FileWriteString(h, "]}");
   FileClose(h);
   // Atomic swap so readers never see a half-written file.
   FileMove(tmp, FILE_COMMON, "gbsys\\snapshot.json", FILE_COMMON | FILE_REWRITE);
}
// ---------------- Time Machine journal (GB_TimeMachine reads this) ----------------
// Appends one line per Ready setup, for every scanner symbol, to
//   <Common Files>\gbsys\timemachine\journal.csv
// Live it is tagged "live"; in the Strategy Tester it is tagged "tester",
// so a tester run over past months fills the Time Machine with history.
input group "Time Machine journal"
input bool   InpJournalReady = true;           // Log every Ready setup to gbsys\timemachine\journal.csv

int      GBJournalSide[64];
datetime GBJournalEvent[64];
bool     GBJournalInit = false;

void GBJournalAppend(const string line)
{
   FolderCreate("gbsys", FILE_COMMON);
   FolderCreate("gbsys\\timemachine", FILE_COMMON);
   int h = FileOpen("gbsys\\timemachine\\journal.csv",
                    FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE) return;
   if(FileSize(h) == 0)
      FileWriteString(h, "source,logged,symbol,side,event,entry,stop,target,digits,trigger,profile\r\n");
   FileSeek(h, 0, SEEK_END);
   FileWriteString(h, line + "\r\n");
   FileClose(h);
}

void GBJournalSetup(const int i, const SetupReading &s)
{
   if(!InpJournalReady || i < 0 || i >= 64) return;
   if(!GBJournalInit)
   {
      ArrayInitialize(GBJournalSide, 0);
      ArrayInitialize(GBJournalEvent, 0);
      GBJournalInit = true;
   }
   if(s.state != SETUP_CONFIRMED || s.side == 0 || s.entry <= 0 || s.stop <= 0)
   {
      if(GBJournalEvent[i] == 0) GBJournalSide[i] = 0;   // no event stamp: re-arm when Ready drops
      return;
   }
   if(GBJournalSide[i] == s.side && GBJournalEvent[i] == s.event) return;   // already logged
   GBJournalSide[i] = s.side;
   GBJournalEvent[i] = s.event;
   string sym = Rows[i].Symbol();
   if(sym == "") return;
   int d = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   string trig = s.trigger, prof = ProfileName();
   StringReplace(trig, ",", ";");
   StringReplace(prof, ",", ";");
   string src = (MQLInfoInteger(MQL_TESTER) ? "tester" : "live");
   GBJournalAppend(src + "," + IntegerToString((long)TimeCurrent()) + "," + sym + "," +
                   IntegerToString(s.side) + "," + IntegerToString((long)s.event) + "," +
                   DoubleToString(s.entry, d) + "," + DoubleToString(s.stop, d) + "," +
                   DoubleToString(s.target, d) + "," + IntegerToString(d) + "," + trig + "," + prof);
}

#endif
