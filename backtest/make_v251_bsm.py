# Part of make_v251.py (run through exec there: uses its s, rep and root).
# B% Currency Strength meter (Ismae's BStrength_Meter.mq5) as a second meter on the v2.51 dashboard.
# The existing FMP Currency Strength stays; this one is drawn as its own box.
bsm_src = (root / "mql5/Indicators/BStrength_Meter.mq5").read_text(encoding="utf-8-sig")
a = bsm_src.index("#define BSM_FRAMES 3")
b = bsm_src.index("//==================== end of B% Currency Strength core ====================//")
bsm_core = bsm_src[a:b]

BSM_HEAD = r"""// ===================== B% CURRENCY STRENGTH METER (v2.51, from BStrength_Meter.mq5 v1.00) =====================
// 28 pairs; pair B% = Matrix box position, currency = average over its 7 pairs (sign flipped as quote).
// Shown next to the FMP Currency Strength, which is unchanged. Display only: it gates nothing.
enum GB_BSM_PLACE { BSM_PLACE_AUTO=0, BSM_PLACE_RIGHT=1, BSM_PLACE_BELOW=2, BSM_PLACE_OFF=3 };
"""

BSM_BODY = r"""
input group "B% Currency Strength meter (v2.51, from BStrength_Meter)"
input GB_BSM_PLACE     InpBSMPlace=BSM_PLACE_AUTO;   // Where: auto (above the Currency Strength column; else right if it fits, else below), right, below, off
input ENUM_TIMEFRAMES  InpBSMTF1=PERIOD_M15;         // Frame 1
input int              InpBSMLook1=16;               //    Lookback (slot 4: M15/16)
input ENUM_SIGNAL_MODE InpBSMMode1=SIGNAL_CLOSED_CANDLE;
input double           InpBSMWeight1=1.0;            //    Weight in the combined score (0 = leave out)
input ENUM_TIMEFRAMES  InpBSMTF2=PERIOD_H1;          // Frame 2
input int              InpBSMLook2=16;
input ENUM_SIGNAL_MODE InpBSMMode2=SIGNAL_LIVE_CANDLE;
input double           InpBSMWeight2=1.0;
input ENUM_TIMEFRAMES  InpBSMTF3=PERIOD_H4;          // Frame 3
input int              InpBSMLook3=2;
input ENUM_SIGNAL_MODE InpBSMMode3=SIGNAL_LIVE_CANDLE;
input double           InpBSMWeight3=1.0;
input bool             InpBSMExcludeSignalBar=true;  // Same as the Matrix
input double           InpBSMClipPct=200.0;          // Clip each pair's B% at +/- this
input int              InpBSMMinPairs=5;             // A currency needs at least this many of its 7 pairs
input BSM_RANK_SOURCE  InpBSMRankBy=BSM_RANK_COMBINED;
input int              InpBSMTopN=3;                 // Colours / gate line: top N strong, bottom N weak
input double           InpBSMDeadband=1.0;           // Moves smaller than this show as flat
input int              InpBSMBestPairs=4;            // Pairs listed under the table
input double           InpBSMStrongLevel=50.0;       // |value| at or above: strong colour
input double           InpBSMWeakLevel=15.0;         // |value| below: neutral colour
input string           InpBSMPrefix="";              // Broker prefix (empty = detect)
input string           InpBSMSuffix="";              // Broker suffix (empty = detect)
input string           InpBSMOverrides="";           // e.g. EURUSD=EURUSD.pro;GBPUSD=GBPUSD.pro
input int              InpBSMRefreshSeconds=2;
datetime BSMLastCalc=0,BSMLastResolve=0;bool BSMReady=false;
void BSMConfigure()
{
   BSM_tf[0]=InpBSMTF1;BSM_tf[1]=InpBSMTF2;BSM_tf[2]=InpBSMTF3;
   BSM_look[0]=(int)MathMax(2,InpBSMLook1);BSM_look[1]=(int)MathMax(2,InpBSMLook2);BSM_look[2]=(int)MathMax(2,InpBSMLook3);
   BSM_closed[0]=(InpBSMMode1==SIGNAL_CLOSED_CANDLE);BSM_closed[1]=(InpBSMMode2==SIGNAL_CLOSED_CANDLE);BSM_closed[2]=(InpBSMMode3==SIGNAL_CLOSED_CANDLE);
   BSM_weight[0]=MathMax(0,InpBSMWeight1);BSM_weight[1]=MathMax(0,InpBSMWeight2);BSM_weight[2]=MathMax(0,InpBSMWeight3);
   if(BSM_weight[0]+BSM_weight[1]+BSM_weight[2]<=0){BSM_weight[0]=1;BSM_weight[1]=1;BSM_weight[2]=1;}
   BSM_excludeSignal=InpBSMExcludeSignalBar;BSM_clip=(InpBSMClipPct>0 ? InpBSMClipPct:200.0);
   BSM_minPairs=(int)MathMax(1,MathMin(7,InpBSMMinPairs));BSM_rankFrame=(int)InpBSMRankBy;BSM_deadband=InpBSMDeadband;
   BSM_prefix=InpBSMPrefix;BSM_suffix=InpBSMSuffix;BSM_overrides=InpBSMOverrides;
   ArrayInitialize(BSM_rank,0);for(int i=0;i<8;i++)BSM_order[i]=i;
}
// Called from OnTimer. Returns true when a new reading was made.
bool BSMUpdate()
{
   if(InpBSMPlace==BSM_PLACE_OFF || MQLInfoInteger(MQL_TESTER))return false;
   if(BSMLastCalc!=0 && TimeLocal()-BSMLastCalc<MathMax(1,InpBSMRefreshSeconds))return false;
   if(BSMLastResolve==0 || (BSM_found<28 && TimeLocal()-BSMLastResolve>=60))
   {
      int n=BSM_Resolve(_Symbol);
      if(BSMLastResolve==0)PrintFormat("B%% meter: %d of 28 pairs found%s",n,(n<28 ? " | missing: "+BSM_Missing():""));
      BSMLastResolve=TimeLocal();
   }
   datetime now=TimeCurrent();if(now<=0)return false;
   BSM_Calculate(now,false);BSMLastCalc=TimeLocal();BSMReady=true;return true;
}
int BSMTopN(){return (int)MathMax(1,MathMin(4,InpBSMTopN));}
color BSMColor(const double v)
{
   if(v>=InpBSMStrongLevel)return C'0,230,118';if(v>=InpBSMWeakLevel)return C'102,187,106';
   if(v<=-InpBSMStrongLevel)return C'255,82,82';if(v<=-InpBSMWeakLevel)return C'239,154,154';
   return C'176,180,190';
}
string BSMNum(const bool ok,const double v){return(ok ? StringFormat("%+4d",(int)MathRound(v)):" n/a");}
string BSMArrow(const int m){return(m>0 ? ShortToString(0x25B2):(m<0 ? ShortToString(0x25BC):ShortToString(0x00B7)));}
color BSMArrowColor(const int m){return(m>0 ? C'0,230,118':(m<0 ? C'255,82,82':clrGray));}
#define BSM_W 356
#define BSM_H 276
void DrawBStrength(const int x,const int y)
{
   int rh=19,top=y+42;
   Rect("BSM_BG",x,y,BSM_W,BSM_H,Base,clrDimGray);
   string modes="";
   for(int f=0;f<BSM_FRAMES;f++)modes+=(f>0 ? " ":"")+TFName(BSM_tf[f])+(BSM_closed[f] ? " C":" L");
   Text("BSM_TITLE","B% Currency Strength",x+8,y+5,clrWhite,9);
   Text("BSM_MODES",modes,x+BSM_W-120,y+6,clrSilver,8);
   string rankName=(BSM_rankFrame<0 ? "combined":TFName(BSM_tf[BSM_rankFrame]));
   Text("BSM_H1","#  CCY  "+rankName,x+8,y+24,clrSilver,8);
   for(int f=0;f<BSM_FRAMES;f++)Text("BSM_HF"+IntegerToString(f),TFName(BSM_tf[f]),x+222+f*46,y+24,clrSilver,8);
   int topn=BSMTopN();
   for(int i=0;i<8;i++)
   {
      int c=BSM_order[i],r=BSM_rank[c],ry=top+i*rh;string id=IntegerToString(i);
      color bg=RowBase;
      if(r>0 && r<=topn)bg=C'10,58,34';
      else if(r>0 && BSM_valid>=2*topn && r>BSM_valid-topn)bg=C'70,16,22';
      Rect("BSM_ROW"+id,x+4,ry,BSM_W-8,rh-2,bg,bg);
      bool ok=BSM_ValOk(c);double v=BSM_Val(c);
      Text("BSM_RK"+id,(r>0 ? IntegerToString(r):"-"),x+8,ry+2,clrSilver,8);
      Text("BSM_CC"+id,BSM_ccy[c],x+24,ry+2,clrWhite,9);
      int bx=x+60,bw=90,mid=bx+bw/2;
      Rect("BSM_TR"+id,bx,ry+5,bw,rh-12,C'45,48,56',C'45,48,56');
      int len=(ok ? (int)MathRound(MathMin(1.0,MathAbs(v)/100.0)*(bw/2)):0);
      color fc=(ok ? BSMColor(v):C'45,48,56');
      Rect("BSM_FL"+id,(v>=0 ? mid:mid-len),ry+5,(int)MathMax(1,len),rh-12,fc,fc);
      Rect("BSM_MD"+id,mid,ry+3,1,rh-8,clrSilver,clrSilver);
      Text("BSM_CB"+id,BSMNum(ok,v),x+156,ry+2,(ok ? BSMColor(v):clrGray),9);
      int mv=(ok ? BSM_Move(v,BSM_ValPrev(c)):0);
      Text("BSM_CA"+id,(ok ? BSMArrow(mv):" "),x+196,ry+2,BSMArrowColor(mv),8);
      for(int f=0;f<BSM_FRAMES;f++)
      {
         string fid=id+"_"+IntegerToString(f);bool fok=BSM_ok[f][c];double fv=BSM_str[f][c];
         int fm=(fok ? BSM_Move(fv,BSM_strPrev[f][c]):0);
         Text("BSM_F"+fid,BSMNum(fok,fv),x+214+f*46,ry+2,(fok ? BSMColor(fv):clrGray),8);
         Text("BSM_FA"+fid,(fok ? BSMArrow(fm):" "),x+248+f*46,ry+3,BSMArrowColor(fm),7);
      }
   }
   int fy=top+8*rh+4;
   int idx[],sd[];double sp[];
   int n=BSM_BestPairs(topn,idx,sd,sp,(int)MathMax(1,InpBSMBestPairs));
   if(n>0)
   {
      int i=idx[0];
      Text("BSM_BEST","Best: "+(sd[0]>0 ? "BUY ":"SELL ")+BSM_basket[i]+"  "+BSM_ccy[BSM_b[i]]+" "+BSMNum(true,BSM_Val(BSM_b[i]))+" / "+
           BSM_ccy[BSM_q[i]]+" "+BSMNum(true,BSM_Val(BSM_q[i])),x+8,fy,(sd[0]>0 ? C'0,230,118':C'255,82,82'),8);
      string more="";for(int k=1;k<n;k++)more+=(k>1 ? "  ":"")+BSM_basket[idx[k]]+(sd[k]>0 ? " buy":" sell");
      Text("BSM_MORE",(more=="" ? "No other pair passes top/bottom "+IntegerToString(topn):"Also: "+more),x+8,fy+16,clrSilver,8);
   }
   else
   {
      Text("BSM_BEST",(BSMReady ? "Best: no pair passes top/bottom "+IntegerToString(topn):"Best: waiting for data"),x+8,fy,clrSilver,8);
      Text("BSM_MORE"," ",x+8,fy+16,clrSilver,8);
   }
   string base,quote;
   if(BSM_PairOf(_Symbol,base,quote))
   {
      int gb=BSM_Gate(base,quote,1,topn),gs=BSM_Gate(base,quote,-1,topn);
      int rb=BSM_rank[BSM_CcyIndex(base)],rq=BSM_rank[BSM_CcyIndex(quote)];
      Text("BSM_CHART",StringFormat("%s: %s #%d vs %s #%d  BUY %s  SELL %s",_Symbol,base,rb,quote,rq,
           (gb<0 ? "n/a":(gb==1 ? "pass":"no")),(gs<0 ? "n/a":(gs==1 ? "pass":"no"))),x+8,fy+32,
           (gb==1 ? C'0,230,118':(gs==1 ? C'255,82,82':clrWhite)),8);
   }
   else Text("BSM_CHART",_Symbol+": not one of the 28 pairs",x+8,fy+32,clrSilver,8);
   bool partial=(BSM_used[0]<28 || BSM_used[1]<28 || BSM_used[2]<28);
   Text("BSM_DATA",StringFormat("Pairs %d/28  used %s %d  %s %d  %s %d",BSM_found,TFName(BSM_tf[0]),BSM_used[0],
        TFName(BSM_tf[1]),BSM_used[1],TFName(BSM_tf[2]),BSM_used[2]),x+8,fy+48,(partial ? C'255,183,77':clrSilver),8);
}
"""
rep("// ---- v2.51 options bar:", BSM_HEAD + bsm_core + BSM_BODY + "// ---- v2.51 options bar:")

# placement: right of the dashboard (after the FMP sidebar) if it fits, else below it
# v2.51 (Ismae): B% meter stacked ABOVE the FMP meter in the side column; elsewhere right of / below the dashboard
rep("   if(InpShowCurrencyStrength)\n      DrawCurrencyStrength(sidebar?PanelWidth+6:4,sidebar?0:58+optH,strengthColumns,sidebar?164:(PanelWidth-8)/strengthColumns);\n",
    "   bool bsm_on=(InpBSMPlace!=BSM_PLACE_OFF);\n"
    "   bool bsm_stack=(bsm_on && InpBSMPlace==BSM_PLACE_AUTO && sidebar && InpShowCurrencyStrength);\n"
    "   if(InpShowCurrencyStrength)\n"
    "      DrawCurrencyStrength(sidebar?PanelWidth+6:4,sidebar?(bsm_stack ? BSM_H+6:0):58+optH,strengthColumns,sidebar?164:(PanelWidth-8)/strengthColumns);\n"
    "   if(bsm_stack)DrawBStrength(PanelWidth+6,0);\n"
    "   else if(bsm_on)\n"
    "   {\n"
    "      int rightx=PanelWidth+6+((InpShowCurrencyStrength && sidebar) ? 170:0);\n"
    "      bool fits=(rightx+BSM_W<=available+8);\n"
    "      if(InpBSMPlace==BSM_PLACE_RIGHT || (InpBSMPlace==BSM_PLACE_AUTO && fits))DrawBStrength(rightx,0);\n"
    "      else DrawBStrength(4,bottom+footer+6);\n"
    "   }\n")
rep("   ApplyPreset();OptLoad();", "   ApplyPreset();OptLoad();BSMConfigure();")
rep("   DrawPlan();Snapshot();GBExportAll(); // gbsys export",
    "   if(BSMUpdate())dirty=true;\n   DrawPlan();Snapshot();GBExportAll(); // gbsys export")

# export for the web dashboard
EXPORT = r"""   if(BSMReady)
   {
      string bs = "";
      for(int c = 0; c < 8; c++)
      {
         string fr = "";
         for(int f = 0; f < BSM_FRAMES; f++) fr += (f > 0 ? "," : "") + (BSM_ok[f][c] ? DoubleToString(BSM_str[f][c], 1) : "null");
         bs += (c > 0 ? "," : "") + GBJsonStr(BSM_ccy[c]) + ":{\"combined\":" + (BSM_combOk[c] ? DoubleToString(BSM_comb[c], 1) : "null") +
               ",\"move\":" + IntegerToString(BSM_combOk[c] ? BSM_Move(BSM_comb[c], BSM_combPrev[c]) : 0) +
               ",\"rank\":" + IntegerToString(BSM_rank[c]) + ",\"frames\":[" + fr + "]}";
      }
      string ftf = "";
      for(int f = 0; f < BSM_FRAMES; f++) ftf += (f > 0 ? "," : "") + GBJsonStr(TFName(BSM_tf[f]));
      int bi[], bsd[]; double bsp[];
      int bn = BSM_BestPairs(BSMTopN(), bi, bsd, bsp, (int)MathMax(1, InpBSMBestPairs));
      string best = "";
      for(int k = 0; k < bn; k++) best += (k > 0 ? "," : "") + "{\"pair\":" + GBJsonStr(BSM_basket[bi[k]]) + ",\"side\":" + IntegerToString(bsd[k]) +
                                          ",\"spread\":" + DoubleToString(bsp[k], 1) + "}";
      FileWriteString(h, "\"bstrength\":{\"frames\":[" + ftf + "],\"top_n\":" + IntegerToString(BSMTopN()) +
                         ",\"pairs_found\":" + IntegerToString(BSM_found) + ",\"currencies\":{" + bs + "},\"best\":[" + best + "]},");
   }
"""
rep('   FileWriteString(h, "\\"options\\":{\\"preset\\":"', EXPORT + '   FileWriteString(h, "\\"options\\":{\\"preset\\":"')
