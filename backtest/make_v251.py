"""Build GoldBug_Ultimate_2_v251.mq5 from v2.50.

v2.51 (Ismae, 2026-12-12): every v2.50 Matrix option switched on by default, and an
options bar on the chart dashboard that shows each one (on/off, its setting, how many
rows it is blocking right now) and turns it on or off with a click. Also adds Ismae's
B% Currency Strength meter (mql5/Indicators/BStrength_Meter.mq5) as a second meter.

Run: python backtest/make_v251.py   (paths are relative to the repo root)
"""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
src = root / "mql5/Indicators/GoldBug_Ultimate_2_v250.mq5"
dst = root / "mql5/Indicators/GoldBug_Ultimate_2_v251.mq5"
s = src.read_text(encoding="utf-8-sig")


def rep(old, new, count=1):
    global s
    n = s.count(old)
    if n != count:
        sys.exit(f"expected {count} of {old[:70]!r}, found {n}")
    s = s.replace(old, new)


# ---- runtime copies of the options the bar can switch (inputs are read-only in MQL5) ----
runtime = {"InpOrderFilter": "G_Order", "InpMinHeldBars": "G_MinHeld", "InpOnlyStrongest": "G_Strongest",
           "InpShowCurrencyMap": "G_ShowMap", "InpAlertOppositeBreak": "G_AlertOpp"}
lines = s.split("\n")
for i, ln in enumerate(lines):
    if ln.lstrip().startswith("input "):
        continue
    for a, b in runtime.items():
        ln = re.sub(r"\b" + a + r"\b", b, ln)
    lines[i] = ln
s = "\n".join(lines)

# ---- version ----
rep('#property version "2.50"', '#property version "2.51"')
rep('"GOLDBUG ULTIMATE 2.50 | "', '"GOLDBUG ULTIMATE 2.51 | "')
rep('\\"version\\":\\"2.50\\"', '\\"version\\":\\"2.51\\"')

# ---- every new option on by default ----
rep("input bool   InpQualityGate=false;", "input bool   InpQualityGate=true;")
rep("input GB_ORDER InpOrderFilter=SLOTORDER_ANY; // 2) Slot order (the test found no difference; info only by default)",
    "input GB_ORDER InpOrderFilter=SLOTORDER_HIGHER_LEADS; // 2) Slot order (v2.51: on; the test found no difference)")
rep("input GB_REGIME InpRegime=REGIME_OFF;  // 3) Market regime gate",
    "input GB_REGIME InpRegime=REGIME_RANGING; // 3) Market regime gate (v2.51: on, ranging = the side that tested better)")
rep("input int    InpMinHeldBars=0;         // 4) Matrix side must have held this many fastest-TF bars (0/1 = off; test: no gain)",
    "input int    InpMinHeldBars=2;         // 4) Matrix side must have held this many fastest-TF bars (0/1 = off; v2.51: 2; test: no gain)")
rep("input bool   InpOnlyStrongest=false;", "input bool   InpOnlyStrongest=true; ")
rep("input bool   InpCurrencyMapGate=false;", "input bool   InpCurrencyMapGate=true; ")
rep('''input bool   InpAlertOppositeBreak=true; // Add-on: alert an open trade when the Matrix breaks the other way (test: closing then helped every entry type)''',
    '''input bool   InpAlertOppositeBreak=true; // Add-on: alert an open trade when the Matrix breaks the other way (test: closing then helped every entry type)
input bool   InpShowOptionsBar=true;   // v2.51: options bar on the dashboard (click a button to switch that option)''')

# runtime state + preset
rep("GB_REGIME G_Regime=REGIME_OFF;",
    "GB_REGIME G_Regime=REGIME_OFF;\nGB_ORDER G_Order=SLOTORDER_ANY;int G_MinHeld=0;bool G_Strongest=false,G_ShowMap=true,G_AlertOpp=true;int OppNow=0;")
rep("   G_Xu=true;G_Quality=InpQualityGate;G_CurMap=InpCurrencyMapGate;G_Regime=InpRegime;",
    "   G_Xu=true;G_Quality=InpQualityGate;G_CurMap=InpCurrencyMapGate;G_Regime=InpRegime;\n"
    "   G_Order=InpOrderFilter;G_MinHeld=InpMinHeldBars;G_Strongest=InpOnlyStrongest;G_ShowMap=InpShowCurrencyMap;G_AlertOpp=InpAlertOppositeBreak;")
rep("   // ---- v2.50 Matrix improvements (each one off by default, or set by the preset) ----",
    "   // ---- v2.50 Matrix improvements (v2.51: all on by default; the options bar switches them) ----")

# opposite-break: track every open trade (for the bar's count), alert only when switched on
rep('''      if(send && G_AlertOpp)
      {
         int ms=MatrixSideNow(sym),against=(ms==(buy ? -1:1) ? 1:0);
         if(against==1 && Managed[at].opp==0)''', '''      {
         int ms=MatrixSideNow(sym),against=(ms==(buy ? -1:1) ? 1:0);OppNow+=against;
         if(send && G_AlertOpp && against==1 && Managed[at].opp==0)''')
rep("   TradeRReset();\n   if(!send && !InpUiTradeR)return;", "   TradeRReset();OppNow=0;\n   if(!send && !InpUiTradeR && !InpShowOptionsBar)return;")

# ---- options bar ----
bar = r'''// ---- v2.51 options bar: each v2.50 option, its setting, rows it blocks now; click to switch ----
#define OPT_N 8
string OptBrief(const int k)
{
   if(k==0)return "Weak breakout";if(k==1)return "Slot order";if(k==3)return "Not held yet";
   if(k==4)return "Not the strongest";if(k==5)return "Currency map";return "";
}
int OptBlocked(const int k)
{
   if(k==6)return -1;
   if(k==7)return OppNow;
   int n=0;
   for(int i=0;i<RowCount;i++)
   {
      if(SetupRows[i].state!=SETUP_BLOCKED)continue;
      string b=SetupRows[i].brief;
      if(k==2){if(StringFind(b,"Trending ")==0 || StringFind(b,"Ranging ")==0)n++;}
      else if(b==OptBrief(k))n++;
   }
   return n;
}
bool OptOn(const int k)
{
   if(k==0)return G_Quality;if(k==1)return G_Order!=SLOTORDER_ANY;if(k==2)return G_Regime!=REGIME_OFF;
   if(k==3)return G_MinHeld>1;if(k==4)return G_Strongest;if(k==5)return G_CurMap;if(k==6)return G_ShowMap;return G_AlertOpp;
}
string OptName(const int k)
{
   if(k==0)return "Quality >="+DoubleToString(InpQualityMin,2);
   if(k==1)return(G_Order==SLOTORDER_FAST_LEADS ? "Order: fast leads":(G_Order==SLOTORDER_HIGHER_LEADS ? "Order: slow leads":"Slot order"));
   if(k==2)return(G_Regime==REGIME_TRENDING ? TFName(InpRegimeTF)+" trending":(G_Regime==REGIME_RANGING ? TFName(InpRegimeTF)+" ranging":"Regime"));
   if(k==3)return "Held "+IntegerToString(MathMax(2,G_MinHeld))+" bars";
   if(k==4)return "Strongest only";
   if(k==5)return "Cur map >="+IntegerToString(InpCurrencyMapMin);
   if(k==6)return "Map display";
   return "Opp-break alert";
}
string OptTip(const int k)
{
   string t="";
   if(k==0)t="Breakout quality gate: distance past the box + last-hour move + tick volume must score at least the minimum. 6-year test: helped (with costs).";
   if(k==1)t="Slot order gate: which Matrix slot reached +/-99 first. Click cycles slower-leads, fast-leads, off. 6-year test: no difference.";
   if(k==2)t="Market regime gate on "+TFName(InpRegimeTF)+" ADX "+IntegerToString(InpRegimeADXPeriod)+" vs "+DoubleToString(InpRegimeADXLevel,0)+". Click cycles ranging, trending, off. Test: breakouts did worse in trends.";
   if(k==3)t="Matrix side must have held for N fastest-TF bars before Ready. 6-year test: no gain.";
   if(k==4)t="Only the strongest Ready breakout (by quality) per fastest-TF bar across the scanner. 6-year test: no gain.";
   if(k==5)t="Currency breakout map must back the trade: base minus quote net Matrix breakouts in the trade's direction.";
   if(k==6)t="Show B = net Matrix breakouts per currency in Currency Strength (display only).";
   if(k==7)t="Alert an open trade when the Matrix breaks the other way. 6-year test: closing there helped every entry type.";
   if(k!=6)t+=(k==7 ? " Number = open trades the Matrix is against now.":" Number = rows it is blocking now.");
   return t+" Click to switch.";
}
// Switches made on the bar survive a timeframe or symbol change of this chart;
// changing the inputs (or removing the indicator) starts again from the inputs.
string OptKey(){return "GB251_"+IntegerToString(ChartID())+"_";}
void OptSave()
{
   string p=OptKey();
   GlobalVariableSet(p+"q",G_Quality);GlobalVariableSet(p+"o",(double)G_Order);GlobalVariableSet(p+"r",(double)G_Regime);
   GlobalVariableSet(p+"h",G_MinHeld);GlobalVariableSet(p+"s",G_Strongest);GlobalVariableSet(p+"c",G_CurMap);
   GlobalVariableSet(p+"m",G_ShowMap);GlobalVariableSet(p+"a",G_AlertOpp);
}
void OptLoad()
{
   string p=OptKey();if(!GlobalVariableCheck(p+"q"))return;
   G_Quality=GlobalVariableGet(p+"q")!=0;G_Order=(GB_ORDER)(int)GlobalVariableGet(p+"o");G_Regime=(GB_REGIME)(int)GlobalVariableGet(p+"r");
   G_MinHeld=(int)GlobalVariableGet(p+"h");G_Strongest=GlobalVariableGet(p+"s")!=0;G_CurMap=GlobalVariableGet(p+"c")!=0;
   G_ShowMap=GlobalVariableGet(p+"m")!=0;G_AlertOpp=GlobalVariableGet(p+"a")!=0;
}
void OptForget(){GlobalVariablesDeleteAll(OptKey());}
void OptToggle(const int k)
{
   if(k==0)G_Quality=!G_Quality;
   if(k==1)G_Order=(G_Order==SLOTORDER_ANY ? SLOTORDER_HIGHER_LEADS:(G_Order==SLOTORDER_HIGHER_LEADS ? SLOTORDER_FAST_LEADS:SLOTORDER_ANY));
   if(k==2)G_Regime=(G_Regime==REGIME_OFF ? REGIME_RANGING:(G_Regime==REGIME_RANGING ? REGIME_TRENDING:REGIME_OFF));
   if(k==3)G_MinHeld=(G_MinHeld>1 ? 0:(int)MathMax(2,InpMinHeldBars));
   if(k==4)G_Strongest=!G_Strongest;
   if(k==5)G_CurMap=!G_CurMap;
   if(k==6)G_ShowMap=!G_ShowMap;
   if(k==7)G_AlertOpp=!G_AlertOpp;
   if(k==1)for(int i=0;i<64;i++)FreshRows[i].bar=0; // order needs deeper closed history
   OptSave();
}
void DrawOptionsBar(const int x,const int y,const int width)
{
   int label=96,gap=3,bw=(int)MathMax(60,(width-label-gap*OPT_N)/OPT_N);
   Text("OPT_HEAD","v2.50 options",x,y+5,clrSilver,8);
   for(int k=0;k<OPT_N;k++)
   {
      bool on=OptOn(k);int n=OptBlocked(k);
      string text=(on ? "ON ":"off ")+OptName(k)+(n>0 ? " · "+IntegerToString(n):"");
      color fill=(on ? C'20,92,70':RowBase),fg=(on ? clrWhite:clrGray),border=(on ? clrMediumAquamarine:clrDimGray);
      if(on && n>0 && k!=7){border=clrGold;}
      if(k==7 && n>0){fill=C'120,40,40';border=clrLightCoral;}
      Button("OPT_"+IntegerToString(k),text,x+label+k*(bw+gap),y,bw,24,fill,fg,OptTip(k),border);
   }
}
'''
rep("void Layout(const bool page_changed=false)\n{", bar + "void Layout(const bool page_changed=false)\n{")
rep("int UiFontSizeFor(const string key)\n{", "int UiFontSizeFor(const string key)\n{\n   if(StringFind(key,\"OPT_\")==0)return (int)MathMax(7,UiFont-2);")

# make room for the bar under the legend
rep("   header+=strengthHeight;", "   int optH=(InpShowOptionsBar ? 30:0);\n   header+=strengthHeight+optH;")
rep("DrawCurrencyStrength(sidebar?PanelWidth+6:4,sidebar?0:58,", "DrawCurrencyStrength(sidebar?PanelWidth+6:4,sidebar?0:58+optH,")
s = s.replace("68+strengthHeight", "68+optH+strengthHeight").replace("61+strengthHeight", "61+optH+strengthHeight")
rep('''   bool bright=(!InpPulseHighlights || (TimeLocal()%2==0));''',
    '''   if(InpShowOptionsBar)DrawOptionsBar(12,58,PanelWidth-20);
   bool bright=(!InpPulseHighlights || (TimeLocal()%2==0));''')

# clicks
rep('''   if(key=="FILTER"){''', '''   if(StringFind(key,"OPT_")==0 && key!="OPT_HEAD")
   {int k=(int)StringToInteger(StringSubstr(key,4));if(k>=0 && k<OPT_N){OptToggle(k);Layout();}return;}
   if(key=="FILTER"){''')

# keep bar switches over a timeframe change, start from the inputs otherwise
rep("   ApplyPreset();ArrayInitialize(RowScore,-1e9);", "   ApplyPreset();OptLoad();ArrayInitialize(RowScore,-1e9);")
rep("void OnDeinit(const int reason){EventKillTimer();",
    "void OnDeinit(const int reason){if(reason==REASON_CHARTCHANGE)OptSave();else OptForget();EventKillTimer();")

# export the options so the web dashboard can show them
rep('''   FileWriteString(h, "\\"currency_breakouts\\":{" + cmap + "},");''',
    '''   FileWriteString(h, "\\"currency_breakouts\\":{" + cmap + "},");
   string opts = "";
   for(int k = 0; k < OPT_N; k++)
      opts += (k > 0 ? "," : "") + "{\\"id\\":" + IntegerToString(k) + ",\\"name\\":" + GBJsonStr(OptName(k)) +
              ",\\"on\\":" + (OptOn(k) ? "true" : "false") + ",\\"count\\":" + IntegerToString(OptBlocked(k)) +
              ",\\"tip\\":" + GBJsonStr(OptTip(k)) + "}";
   FileWriteString(h, "\\"options\\":{\\"preset\\":" + GBJsonStr(InpMatrixPreset == PRESET_TESTED ? "best tested" : "v2.40 gates") +
                      ",\\"items\\":[" + opts + "]},");''')

# B% Currency Strength meter (second meter, the FMP one stays)
exec((root / "backtest/make_v251_bsm.py").read_text(encoding="utf-8"))
# one dashboard column per switched-on option
exec((root / "backtest/make_v251_cols.py").read_text(encoding="utf-8"))

dst.write_text(s, encoding="utf-8-sig")
print("ok", dst, len(s))
