//+------------------------------------------------------------------+
//| BStrength_Meter.mq5                                              |
//| B% Currency Strength Meter for the GoldBug v2.30 dashboard       |
//| 28 pairs of USD EUR GBP JPY AUD NZD CAD CHF. Each pair's Matrix  |
//| B% per timeframe; currency = average over its pairs (sign        |
//| flipped as quote), each pair clipped at +/-200%.                 |
//| Shows M15 / H1 / H4 and a combined score, ranked, with moves     |
//| since the last bar and the strongest-vs-weakest pairs.           |
//+------------------------------------------------------------------+
#property copyright "Built for Ismael Barba"
#property version   "1.00"
#property indicator_chart_window
#property indicator_plots 0
#property indicator_buffers 0

enum ENUM_SIGNAL_MODE { SIGNAL_LIVE_CANDLE=0, SIGNAL_CLOSED_CANDLE=1 };

//==================================================================//
// B% Currency Strength core (BSM_)                                 //
// Same code in BStrength_Meter.mq5 and the v2.30 replay tester.    //
// Pair B% = Matrix CalculateBox: box = highest high / lowest low   //
// of the lookback bars before the signal bar (signal bar excluded  //
// by default); B% = 100*(close-mid)/half-range, clipped +/-clip.   //
// Currency = average of its pairs' B%, sign flipped as quote.      //
//==================================================================//
#define BSM_FRAMES 3
enum BSM_RANK_SOURCE
{
   BSM_RANK_COMBINED=-1, // Combined score
   BSM_RANK_FRAME1=0,    // Frame 1 (M15)
   BSM_RANK_FRAME2=1,    // Frame 2 (H1)
   BSM_RANK_FRAME3=2     // Frame 3 (H4)
};

string BSM_basket[28]={"EURUSD","GBPUSD","AUDUSD","USDJPY","USDCHF","USDCAD",
 "EURAUD","EURCAD","EURCHF","EURGBP","EURJPY","GBPJPY","GBPCHF",
 "NZDUSD","AUDCAD","AUDJPY","CHFJPY","AUDNZD","NZDJPY","NZDCAD",
 "NZDCHF","GBPNZD","EURNZD","GBPCAD","GBPAUD","AUDCHF","CADCHF","CADJPY"};
string BSM_ccy[8]={"USD","EUR","GBP","JPY","AUD","NZD","CAD","CHF"};

// ---- settings: the host fills these before BSM_Resolve / BSM_Calculate ----
ENUM_TIMEFRAMES BSM_tf[BSM_FRAMES];
int    BSM_look[BSM_FRAMES];
bool   BSM_closed[BSM_FRAMES];
double BSM_weight[BSM_FRAMES];
bool   BSM_excludeSignal=true;
double BSM_clip=200.0;
int    BSM_minPairs=5;          // a currency needs at least this many of its 7 pairs
int    BSM_rankFrame=-1;        // -1 = rank by combined score, 0..2 = by that frame
double BSM_deadband=1.0;        // change smaller than this shows as flat
string BSM_prefix="",BSM_suffix="",BSM_overrides="";

// ---- state ----
string   BSM_sym[28];
int      BSM_b[28],BSM_q[28];
double   BSM_pct[BSM_FRAMES][28],BSM_pctPrev[BSM_FRAMES][28];
bool     BSM_pok[BSM_FRAMES][28];
datetime BSM_ptime[BSM_FRAMES][28];
double   BSM_str[BSM_FRAMES][8],BSM_strPrev[BSM_FRAMES][8];
int      BSM_cnt[BSM_FRAMES][8];
bool     BSM_ok[BSM_FRAMES][8];
double   BSM_comb[8],BSM_combPrev[8];
bool     BSM_combOk[8];
int      BSM_rank[8];           // 1 = strongest, 0 = no reading
int      BSM_order[8];          // currency indices, strongest first
int      BSM_valid=0;           // currencies with a reading
int      BSM_found=0;           // pairs resolved on this broker
int      BSM_used[BSM_FRAMES];  // pairs used per frame
datetime BSM_frameTime[BSM_FRAMES];

string BSM_Trim(string s){StringTrimLeft(s);StringTrimRight(s);return s;}
int BSM_CcyIndex(const string c){for(int i=0;i<8;i++)if(BSM_ccy[i]==c)return i;return -1;}
bool BSM_IsPair(const string symbol,const string pair)
{
   bool custom=false;
   if(symbol=="" || !SymbolExist(symbol,custom))return false;
   return SymbolInfoString(symbol,SYMBOL_CURRENCY_BASE)==StringSubstr(pair,0,3)
       && SymbolInfoString(symbol,SYMBOL_CURRENCY_PROFIT)==StringSubstr(pair,3,3);
}
string BSM_Override(const string pair)
{
   string e[];int n=StringSplit(BSM_overrides,';',e);
   for(int i=0;i<n;i++)
   {
      int eq=StringFind(e[i],"=");if(eq<0)continue;
      string k=BSM_Trim(StringSubstr(e[i],0,eq));StringToUpper(k);
      if(k==pair)return BSM_Trim(StringSubstr(e[i],eq+1));
   }
   return "";
}
string BSM_Find(const string pair,const string ipre,const string isuf)
{
   string s=BSM_Override(pair);
   if(s!="")return(BSM_IsPair(s,pair) ? s:"");
   if(BSM_prefix!="" || BSM_suffix!=""){s=BSM_prefix+pair+BSM_suffix;if(BSM_IsPair(s,pair))return s;}
   if(ipre!="" || isuf!=""){s=ipre+pair+isuf;if(BSM_IsPair(s,pair))return s;}
   if(BSM_IsPair(pair,pair))return pair;
   // Any broker name containing the pair code (EURUSD.r, EURUSDm, fx.EURUSD...):
   // prefer one already in Market Watch, then the shortest name.
   string best="";int best_score=INT_MAX;int n=SymbolsTotal(false);
   for(int i=0;i<n;i++)
   {
      s=SymbolName(i,false);
      if(StringFind(s,pair)<0 || !BSM_IsPair(s,pair))continue;
      int score=StringLen(s)+(SymbolInfoInteger(s,SYMBOL_SELECT)!=0 ? 0:100);
      if(score<best_score){best_score=score;best=s;}
   }
   return best;
}
// Finds the 28 broker symbols. The chart symbol's prefix/suffix is tried first.
int BSM_Resolve(const string chart)
{
   string ipre="",isuf="";
   for(int i=0;i<28;i++)
   {
      int at=StringFind(chart,BSM_basket[i]);
      if(at>=0 && BSM_IsPair(chart,BSM_basket[i])){ipre=StringSubstr(chart,0,at);isuf=StringSubstr(chart,at+6);break;}
   }
   BSM_found=0;
   for(int i=0;i<28;i++)
   {
      BSM_b[i]=BSM_CcyIndex(StringSubstr(BSM_basket[i],0,3));
      BSM_q[i]=BSM_CcyIndex(StringSubstr(BSM_basket[i],3,3));
      BSM_sym[i]=BSM_Find(BSM_basket[i],ipre,isuf);
      if(BSM_sym[i]!="" && !SymbolSelect(BSM_sym[i],true))BSM_sym[i]="";
      if(BSM_sym[i]!="")BSM_found++;
   }
   return BSM_found;
}
string BSM_Missing()
{
   string s="";
   for(int i=0;i<28;i++)if(BSM_sym[i]=="")s+=(s=="" ? "":",")+BSM_basket[i];
   return s;
}
// Base/quote of a symbol (one of the 28, or any FX symbol made of the 8 currencies).
bool BSM_PairOf(const string symbol,string &base,string &quote)
{
   for(int i=0;i<28;i++)
      if(BSM_sym[i]!="" && BSM_sym[i]==symbol){base=StringSubstr(BSM_basket[i],0,3);quote=StringSubstr(BSM_basket[i],3,3);return true;}
   base=SymbolInfoString(symbol,SYMBOL_CURRENCY_BASE);quote=SymbolInfoString(symbol,SYMBOL_CURRENCY_PROFIT);
   if(BSM_CcyIndex(base)<0 || BSM_CcyIndex(quote)<0 || base==quote)return false;
   for(int i=0;i<28;i++)if(BSM_basket[i]==base+quote)return true;
   return false;
}
double BSM_Clip(const double v){return MathMax(-BSM_clip,MathMin(BSM_clip,v));}
// Matrix CalculateBox on bar s of a series array (index 0 = newest).
bool BSM_BoxPct(const MqlRates &r[],const int s,const int look,double &pct)
{
   int start=s+(BSM_excludeSignal ? 1:0);
   double top=-DBL_MAX,bot=DBL_MAX;
   for(int i=start;i<start+look;i++){top=MathMax(top,r[i].high);bot=MathMin(bot,r[i].low);}
   double half=(top-bot)/2.0;
   if(half<=0.0)return false;
   pct=BSM_Clip(100.0*(r[s].close-(top+bot)/2.0)/half);
   return MathIsValidNumber(pct);
}
// Open time of the signal bar: LIVE = current bar (shift 0), CLOSED = last closed bar (shift 1).
datetime BSM_SignalOpen(const ENUM_TIMEFRAMES tf,const bool closed,const datetime now)
{
   int p=PeriodSeconds(tf);
   datetime open=(datetime)((long)now-((long)now%p));
   return(closed ? open-p:open);
}
bool   BSM_ValOk(const int c){return(BSM_rankFrame<0 ? BSM_combOk[c]:BSM_ok[BSM_rankFrame][c]);}
double BSM_Val(const int c){return(BSM_rankFrame<0 ? BSM_comb[c]:BSM_str[BSM_rankFrame][c]);}
double BSM_ValPrev(const int c){return(BSM_rankFrame<0 ? BSM_combPrev[c]:BSM_strPrev[BSM_rankFrame][c]);}
int BSM_Move(const double now_v,const double prev_v){double d=now_v-prev_v;return(d>BSM_deadband ? 1:(d<-BSM_deadband ? -1:0));}
void BSM_Rank()
{
   for(int i=0;i<8;i++)BSM_order[i]=i;
   for(int i=0;i<8;i++)
      for(int j=i+1;j<8;j++)
      {
         int a=BSM_order[i],b=BSM_order[j];
         bool oa=BSM_ValOk(a),ob=BSM_ValOk(b);
         if((!oa && ob) || (oa && ob && BSM_Val(b)>BSM_Val(a))){BSM_order[i]=b;BSM_order[j]=a;}
      }
   BSM_valid=0;
   for(int i=0;i<8;i++){int c=BSM_order[i];BSM_rank[c]=(BSM_ValOk(c) ? ++BSM_valid:0);}
}
// Reads all pairs on all frames at time 'now'. force_closed = every frame on its closed candle.
void BSM_Calculate(const datetime now,const bool force_closed)
{
   for(int f=0;f<BSM_FRAMES;f++)
   {
      ENUM_TIMEFRAMES tf=BSM_tf[f];int p=PeriodSeconds(tf);
      int look=MathMax(2,BSM_look[f]);
      int need=look+(BSM_excludeSignal ? 1:0)+1;   // signal bar + box, one bar deeper for the previous reading
      datetime ref=BSM_SignalOpen(tf,BSM_closed[f] || force_closed,now);
      datetime newest=0;
      for(int i=0;i<28;i++)
      {
         BSM_pok[f][i]=false;
         if(BSM_sym[i]=="")continue;
         MqlRates r[];ArraySetAsSeries(r,true);
         if(CopyRates(BSM_sym[i],tf,ref,need,r)<need)continue;   // missing or still loading: pair skipped
         double a=0,b=0;
         if(!BSM_BoxPct(r,0,look,a) || !BSM_BoxPct(r,1,look,b))continue;
         BSM_pct[f][i]=a;BSM_pctPrev[f][i]=b;BSM_ptime[f][i]=r[0].time;BSM_pok[f][i]=true;
         if(r[0].time>newest)newest=r[0].time;
      }
      BSM_frameTime[f]=newest;BSM_used[f]=0;
      for(int c=0;c<8;c++){BSM_str[f][c]=0;BSM_strPrev[f][c]=0;BSM_cnt[f][c]=0;}
      for(int i=0;i<28;i++)
      {
         if(!BSM_pok[f][i])continue;
         if(BSM_ptime[f][i]<newest-p){BSM_pok[f][i]=false;continue;}   // stale history: more than one bar behind the basket
         BSM_used[f]++;
         int b=BSM_b[i],q=BSM_q[i];
         BSM_str[f][b]+=BSM_pct[f][i];BSM_strPrev[f][b]+=BSM_pctPrev[f][i];BSM_cnt[f][b]++;
         BSM_str[f][q]-=BSM_pct[f][i];BSM_strPrev[f][q]-=BSM_pctPrev[f][i];BSM_cnt[f][q]++;
      }
      for(int c=0;c<8;c++)
      {
         BSM_ok[f][c]=(BSM_cnt[f][c]>=MathMax(1,BSM_minPairs));
         if(BSM_cnt[f][c]>0){BSM_str[f][c]/=BSM_cnt[f][c];BSM_strPrev[f][c]/=BSM_cnt[f][c];}
      }
   }
   for(int c=0;c<8;c++)
   {
      double w=0,s=0,sp=0;bool ok=true;
      for(int f=0;f<BSM_FRAMES;f++)
      {
         if(BSM_weight[f]<=0)continue;
         if(!BSM_ok[f][c]){ok=false;break;}
         s+=BSM_weight[f]*BSM_str[f][c];sp+=BSM_weight[f]*BSM_strPrev[f][c];w+=BSM_weight[f];
      }
      BSM_combOk[c]=(ok && w>0);
      BSM_comb[c]=(BSM_combOk[c] ? s/w:0);BSM_combPrev[c]=(BSM_combOk[c] ? sp/w:0);
   }
   BSM_Rank();
}
// Gate: buy = base in the top N and quote in the bottom N; sell = mirror.
// Returns 1 pass, 0 fail, -1 no reading.
int BSM_Gate(const string base,const string quote,const int side,const int top_n)
{
   int b=BSM_CcyIndex(base),q=BSM_CcyIndex(quote);
   if(b<0 || q<0 || side==0 || BSM_rank[b]==0 || BSM_rank[q]==0 || BSM_valid<2*top_n)return -1;
   int strong=(side>0 ? b:q),weak=(side>0 ? q:b);
   return(BSM_rank[strong]<=top_n && BSM_rank[weak]>BSM_valid-top_n ? 1:0);
}
// Pairs that pass the gate, best spread first. side[]=+1 buy / -1 sell.
int BSM_BestPairs(const int top_n,int &idx[],int &side[],double &spread[],const int max_n)
{
   int n=0;ArrayResize(idx,0);ArrayResize(side,0);ArrayResize(spread,0);
   for(int i=0;i<28;i++)
   {
      if(BSM_sym[i]=="")continue;
      int sd=0;
      if(BSM_Gate(BSM_ccy[BSM_b[i]],BSM_ccy[BSM_q[i]],1,top_n)==1)sd=1;
      else if(BSM_Gate(BSM_ccy[BSM_b[i]],BSM_ccy[BSM_q[i]],-1,top_n)==1)sd=-1;
      if(sd==0)continue;
      double sp=sd*(BSM_Val(BSM_b[i])-BSM_Val(BSM_q[i]));
      int at=n;while(at>0 && spread[at-1]<sp)at--;
      ArrayResize(idx,n+1);ArrayResize(side,n+1);ArrayResize(spread,n+1);
      for(int k=n;k>at;k--){idx[k]=idx[k-1];side[k]=side[k-1];spread[k]=spread[k-1];}
      idx[at]=i;side[at]=sd;spread[at]=sp;n++;
   }
   if(n>max_n){n=max_n;ArrayResize(idx,n);ArrayResize(side,n);ArrayResize(spread,n);}
   return n;
}
//==================== end of B% Currency Strength core ====================//

input group "Timeframes (defaults = v2.30 Matrix slots)"
input ENUM_TIMEFRAMES  InpTF1=PERIOD_M15;   // Frame 1
input int              InpLook1=16;         //    Lookback (slot 4: M15/16)
input ENUM_SIGNAL_MODE InpMode1=SIGNAL_CLOSED_CANDLE; //    Candle (M15 closed, as in v2.30)
input double           InpWeight1=1.0;      //    Weight in the combined score (0 = leave out)
input ENUM_TIMEFRAMES  InpTF2=PERIOD_H1;    // Frame 2
input int              InpLook2=16;         //    Lookback (slot 1: H1/16; slot 3 uses H1/8)
input ENUM_SIGNAL_MODE InpMode2=SIGNAL_LIVE_CANDLE;
input double           InpWeight2=1.0;
input ENUM_TIMEFRAMES  InpTF3=PERIOD_H4;    // Frame 3
input int              InpLook3=2;          //    Lookback (slot 2: H4/2)
input ENUM_SIGNAL_MODE InpMode3=SIGNAL_LIVE_CANDLE;
input double           InpWeight3=1.0;
input bool             InpExcludeSignalBarFromBox=true; // Same as the Matrix

input group "Calculation"
input double InpClipPct=200.0;      // Clip each pair's B% at +/- this
input int    InpMinPairs=5;         // A currency needs at least this many of its 7 pairs
input BSM_RANK_SOURCE InpRankBy=BSM_RANK_COMBINED; // Rank by (Combined, or one frame)
input int    InpTopN=3;             // Gate / colours: top N strong, bottom N weak
input double InpMoveDeadband=1.0;   // Moves smaller than this show as flat

input group "Symbols"
input string InpPrefix="";          // Broker prefix (empty = detect automatically)
input string InpSuffix="";          // Broker suffix (empty = detect automatically)
input string InpOverrides="";       // e.g. EURUSD=EURUSD.pro;GBPUSD=GBPUSD.pro

input group "Display"
input int    InpX=20;
input int    InpY=30;
input double InpScale=1.0;          // Size of the whole panel
input string InpFont="Arial";
input int    InpFontSize=9;
input int    InpBestPairs=4;        // Gate-passing pairs listed under the table
input double InpStrongLevel=50.0;   // |value| at or above: strong colour
input double InpWeakLevel=15.0;     // |value| below: neutral colour
input color  InpBg=C'14,16,20';
input color  InpRowBg=C'28,31,38';
input color  InpTopBg=C'10,58,34';
input color  InpBottomBg=C'70,16,22';
input color  InpText=C'220,224,230';
input color  InpMuted=C'130,136,148';
input color  InpStrongUp=C'0,230,118';
input color  InpUp=C'102,187,106';
input color  InpStrongDn=C'255,82,82';
input color  InpDn=C'239,154,154';
input color  InpNeutral=C'176,180,190';

input group "Other"
input int    InpRefreshSeconds=2;
input bool   InpPublishGlobals=true;   // Global variables BSM_<CCY>_C (combined), _R (rank), _1/_2/_3 (frames)
input string InpObjPrefix="BSM_P_";

string ARROW_UP,ARROW_DN,ARROW_FLAT;
datetime LastResolve=0;

string TFName(const ENUM_TIMEFRAMES tf){return StringSubstr(EnumToString(tf),7);}
int S(const double v){return (int)MathRound(v*InpScale);}
string Signed0(const double v){double r=MathRound(v);if(MathAbs(r)<0.5)return "0";return (r>0 ? "+":"")+DoubleToString(r,0);}
color ValColor(const double v)
{
   if(v>=InpStrongLevel)return InpStrongUp;
   if(v>=InpWeakLevel)return InpUp;
   if(v<=-InpStrongLevel)return InpStrongDn;
   if(v<=-InpWeakLevel)return InpDn;
   return InpNeutral;
}
string ArrowOf(const int m){return(m>0 ? ARROW_UP:(m<0 ? ARROW_DN:ARROW_FLAT));}
color ArrowColor(const int m){return(m>0 ? InpStrongUp:(m<0 ? InpStrongDn:InpMuted));}

void Rect(const string id,const int x,const int y,const int w,const int h,const color bg)
{
   string n=InpObjPrefix+id;
   if(ObjectFind(0,n)<0)
   {
      ObjectCreate(0,n,OBJ_RECTANGLE_LABEL,0,0,0);
      ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,n,OBJPROP_BORDER_TYPE,BORDER_FLAT);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,n,OBJPROP_BACK,false);
   }
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,n,OBJPROP_XSIZE,MathMax(1,w));ObjectSetInteger(0,n,OBJPROP_YSIZE,MathMax(1,h));
   ObjectSetInteger(0,n,OBJPROP_BGCOLOR,bg);ObjectSetInteger(0,n,OBJPROP_COLOR,bg);
}
void Text(const string id,const int x,const int y,const string txt,const color clr,const bool right=false,const int size_add=0,const bool bold=false)
{
   string n=InpObjPrefix+id;
   if(ObjectFind(0,n)<0)
   {
      ObjectCreate(0,n,OBJ_LABEL,0,0,0);
      ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
   }
   ObjectSetInteger(0,n,OBJPROP_ANCHOR,(right ? ANCHOR_RIGHT_UPPER:ANCHOR_LEFT_UPPER));
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   ObjectSetString(0,n,OBJPROP_TEXT,(txt=="" ? " ":txt));
   ObjectSetString(0,n,OBJPROP_FONT,(bold ? InpFont+" Bold":InpFont));
   ObjectSetInteger(0,n,OBJPROP_FONTSIZE,(int)MathMax(6,MathRound((InpFontSize+size_add)*InpScale)));
   ObjectSetInteger(0,n,OBJPROP_COLOR,clr);
}
void DeleteAll(){ObjectsDeleteAll(0,InpObjPrefix);}

void Configure()
{
   BSM_tf[0]=InpTF1;BSM_tf[1]=InpTF2;BSM_tf[2]=InpTF3;
   BSM_look[0]=InpLook1;BSM_look[1]=InpLook2;BSM_look[2]=InpLook3;
   BSM_closed[0]=(InpMode1==SIGNAL_CLOSED_CANDLE);BSM_closed[1]=(InpMode2==SIGNAL_CLOSED_CANDLE);BSM_closed[2]=(InpMode3==SIGNAL_CLOSED_CANDLE);
   BSM_weight[0]=InpWeight1;BSM_weight[1]=InpWeight2;BSM_weight[2]=InpWeight3;
   BSM_excludeSignal=InpExcludeSignalBarFromBox;BSM_clip=InpClipPct;BSM_minPairs=InpMinPairs;
   BSM_rankFrame=(int)InpRankBy;BSM_deadband=InpMoveDeadband;
   BSM_prefix=InpPrefix;BSM_suffix=InpSuffix;BSM_overrides=InpOverrides;
}

int OnInit()
{
   if(InpLook1<2 || InpLook2<2 || InpLook3<2 || InpClipPct<=0 || InpMinPairs<1 || InpMinPairs>7 || InpTopN<1 || InpTopN>4 ||
      InpWeight1<0 || InpWeight2<0 || InpWeight3<0 || InpWeight1+InpWeight2+InpWeight3<=0 || InpRefreshSeconds<1 || InpScale<=0)
   {Print("B% meter: invalid inputs (lookbacks >= 2, top N 1-4, min pairs 1-7, at least one weight above 0).");return INIT_PARAMETERS_INCORRECT;}
   ArrayInitialize(BSM_rank,0);for(int i=0;i<8;i++)BSM_order[i]=i;
   ARROW_UP=ShortToString(0x25B2);ARROW_DN=ShortToString(0x25BC);ARROW_FLAT=ShortToString(0x00B7);
   Configure();
   int n=BSM_Resolve(_Symbol);LastResolve=TimeLocal();
   PrintFormat("B%% meter: %d of 28 pairs found%s",n,(n<28 ? " | missing: "+BSM_Missing():""));
   EventSetTimer(InpRefreshSeconds);
   Update();
   return INIT_SUCCEEDED;
}
void OnDeinit(const int reason){EventKillTimer();DeleteAll();ChartRedraw();}
int OnCalculate(const int rates_total,const int prev_calculated,const datetime &time[],const double &open[],const double &high[],
                const double &low[],const double &close[],const long &tick_volume[],const long &volume[],const int &spread[])
{return rates_total;}
void OnTimer(){Update();}

void Publish()
{
   if(!InpPublishGlobals)return;
   for(int c=0;c<8;c++)
   {
      string g="BSM_"+BSM_ccy[c];
      GlobalVariableSet(g+"_C",BSM_combOk[c] ? BSM_comb[c]:EMPTY_VALUE);
      GlobalVariableSet(g+"_R",BSM_rank[c]);
      for(int f=0;f<BSM_FRAMES;f++)GlobalVariableSet(g+"_"+IntegerToString(f+1),BSM_ok[f][c] ? BSM_str[f][c]:EMPTY_VALUE);
   }
   GlobalVariableSet("BSM_VALID",BSM_valid);
   GlobalVariableSet("BSM_TIME",(double)TimeCurrent());
}

void Update()
{
   if(BSM_found<28 && TimeLocal()-LastResolve>=60){BSM_Resolve(_Symbol);LastResolve=TimeLocal();}
   datetime now=TimeCurrent();
   if(now<=0)return;
   BSM_Calculate(now,false);
   Publish();
   Draw();
}

void Draw()
{
   // Column layout (scaled)
   int pad=S(10),rh=S(21),x0=InpX,y0=InpY;
   int cRank=x0+pad,cCcy=x0+pad+S(22),cBar=x0+pad+S(66),wBar=S(130);
   int cComb=cBar+wBar+S(46),cArrow=cComb+S(4);
   int cF[3];cF[0]=cArrow+S(76);cF[1]=cF[0]+S(62);cF[2]=cF[1]+S(62);
   int width=cF[2]+S(22)-x0;
   int footer=4;
   int height=rh*(2+8)+S(8)+rh*footer+pad;
   Rect("bg",x0,y0,width,height,InpBg);

   string modes="";
   for(int f=0;f<BSM_FRAMES;f++)modes+=(f>0 ? "  ":"")+TFName(BSM_tf[f])+(BSM_closed[f] ? " closed":" live");
   Text("title",x0+pad,y0+S(5),"B% Currency Strength",InpText,false,1,true);
   Text("modes",x0+width-pad,y0+S(7),modes,InpMuted,true,-1);

   int y=y0+rh+S(6);
   string rankName=(BSM_rankFrame<0 ? "Combined":TFName(BSM_tf[BSM_rankFrame]));
   Text("h_rank",cRank,y,"#",InpMuted);
   Text("h_ccy",cCcy,y,"CCY",InpMuted);
   Text("h_bar",cBar,y,"Combined  (ranked by "+rankName+")",InpMuted);
   for(int f=0;f<BSM_FRAMES;f++)Text("h_f"+IntegerToString(f),cF[f]+S(12),y,TFName(BSM_tf[f]),InpMuted,true);

   for(int i=0;i<8;i++)
   {
      int c=BSM_order[i];
      int r=BSM_rank[c];
      int ry=y0+rh*(2+i)+S(6);
      string id=IntegerToString(i);
      color bg=InpRowBg;
      if(r>0 && r<=InpTopN)bg=InpTopBg;
      else if(r>0 && r>BSM_valid-InpTopN && BSM_valid>=2*InpTopN)bg=InpBottomBg;
      Rect("row"+id,x0+S(4),ry,width-S(8),rh-S(2),bg);
      bool ok=BSM_ValOk(c);
      double v=BSM_Val(c);
      Text("rank"+id,cRank,ry+S(3),(r>0 ? IntegerToString(r):"-"),InpMuted);
      Text("ccy"+id,cCcy,ry+S(3),BSM_ccy[c],InpText,false,0,true);
      // diverging bar, full width = +/-100
      Rect("track"+id,cBar,ry+S(6),wBar,rh-S(13),C'45,48,56');
      int mid=cBar+wBar/2;
      Rect("mid"+id,mid,ry+S(3),1,rh-S(7),InpMuted);
      int len=(ok ? (int)MathRound(MathMin(1.0,MathAbs(v)/100.0)*(wBar/2)):0);
      Rect("fill"+id,(v>=0 ? mid+1:mid-len),ry+S(6),MathMax(1,len),rh-S(13),(ok ? ValColor(v):C'45,48,56'));
      Text("comb"+id,cComb,ry+S(3),(ok ? Signed0(v):"n/a"),(ok ? ValColor(v):InpMuted),true,0,true);
      int mv=(ok ? BSM_Move(v,BSM_ValPrev(c)):0);
      Text("arr"+id,cArrow,ry+S(3),(ok ? ArrowOf(mv):""),ArrowColor(mv));
      for(int f=0;f<BSM_FRAMES;f++)
      {
         string fid=id+"_"+IntegerToString(f);
         bool fok=BSM_ok[f][c];
         double fv=BSM_str[f][c];
         int fm=(fok ? BSM_Move(fv,BSM_strPrev[f][c]):0);
         Text("f"+fid,cF[f],ry+S(3),(fok ? Signed0(fv):"n/a"),(fok ? ValColor(fv):InpMuted),true);
         Text("fa"+fid,cF[f]+S(3),ry+S(3),(fok ? ArrowOf(fm):""),ArrowColor(fm),false,-2);
      }
   }

   // Footer
   int fy=y0+rh*10+S(14);
   int idx[],sd[];double sp[];
   int n=BSM_BestPairs(InpTopN,idx,sd,sp,MathMax(1,InpBestPairs));
   if(n>0)
   {
      int i=idx[0];
      string line=(sd[0]>0 ? "BUY ":"SELL ")+BSM_basket[i]+"   "+BSM_ccy[BSM_b[i]]+" "+Signed0(BSM_Val(BSM_b[i]))+" / "+BSM_ccy[BSM_q[i]]+" "+Signed0(BSM_Val(BSM_q[i]));
      Text("best",x0+pad,fy,"Best:  "+line,(sd[0]>0 ? InpStrongUp:InpStrongDn),false,0,true);
      string more="";
      for(int k=1;k<n;k++)more+=(k>1 ? "   ":"")+BSM_basket[idx[k]]+(sd[k]>0 ? " buy":" sell");
      Text("more",x0+pad,fy+rh,(more=="" ? "No other pair passes the top/bottom "+IntegerToString(InpTopN):"Also:  "+more),InpMuted);
   }
   else
   {
      Text("best",x0+pad,fy,"Best:  waiting for data",InpMuted);
      Text("more",x0+pad,fy+rh,"",InpMuted);
   }
   string base,quote,chart="";
   if(BSM_PairOf(_Symbol,base,quote))
   {
      int gb=BSM_Gate(base,quote,1,InpTopN),gs=BSM_Gate(base,quote,-1,InpTopN);
      int rb=BSM_rank[BSM_CcyIndex(base)],rq=BSM_rank[BSM_CcyIndex(quote)];
      chart=StringFormat("%s:  %s #%d vs %s #%d   gate  BUY %s   SELL %s",_Symbol,base,rb,quote,rq,
         (gb<0 ? "n/a":(gb==1 ? "pass":"no")),(gs<0 ? "n/a":(gs==1 ? "pass":"no")));
      Text("chart",x0+pad,fy+2*rh,chart,(gb==1 ? InpStrongUp:(gs==1 ? InpStrongDn:InpText)));
   }
   else Text("chart",x0+pad,fy+2*rh,_Symbol+": not one of the 28 pairs (no gate)",InpMuted);
   string data=StringFormat("Pairs %d/28   used %s %d  %s %d  %s %d   %s",BSM_found,
      TFName(BSM_tf[0]),BSM_used[0],TFName(BSM_tf[1]),BSM_used[1],TFName(BSM_tf[2]),BSM_used[2],
      TimeToString(TimeCurrent(),TIME_MINUTES|TIME_SECONDS));
   Text("data",x0+pad,fy+3*rh,data,(BSM_used[0]<28 || BSM_used[1]<28 || BSM_used[2]<28 ? C'255,183,77':InpMuted),false,-1);
   ChartRedraw();
}
