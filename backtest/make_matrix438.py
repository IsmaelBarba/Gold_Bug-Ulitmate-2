"""Generate GoldBug Breakout Matrix v4.38 from v4.36: a clean, compact display in the GoldBug Ultimate 2 dash style.

Display only. Boxes, power score, sort, alerts, Opportunity stages, buffers and the GBSL_ link output are unchanged.
  - Ultimate 2 palette: navy panel C'18,23,31', cells C'25,32,43', blue C'24,43,58' up / plum C'49,26,47' down.
  - Consolas 10 by default, every width and the row height scale with InpFontSize (width inputs 0 = auto).
  - Each slot is a filled cell: B% and state in fixed-width columns, live marker small at the cell's right edge.
  - Right side: POWER, one arrow for bias, STAGE, and ASSESS as a coloured badge (was three wide text columns).
  - Full alignment: tinted row, coloured edge bar and symbol chip (like FULL+ in Ultimate 2) instead of a bright bar.
  - One legend line at the bottom instead of the long header line.
  - Panels are drawn in front of the candles and only objects that changed are touched (signature cache).
  - InpCorner still places the panel in any corner.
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


def cut(start, end, new):
    """Replace from the line starting with `start` up to (not including) the line starting with `end`."""
    global t
    a = t.index(start)
    b = t.index(end, a)
    t = t[:a] + new + t[b:]


rep('//| v4.36: Opportunity view: Direction (H4), Stage (H1 box), Assessment per symbol |',
    '//| v4.36: Opportunity view: Direction (H4), Stage (H1 box), Assessment per symbol |\n'
    '//| v4.38: clean compact display in the GoldBug Ultimate 2 dash style (display only) |')
rep('//| GoldBug Breakout Matrix MT5 v4.36 - No CHF Link', '//| GoldBug Breakout Matrix MT5 v4.38 - No CHF Link')
rep('#property version   "4.36"', '#property version   "4.38"')
rep('"GoldBug Breakout Matrix MT5 v4.36 - No CHF Link"', '"GoldBug Breakout Matrix MT5 v4.38 - No CHF Link"')

# ---- inputs -------------------------------------------------------------------------------------------------------
rep("input int    InpOpportunityColumnWidth = 170;",
    "input int    InpOpportunityColumnWidth = 0;  // Stage and Assess column width in px (0 = auto from font size)")

cut('input group "Matrix Display"', 'input group "Six Locks raw data link"', '''input group "Matrix Display"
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

''')

# ---- drawing helpers ----------------------------------------------------------------------------------------------
cut('void DeleteObj(string id)', 'bool IsLikelyForex(string s)', '''// v4.38: signature cache, so an unchanged object is not touched again (keeps the 1/s redraw light).
#define UI_HASH 16384
string g_uiName[UI_HASH];
string g_uiSig[UI_HASH];
ulong  g_uiResetAt=0;
int    g_px=0,g_py=0;   // panel origin (top-left, chart pixels)

void UiResetCache()
{
   for(int i=0;i<UI_HASH;i++){ g_uiName[i]=""; g_uiSig[i]=""; }
   g_uiResetAt=GetTickCount64();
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

''')

# ---- dashboard ----------------------------------------------------------------------------------------------------
cut('void DrawDashboard()', 'void DrawChartBox(', r'''void DrawDashboard()
{
   g_lastDraw=GetTickCount64();
   RefreshCache();
   BuildSortedList();
   ProcessAlignmentAlerts();
   if(GetTickCount64()-g_uiResetAt>=30000) UiResetCache(); // repaint everything now and then (objects deleted by hand)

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
   Label("TITLE",pad,titleY,"GOLDBUG MATRIX",clrWhite,fs+2,ANCHOR_LEFT_UPPER);
   Label("VER",pad+Px(150),titleY+Px(3),"v4.38",C'110,118,130',small,ANCHOR_LEFT_UPPER);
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
            if(SlotSignalShift(slot)==1){if(ok && SeriesInfoInteger(sym,SlotTF(slot),SERIES_SYNCHRONIZED) && iTime(sym,SlotTF(slot),0)<=TimeCurrent())BOPublishClosed(r,slot,confirmed);}
            else
            {
               BoxState completed;
               bool cok=(ci>=0 && g_cache[ci].doneOk[slot]);
               if(cok) completed=g_cache[ci].done[slot];
               if(cok &&
                  SeriesInfoInteger(sym,SlotTF(slot),SERIES_SYNCHRONIZED) && iTime(sym,SlotTF(slot),0)<=TimeCurrent())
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

''')

# fresh object cache on (re)init
rep('''   IndicatorSetString(INDICATOR_SHORTNAME,"GoldBug Breakout Matrix MT5 v4.38 - No CHF Link");
   DeletePrefix();''', '''   IndicatorSetString(INDICATOR_SHORTNAME,"GoldBug Breakout Matrix MT5 v4.38 - No CHF Link");
   DeletePrefix();
   UiResetCache();''')

# redraw at once when the chart is resized (keeps a right/lower corner panel in place)
rep('''int OnCalculate(const int rates_total,''', '''int g_chartW=0,g_chartH=0;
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

int OnCalculate(const int rates_total,''')

open(dst, "w", encoding="utf-8").write(t)
print("wrote", dst)
