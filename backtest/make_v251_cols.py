# Part of make_v251.py (run through exec there: uses its s and rep).
# One dashboard column per switched-on v2.50 option, between SETUP and PIPS. Each row shows
# whether that pair meets the option right now, with its own symbol and colour per option.
# The columns are worked out on their own for every row, so a pair shows its marks even
# when an earlier gate is what stops its setup.

COLS = r"""// ---- v2.51 option columns: per row, does this pair meet each switched-on option now? ----
// OptCell: 2 = meets it, 1 = does not, 0 = nothing to judge (no Matrix side, no data, no trade).
int    OptCell[64][OPT_N];
string OptCellText[64][OPT_N];
double OptAdx[64];datetime OptAdxBar[64];
#define OPT_COL_W 34
int OptColumnsOn(){int n=0;for(int k=0;k<OPT_N;k++)if(OptOn(k))n++;return n;}
string OptHead(const int k)
{
   if(k==0)return "QUAL";if(k==1)return "ORDR";if(k==2)return(G_Regime==REGIME_TRENDING ? "TRND":"RNGE");
   if(k==3)return "HELD";if(k==4)return "TOP";if(k==5)return "CMAP";if(k==6)return "B";return "OPP";
}
// Unique mark per option (all in the WGL4 set, so Consolas draws them).
string OptMark(const int k)
{
   if(k==0)return ShortToString(0x2666);                                   // diamond: quality
   if(k==1)return(G_Order==SLOTORDER_FAST_LEADS ? ShortToString(0x2191):ShortToString(0x2193)); // arrow: who led
   if(k==2)return(G_Regime==REGIME_TRENDING ? ShortToString(0x2192):ShortToString(0x2248));     // arrow / wave: regime
   if(k==3)return ShortToString(0x25A0);                                   // square: held
   if(k==4)return ShortToString(0x2660);                                   // spade: strongest
   if(k==5)return ShortToString(0x00A4);                                   // currency sign: currency map
   if(k==7)return ShortToString(0x221A);                                   // check: trade with the Matrix
   return "";
}
color OptColor(const int k)
{
   if(k==0)return clrGold;if(k==1)return clrDeepSkyBlue;if(k==2)return clrAquamarine;if(k==3)return clrMediumOrchid;
   if(k==4)return clrOrange;if(k==5)return clrLimeGreen;if(k==6)return clrWhite;return clrLimeGreen;
}
double OptRegimeADX(const int row,const string sym)
{
   datetime bar=iTime(sym,InpRegimeTF,0);
   if(bar>0 && OptAdxBar[row]==bar && OptAdx[row]>=0)return OptAdx[row];
   double adx=RegimeADX(sym);OptAdx[row]=adx;OptAdxBar[row]=(adx>=0 ? bar:0);return adx;
}
void OptEvaluateAll()
{
   double score[64];int sides[64];
   for(int i=0;i<RowCount && i<64;i++)
   {
      for(int k=0;k<OPT_N;k++){OptCell[i][k]=0;OptCellText[i][k]="";}
      score[i]=-1e9;sides[i]=0;
      string sym=Rows[i].Symbol();if(sym=="")continue;
      FreshResult fr;FreshEvaluate(i,sym,fr);
      int side=fr.side;sides[i]=side;
      string sw=(side==1 ? "buy":(side==-1 ? "sell":""));
      // quality
      double q=0,qd=0,qs=0,qv=0;
      if(side!=0 && MatrixQuality(sym,fr,q,qd,qs,qv))
      {
         score[i]=q;OptCell[i][0]=(q>=InpQualityMin ? 2:1);
         OptCellText[i][0]="Quality "+DoubleToString(q,2)+" (need "+DoubleToString(InpQualityMin,2)+") on the "+sw+" break";
      }
      // slot order
      if(side!=0)
      {
         int lead=MatrixLeader(i,fr),fastk=fr.now.fast[side==1 ? 0:1];
         if(lead>=0 && fastk>=0)
         {
            bool fast_led=(PeriodSeconds(SlotTF(lead))<=PeriodSeconds(SlotTF(fastk)));
            bool ok=(G_Order==SLOTORDER_FAST_LEADS ? fast_led:!fast_led);
            OptCell[i][1]=(ok ? 2:1);OptCellText[i][1]=TFName(SlotTF(lead))+" slot led the "+sw+" break";
         }
      }
      // regime (no side needed)
      double adx=OptRegimeADX(i,sym);
      if(adx>=0)
      {
         bool ranging=(adx<InpRegimeADXLevel);
         bool ok=(G_Regime==REGIME_TRENDING ? !ranging:ranging);
         OptCell[i][2]=(ok ? 2:1);
         OptCellText[i][2]=TFName(InpRegimeTF)+" ADX "+DoubleToString(adx,1)+(ranging ? " = ranging":" = trending");
      }
      // held
      if(side!=0)
      {
         int need=(int)MathMax(2,G_MinHeld);
         OptCell[i][3]=(fr.age>=need-1 ? 2:1);
         OptCellText[i][3]="Matrix "+sw+" side held "+IntegerToString(fr.age+1)+" of "+IntegerToString(need)+" "+TFName(FastTF)+" bars";
      }
      // currency map (gate and display)
      int diff=0;
      if(CurMapDiff(sym,diff))
      {
         OptCellText[i][6]="Base minus quote net Matrix breakouts "+(diff>0 ? "+":"")+IntegerToString(diff);
         OptCell[i][6]=(diff!=0 ? 2:1);
         if(side!=0)
         {
            OptCell[i][5]=(side*diff>=InpCurrencyMapMin ? 2:1);
            OptCellText[i][5]="Currency map "+(side*diff>=0 ? "+":"")+IntegerToString(side*diff)+" the "+sw+" way (need "+IntegerToString(InpCurrencyMapMin)+")";
         }
      }
      // open trade vs Matrix
      for(int p=PositionsTotal()-1;p>=0;p--)
      {
         ulong t=PositionGetTicket(p);if(t==0 || PositionGetString(POSITION_SYMBOL)!=sym)continue;
         if(InpPipMagic>=0 && PositionGetInteger(POSITION_MAGIC)!=InpPipMagic)continue;
         int ps=(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY ? 1:-1),ms=MatrixSideNow(sym);
         if(ms==-ps){OptCell[i][7]=1;OptCellText[i][7]="Matrix broke "+(ps==1 ? "DOWN against your buy":"UP against your sell")+": consider closing";break;}
         OptCell[i][7]=2;OptCellText[i][7]="Open "+(ps==1 ? "buy":"sell")+(ms==ps ? ", Matrix on your side":", Matrix not against you");
      }
   }
   // strongest: highest quality among the rows with a Matrix side this bar
   int best=-1;
   for(int i=0;i<RowCount && i<64;i++)if(sides[i]!=0 && score[i]>-1e8 && (best<0 || score[i]>score[best]))best=i;
   for(int i=0;i<RowCount && i<64;i++)
      if(sides[i]!=0 && score[i]>-1e8)
      {
         OptCell[i][4]=(i==best ? 2:1);
         OptCellText[i][4]=(i==best ? "Strongest Matrix breakout on the scanner now (quality "+DoubleToString(score[i],2)+")":
                            "Stronger: "+Rows[best].Symbol()+" ("+DoubleToString(score[best],2)+" vs "+DoubleToString(score[i],2)+")");
      }
}
void DrawOptCells(const string key,const int row,const int x,const int y,const int h)
{
   int col=0;
   for(int k=0;k<OPT_N;k++)
   {
      if(!OptOn(k))continue;
      int c=(row<64 ? OptCell[row][k]:0);
      string txt=" ";color fg=clrDimGray,fill=RowBase,border=C'40,46,58';
      if(k==6)
      {  // display column: the number itself
         int diff=0;
         if(CurMapDiff(Rows[row].Symbol(),diff)){txt=(diff>0 ? "+":"")+IntegerToString(diff);fg=(diff>0 ? clrMediumAquamarine:(diff<0 ? clrLightCoral:clrSilver));}
      }
      else if(k==7)
      {
         if(c==2){txt=OptMark(7);fg=clrLimeGreen;}
         if(c==1){txt="!";fg=clrWhite;fill=C'150,30,30';border=clrLightCoral;}
      }
      else if(c==2){txt=OptMark(k);fg=OptColor(k);border=OptColor(k);}
      else if(c==1){txt=ShortToString(0x00B7);fg=C'90,96,110';}
      string tip=OptName(k)+": "+(row<64 && OptCellText[row][k]!="" ? OptCellText[row][k]:"nothing to judge yet (no Matrix side, data or trade)");
      Button(key+"OC"+IntegerToString(k),txt,x+col*OPT_COL_W,y,OPT_COL_W-3,h,fill,fg,tip,border);
      col++;
   }
}
"""
rep("void Layout(const bool page_changed=false)\n{", COLS + "void Layout(const bool page_changed=false)\n{")

# widths: the option columns sit between SETUP and PIPS
rep("   int pipwidth=178,xuwidth=(InpShowXU ? 250:0),statewidth=252;",
    "   int pipwidth=178,xuwidth=(InpShowXU ? 250:0),statewidth=252,optcols=OptColumnsOn(),optw=optcols*OPT_COL_W;")
rep("   bool compact=available<symbolwidth+14+SlotCount*cellwidth+statewidth+xuwidth+pipwidth;",
    "   bool compact=available<symbolwidth+14+SlotCount*cellwidth+statewidth+optw+xuwidth+pipwidth;")
rep("      cellwidth=(int)MathMax(43,MathMin(57,(available-symbolwidth-14-statewidth-xuwidth-pipwidth)/SlotCount));",
    "      cellwidth=(int)MathMax(43,MathMin(57,(available-symbolwidth-14-statewidth-optw-xuwidth-pipwidth)/SlotCount));")
rep("   int gridWidth=symbolwidth+14+SlotCount*cellwidth+xuwidth+statewidth+pipwidth+8;",
    "   int gridWidth=symbolwidth+14+SlotCount*cellwidth+xuwidth+statewidth+optw+pipwidth+8;")
rep("   layout_key+=\"/\"+IntegerToString(visible);",
    "   layout_key+=\"/\"+IntegerToString(visible);\n   for(int k=0;k<OPT_N;k++)layout_key+=(OptOn(k) ? \"1\":\"0\"); // switching an option rebuilds the columns")
rep("   int cells=symbolwidth+14,xu=cells+SlotCount*cellwidth,state=xu+xuwidth,last=state+statewidth;",
    "   int cells=symbolwidth+14,xu=cells+SlotCount*cellwidth,state=xu+xuwidth,optx=state+statewidth,last=optx+optw;")
rep('''   Text("LASTHEAD",''', '''   {int col=0;for(int k=0;k<OPT_N;k++)if(OptOn(k)){Text("OPTH_"+IntegerToString(k),OptHead(k),optx+col*OPT_COL_W+2,70+optH+strengthHeight,OptColor(k),7);col++;}
    for(int k=0;k<OPT_N;k++)if(!OptOn(k))UiDelete("OPTH_"+IntegerToString(k));}
   Text("LASTHEAD",''')
rep("      PipSummary position;Pips.Get(i,position);\n      DrawPipRow(key,last,y,pipwidth,rowheight-2,position,i);",
    "      if(optcols>0)DrawOptCells(key,i,optx,y,rowheight-2);\n      PipSummary position;Pips.Get(i,position);\n      DrawPipRow(key,last,y,pipwidth,rowheight-2,position,i);")
rep("   if(BSMUpdate())dirty=true;", "   static datetime opt_eval_at=0;\n   if(OptColumnsOn()>0 && TimeLocal()-opt_eval_at>=2){OptEvaluateAll();opt_eval_at=TimeLocal();dirty=true;}\n   if(BSMUpdate())dirty=true;")
rep("   ApplyPreset();OptLoad();BSMConfigure();", "   ApplyPreset();OptLoad();BSMConfigure();ArrayInitialize(OptAdx,-1);ArrayInitialize(OptAdxBar,0);ArrayInitialize(OptCell,0);")
