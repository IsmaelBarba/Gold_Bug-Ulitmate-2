import re, sys
src = "/home/user/Gold_Bug-Ulitmate-2/mql5/Indicators/GoldBug_Ultimate_2_v240_gbsys.mq5"
dst = "/home/user/Gold_Bug-Ulitmate-2/mql5/Indicators/GoldBug_Ultimate_2_v250.mq5"
s = open(src, encoding="utf-8-sig").read()

def rep(old, new, count=1):
    global s
    n = s.count(old)
    if n != count:
        sys.exit(f"expected {count} of {old[:70]!r}, found {n}")
    s = s.replace(old, new)

# effective gate flags: every use outside the input declarations reads G_*
names = ["InpGateTimeLocks", "InpGateDots", "InpGatePairStrength", "InpGateCurrency", "InpBreakDistOn", "InpBreakHoldOn",
         "InpBreakBodyOn", "InpMaxExtensionATR"]
lines = s.split("\n")
for i, ln in enumerate(lines):
    if ln.lstrip().startswith("input "):
        continue
    for n in names:
        ln = re.sub(r"\b" + n + r"\b", "G_" + n[3:], ln)
    lines[i] = ln
s = "\n".join(lines)

rep('#property version "2.40"', '#property version "2.50"')
rep('"GOLDBUG ULTIMATE 2.40 | "', '"GOLDBUG ULTIMATE 2.50 | "')
rep('\\"version\\":\\"2.40\\"', '\\"version\\":\\"2.50\\"')

block = r'''// ===================== v2.50 MATRIX IMPROVEMENTS AND ADD-ONS (Ismae, 2026-12-11) =====================
// Backtested on 6 years x 23 symbols (backtest/improve.py). Every switch off + preset "v2.40" = v2.40 rules exactly.
enum GB_MATRIX_PRESET
{
   PRESET_V240=0,    // v2.40 rules (all gates as set below)
   PRESET_TESTED=1   // Best tested: Matrix + quality + currency map + ranging H4; XU, locks, dots, meter, anti-spike, extension off
};
enum GB_REGIME
{
   REGIME_OFF=0,      // Off
   REGIME_RANGING=1,  // Breakouts only while the regime timeframe is ranging (ADX below the level)
   REGIME_TRENDING=2  // Breakouts only while it is trending (ADX at or above the level)
};
enum GB_ORDER
{
   SLOTORDER_ANY=0,          // Any order
   SLOTORDER_HIGHER_LEADS=1, // A slower slot reached +/-99 first (the break rippled down)
   SLOTORDER_FAST_LEADS=2    // The fastest qualifying slot reached +/-99 first
};
input group "Matrix improvements and add-ons (v2.50)"
input GB_MATRIX_PRESET InpMatrixPreset=PRESET_V240; // Preset: v2.40 rules, or the best combination from the 6-year test
input bool   InpQualityGate=false;     // 1) Breakout quality: score below must reach the minimum (shown in the setup either way)
input double InpQualityMin=0.98;       //    Minimum score (0.98 = top third of 2021-24 Matrix breakouts)
input double InpQDistMed=0.49;         //    Score = distance past the box (ATR) ...
input double InpQDistIQR=0.79;
input double InpQSpeedMed=1.09;        //    ... + last-hour move (H1 ATR) ...
input double InpQSpeedIQR=0.95;
input double InpQVolMed=1.46;          //    ... + tick volume of the last closed bar vs its 20-bar average, each as (x - median) / IQR
input double InpQVolIQR=1.09;
input int    InpQSpeedBars=4;          //    Speed: fastest-TF bars back (4 x M15 = 1 hour)
input int    InpQVolBars=20;           //    Volume average length
input GB_ORDER InpOrderFilter=SLOTORDER_ANY; // 2) Slot order (the test found no difference; info only by default)
input GB_REGIME InpRegime=REGIME_OFF;  // 3) Market regime gate
input ENUM_TIMEFRAMES InpRegimeTF=PERIOD_H4;
input int    InpRegimeADXPeriod=14;
input double InpRegimeADXLevel=25.0;   //    Ranging below, trending at or above
input int    InpMinHeldBars=0;         // 4) Matrix side must have held this many fastest-TF bars (0/1 = off; test: no gain)
input bool   InpOnlyStrongest=false;   // 5) Only the strongest Ready breakout (by quality) per fastest-TF bar across the scanner (test: no gain)
input bool   InpCurrencyMapGate=false; // Add-on: currency breakout map must back the trade (base minus quote breakouts)
input int    InpCurrencyMapMin=4;      //    Minimum base-minus-quote net Matrix breakouts in the trade's direction
input bool   InpShowCurrencyMap=true;  // Add-on: show net Matrix breakouts per currency next to Currency Strength
input bool   InpAlertOppositeBreak=true; // Add-on: alert an open trade when the Matrix breaks the other way (test: closing then helped every entry type)
bool   G_GateTimeLocks=true,G_GateDots=true,G_GatePairStrength=true,G_GateCurrency=true;
bool   G_BreakDistOn=true,G_BreakHoldOn=true,G_BreakBodyOn=true,G_Xu=true,G_Quality=false,G_CurMap=false;
double G_MaxExtensionATR=1.0;
GB_REGIME G_Regime=REGIME_OFF;
void ApplyPreset()
{
   G_GateTimeLocks=InpGateTimeLocks;G_GateDots=InpGateDots;G_GatePairStrength=InpGatePairStrength;G_GateCurrency=InpGateCurrency;
   G_BreakDistOn=InpBreakDistOn;G_BreakHoldOn=InpBreakHoldOn;G_BreakBodyOn=InpBreakBodyOn;G_MaxExtensionATR=InpMaxExtensionATR;
   G_Xu=true;G_Quality=InpQualityGate;G_CurMap=InpCurrencyMapGate;G_Regime=InpRegime;
   if(InpMatrixPreset==PRESET_TESTED)
   {
      G_GateTimeLocks=false;G_GateDots=false;G_GatePairStrength=false;G_GateCurrency=false;G_Xu=false;
      G_BreakDistOn=false;G_BreakHoldOn=false;G_BreakBodyOn=false;G_MaxExtensionATR=0;
      G_Quality=true;G_CurMap=true;G_Regime=REGIME_RANGING;
   }
}
'''
rep('input group "Entry gates (v2.20, all must match the breakout side)"', block + 'input group "Entry gates (v2.20, all must match the breakout side)"')

# deeper closed history when the order filter needs it
rep("   int want=(int)MathMin(FRESH_MAX-1,InpMaxSetupAgeBars+2);",
    "   int want=(int)MathMin(FRESH_MAX-1,MathMax(InpMaxSetupAgeBars+2,(InpOrderFilter!=SLOTORDER_ANY ? FRESH_MAX-1:0)));")

helpers = r'''// ---- v2.50 helpers ----
double RowScore[64];datetime RowScoreBar[64];int CurMap[8];
// Wilder ADX of the closed bars of InpRegimeTF. -1 = not enough history.
double RegimeADX(const string sym)
{
   int n=InpRegimeADXPeriod;if(n<2)return -1;
   MqlRates r[];ArraySetAsSeries(r,false);
   int got=CopyRates(sym,InpRegimeTF,1,n*12+2,r);if(got<n*4)return -1;
   double a=1.0/n,atr=0,pdm=0,mdm=0,adx=0;int cnt=0;
   for(int i=1;i<got;i++)
   {
      double up=r[i].high-r[i-1].high,dn=r[i-1].low-r[i].low;
      double p=(up>dn && up>0 ? up:0),m=(dn>up && dn>0 ? dn:0);
      double tr=MathMax(r[i].high,r[i-1].close)-MathMin(r[i].low,r[i-1].close);
      if(i==1){atr=tr;pdm=p;mdm=m;}else{atr+=a*(tr-atr);pdm+=a*(p-pdm);mdm+=a*(m-mdm);}
      if(atr<=0)continue;
      double pdi=100.0*pdm/atr,mdi=100.0*mdm/atr,dx=(pdi+mdi>0 ? 100.0*MathAbs(pdi-mdi)/(pdi+mdi):0);
      if(cnt==0)adx=dx;else adx+=a*(dx-adx);cnt++;
   }
   return(cnt>=n*3 ? adx:-1);
}
// Breakout quality: distance past the fastest qualifying box (its ATR), last-hour move (H1 ATR14),
// relative tick volume of the last closed fastest-TF bar. Score = sum of (x - median) / IQR.
bool MatrixQuality(const string sym,const FreshResult &fr,double &score,double &dist,double &speed,double &relvol)
{
   score=0;dist=0;speed=0;relvol=0;
   int side=fr.side;if(side==0)return false;
   int k=fr.now.fast[side==1 ? 0:1];if(k<0)return false;
   BoxState b=fr.now.box[k];if(b.atr<=0)return false;
   MqlTick t;if(!SymbolInfoTick(sym,t) || t.bid<=0)return false;
   double p=t.bid;
   dist=side*(p-(side==1 ? b.top:b.bottom))/b.atr;
   double o=iOpen(sym,FastTF,InpQSpeedBars);
   MqlRates h[];ArraySetAsSeries(h,true);
   if(CopyRates(sym,PERIOD_H1,1,15,h)<15 || o<=0)return false;
   double a1=0;for(int j=0;j<14;j++)a1+=MathMax(h[j].high,h[j+1].close)-MathMin(h[j].low,h[j+1].close);a1/=14.0;
   if(a1<=0)return false;
   speed=side*(p-o)/a1;
   long v[];ArraySetAsSeries(v,true);int nv=MathMax(2,InpQVolBars)+1;
   if(CopyTickVolume(sym,FastTF,1,nv,v)<nv)return false;
   double avg=0;for(int j=1;j<nv;j++)avg+=(double)v[j];avg/=(nv-1);
   relvol=(avg>0 ? (double)v[0]/avg:1.0);
   score=(dist-InpQDistMed)/MathMax(1e-9,InpQDistIQR)+(speed-InpQSpeedMed)/MathMax(1e-9,InpQSpeedIQR)+(relvol-InpQVolMed)/MathMax(1e-9,InpQVolIQR);
   return true;
}
// Slot that has been at +/-99 (on the setup side, box big enough) for the most fastest-TF closes. -1 = none.
int MatrixLeader(const int row,const FreshResult &fr)
{
   int side=fr.side,best=-1,bestrun=-1;
   for(int k=0;k<5;k++)
   {
      if(!SlotEnabled(k) || !fr.now.box[k].valid || !BoxSizeOk(fr.now.box[k]) || fr.now.box[k].pct*side<99.0)continue;
      int run=1;
      for(int j=1;j<=FreshRows[row].depth;j++)
      {
         if(!FreshRows[row].hist[j].box[k].valid || !BoxSizeOk(FreshRows[row].hist[j].box[k]) || FreshRows[row].hist[j].box[k].pct*side<99.0)break;
         run++;
      }
      if(run>bestrun){bestrun=run;best=k;}
   }
   return best;
}
// Matrix side now from the scanner packet (closed pass: closed slots read their last closed bar).
int MatrixSideNow(const string sym)
{
   BOPacket p;if(!GoldBug.Get(sym,p))return 0;
   int up=0,dn=0,miss=0,en=0;SetupScoresEx(p,true,InpCountUniqueTF,InpMinBoxATR,up,dn,miss,en);
   return(up>=InpMinUniqueTF && dn<InpMinUniqueTF ? 1:(dn>=InpMinUniqueTF && up<InpMinUniqueTF ? -1:0));
}
// Add-on: net Matrix breakouts per currency over the scanner's FX rows (+1 base / -1 quote for a buy break).
void MatrixCurrencyMap()
{
   ArrayInitialize(CurMap,0);
   for(int i=0;i<RowCount;i++)
   {
      string sym=Rows[i].Symbol();if(sym=="")continue;
      int f=XuPair(sym);if(f<0)continue;
      int side=MatrixSideNow(sym);if(side==0)continue;
      int b=FMP_CurrencyIndex(StringSubstr(FMP_basket[f],0,3)),q=FMP_CurrencyIndex(StringSubstr(FMP_basket[f],3,3));
      if(b>=0)CurMap[b]+=side;if(q>=0)CurMap[q]-=side;
   }
}
bool CurMapDiff(const string sym,int &diff)
{
   diff=0;int f=XuPair(sym);if(f<0)return false;
   int b=FMP_CurrencyIndex(StringSubstr(FMP_basket[f],0,3)),q=FMP_CurrencyIndex(StringSubstr(FMP_basket[f],3,3));
   if(b<0 || q<0)return false;
   diff=CurMap[b]-CurMap[q];return true;
}
'''
rep("void SetupBlock(SetupReading &s,const int side,const string brief,const string detail)", helpers + "void SetupBlock(SetupReading &s,const int side,const string brief,const string detail)")

# XU gate switch
rep('''   for(int k=2;k>=0;k--)
   {
      bool xu_closed=(primary ? !XuLiveForSetup(k):false);''', '''   if(G_Xu)for(int k=2;k>=0;k--)
   {
      bool xu_closed=(primary ? !XuLiveForSetup(k):false);''')
rep('''   s.reason+=" | XU H4/H1/M15 agree"+''', '''   s.reason+=(G_Xu ? " | XU H4/H1/M15 agree":" | XU gate off (preset)")+''')

improve = r'''   // ---- v2.50 Matrix improvements (each one off by default, or set by the preset) ----
   double qscore=0,qd=0,qsp=0,qv=0;bool qok=MatrixQuality(sym,fr,qscore,qd,qsp,qv);
   RowScore[row]=(qok ? qscore:-1e9);RowScoreBar[row]=iTime(sym,FastTF,0);
   string qtext=(qok ? "quality "+DoubleToString(qscore,2)+" (past box "+DoubleToString(qd,2)+" ATR, 1h move "+DoubleToString(qsp,2)+" ATR, volume x"+DoubleToString(qv,2)+")":"quality n/a");
   if(InpMinHeldBars>1 && fr.age<InpMinHeldBars-1)
   {SetupBlock(s,side,"Not held yet","Matrix side shown for "+IntegerToString(fr.age+1)+" of "+IntegerToString(InpMinHeldBars)+" "+TFName(FastTF)+" bars | "+plan);return false;}
   if(G_Quality)
   {
      if(!qok){s.state=SETUP_DATA;s.reason="Quality data loading | "+plan;return false;}
      if(qscore<InpQualityMin){SetupBlock(s,side,"Weak breakout",qtext+" < "+DoubleToString(InpQualityMin,2)+" | "+plan);return false;}
   }
   if(InpOrderFilter!=SLOTORDER_ANY)
   {
      int lead=MatrixLeader(row,fr),fastk=fr.now.fast[side==1 ? 0:1];
      bool fast_led=(lead>=0 && fastk>=0 && PeriodSeconds(SlotTF(lead))<=PeriodSeconds(SlotTF(fastk)));
      if(lead<0 || (InpOrderFilter==SLOTORDER_HIGHER_LEADS && fast_led) || (InpOrderFilter==SLOTORDER_FAST_LEADS && !fast_led))
      {SetupBlock(s,side,"Slot order",(lead>=0 ? TFName(SlotTF(lead))+" slot led":"no leader")+" | "+plan);return false;}
   }
   string regime_text="";
   if(G_Regime!=REGIME_OFF)
   {
      double adx=RegimeADX(sym);
      if(adx<0){s.state=SETUP_DATA;s.reason="Regime ADX data loading | "+plan;return false;}
      bool ranging=(adx<InpRegimeADXLevel);
      regime_text=" | "+TFName(InpRegimeTF)+" ADX "+DoubleToString(adx,0)+(ranging ? " ranging":" trending");
      if(G_Regime==REGIME_RANGING && !ranging)
      {SetupBlock(s,side,"Trending "+TFName(InpRegimeTF),"ADX "+DoubleToString(adx,1)+" >= "+DoubleToString(InpRegimeADXLevel,0)+": breakouts did worse in trends | "+plan);return false;}
      if(G_Regime==REGIME_TRENDING && ranging)
      {SetupBlock(s,side,"Ranging "+TFName(InpRegimeTF),"ADX "+DoubleToString(adx,1)+" < "+DoubleToString(InpRegimeADXLevel,0)+" | "+plan);return false;}
   }
   string map_text="";
   {
      int diff=0;
      if(CurMapDiff(sym,diff))
      {
         map_text=" | currency map "+(side*diff>=0 ? "+":"")+IntegerToString(side*diff);
         if(G_CurMap && side*diff<InpCurrencyMapMin)
         {SetupBlock(s,side,"Currency map","base minus quote net Matrix breakouts "+IntegerToString(side*diff)+" its way, need "+IntegerToString(InpCurrencyMapMin)+" | "+plan);return false;}
      }
   }
   if(InpOnlyStrongest)
      for(int j=0;j<RowCount;j++)
         if(j!=row && j<64 && RowScoreBar[j]==RowScoreBar[row] && SetupRows[j].state==SETUP_CONFIRMED && RowScore[j]>RowScore[row])
         {SetupBlock(s,side,"Not the strongest","stronger breakout on "+Rows[j].Symbol()+" this "+TFName(FastTF)+" bar | "+plan);return false;}
   s.brief=plan;
'''
rep("   s.brief=plan;\n   s.reason=\"Fresh: crossed \"", improve + "   s.reason=\"Fresh: crossed \"")
rep('''| ext "+DoubleToString(ext,2)+" ATR | "+counts+" |"+tfs;''', '''| ext "+DoubleToString(ext,2)+" ATR | "+qtext+regime_text+map_text+" | "+counts+" |"+tfs;''')

# currency map before setups are evaluated
rep('''   for(int i=0;i<RowCount;i++)
   {
      EvaluateSetup(i,now);''', '''   MatrixCurrencyMap();
   for(int i=0;i<RowCount;i++)
   {
      EvaluateSetup(i,now);''')

# currency map display
rep('''      Text(key,FMP_currencies[i]+" "+(r.FMP_valid?DoubleToString(r.FMP_score,1):"--")+" "+IntegerToString(r.FMP_count)+"/7",left,top,shade,9);''',
    '''      Text(key,FMP_currencies[i]+" "+(r.FMP_valid?DoubleToString(r.FMP_score,1):"--")+" "+IntegerToString(r.FMP_count)+"/7"+
           (InpShowCurrencyMap ? " B"+(CurMap[i]>0 ? "+":"")+IntegerToString(CurMap[i]):""),left,top,shade,9);''')
rep('''"Currency Strength 0-9  |  FMP pairs used / 7"''', '''(InpShowCurrencyMap ? "Currency Strength 0-9  |  pairs / 7  |  B = net Matrix breakouts":"Currency Strength 0-9  |  FMP pairs used / 7")''')

# opposite-break alert
rep("struct ManagedTicket { ulong ticket; double risk; bool be_sent,trail_sent; double trail; };",
    "struct ManagedTicket { ulong ticket; double risk; bool be_sent,trail_sent; double trail; int opp; };")
rep("Managed[at].trail_sent=false;Managed[at].trail=0;\n", "Managed[at].trail_sent=false;Managed[at].trail=0;Managed[at].opp=0;\n")
rep('''      bool buy=(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY);
      double open=PositionGetDouble(POSITION_PRICE_OPEN),sl=PositionGetDouble(POSITION_SL);''', '''      bool buy=(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY);
      // v2.50 add-on: one alert each time the Matrix breaks against the open trade.
      if(send && InpAlertOppositeBreak)
      {
         int ms=MatrixSideNow(sym),against=(ms==(buy ? -1:1) ? 1:0);
         if(against==1 && Managed[at].opp==0)
            SendSignal(sym+" #"+IntegerToString((long)ticket)+" | Matrix broke "+(buy ? "DOWN":"UP")+" against this "+(buy ? "buy":"sell")+
                       " | consider closing (in the 6-year test, closing here helped every entry type)");
         Managed[at].opp=against;
      }
      double open=PositionGetDouble(POSITION_PRICE_OPEN),sl=PositionGetDouble(POSITION_SL);''')

# OnInit: presets first
rep('''int OnInit()
{
''', '''int OnInit()
{
   ApplyPreset();ArrayInitialize(RowScore,-1e9);ArrayInitialize(RowScoreBar,0);ArrayInitialize(CurMap,0);
''')

# export: matrix side, quality, currency map
rep('''      row += ",\\"matrix\\":{\\"pct\\":" + mpct + ",\\"color_code\\":" + color_code + ",\\"conflict\\":" + conflict + "}";''',
    '''      row += ",\\"matrix\\":{\\"pct\\":" + mpct + ",\\"color_code\\":" + color_code + ",\\"conflict\\":" + conflict +
             ",\\"side\\":" + IntegerToString(MatrixSideNow(sym)) +
             ",\\"quality\\":" + (RowScore[i] > -1e8 ? DoubleToString(RowScore[i], 3) : "null") + "}";''')
rep('''   FileWriteString(h, "\\"rows\\":[");''', '''   string cmap = "";
   for(int c = 0; c < 8; c++) cmap += (c > 0 ? "," : "") + GBJsonStr(FMP_currencies[c]) + ":" + IntegerToString(CurMap[c]);
   FileWriteString(h, "\\"currency_breakouts\\":{" + cmap + "},");
   FileWriteString(h, "\\"rows\\":[");''')

open(dst, "w", encoding="utf-8-sig").write(s)
print("ok", len(s))
