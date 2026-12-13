#property version "3.00"
#define GB_PREFIX "GBU3_"
#define GB_TITLE "GoldBug Ultimate 2 Opportunity 3.00"
// GoldBug Opportunity | independent research edition for Ismael Barba
// Closed bars only. No orders, account access, external calls or EA bridge.
#property strict
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots 0
#property description "GoldBug Opportunity | research only. No validated trade signals."
input bool UseM5=false;             // Require fresh closed M5 support for Review
input bool ReviewAlerts=false;      // Local popup on a new Review transition
input double ExtraCostBps=0.0;      // Round-trip commission + slippage in bps (0 = off)
const color Panel=C'13,24,39', Mid=C'24,40,58', Ink=C'229,238,248', Dim=C'155,178,204';
const color Mint=C'81,222,185', Rose=C'255,145,137', Amber=C'249,195,107', Sky=C'121,192,255';
struct Reading
{
   string name,stage,action,reason,location,phase,structure;
   int digits,bias,side,age,micro;
   double point,atr,hi,lo,edge,invalid,close15,eff,typical,ext,cost,costPct,room;
   datetime anchor,bar,origin,last5,alerted,quote;
   bool changed,contiguous,good,stale,wasReview,started,hasRoom;
};
Reading data[];
string tag;
int total=0,cursor=0,page=0,capacity=1,chosen=0;
bool dirty=true,redrawAll=true;
string F(double n,int places=1){return DoubleToString(n,places);}
string Dir(int d){return d>0?"Bullish":(d<0?"Bearish":"Mixed");}
color Tone(int d){return d>0?Mint:(d<0?Rose:Dim);}
color Accent(string a)
{
   if(a=="Review")return Mint;
   if(a=="Watch")return Sky;
   if(a=="Caution" || a=="Failed")return Rose;
   if(a=="Extended" || a=="Costly")return Amber;
   return Dim;
}
// BEGIN calculation core
double Span(const MqlRates &a[],int start,int count,double &top,double &bottom)
{
   top=a[start].high;bottom=a[start].low;
   for(int j=start+1;j<start+count;j++)
   {top=MathMax(top,a[j].high);bottom=MathMin(bottom,a[j].low);}
   return top-bottom;
}
double TRmean(const MqlRates &a[],int start,int count)
{
   double sum=0;
   for(int j=start;j<start+count;j++)
      sum+=MathMax(a[j].high,a[j+1].close)-MathMin(a[j].low,a[j+1].close);
   return sum/count;
}
// Arrays contain closed bars, newest first. Fix the six-hour box at the
// oldest still-active crossing in a two-hour observation window.
bool Measure(Reading &r,const MqlRates &d[],const MqlRates &h4[],const MqlRates &h[],const MqlRates &m[])
{
   double highD,lowD,x,y;
   double daily=Span(d,0,20,highD,lowD);
   double a4=TRmean(h4,0,14);
   r.atr=TRmean(h,0,14);
   if(daily<=0 || a4<=0 || r.atr<=0)return false;
   double pos=(d[0].close-lowD)/daily;
   r.structure=pos>=0.67?"Upper":(pos<=0.33?"Lower":"Middle");
   double drift=(h4[0].close-h4[3].close)/a4;
   r.bias=drift>0.5?1:(drift< -0.5?-1:0);
   // Median completed H4 candle range. Session lengths are broker-defined.
   double samples[20];int used=0;
   for(int j=0;j<20;j++)
   {
      
      double w=h4[j].high-h4[j].low;
      if(w>0)samples[used++]=w;
   }
   if(used<10)return false;
   for(int j=1;j<used;j++)
   {
      double v=samples[j];int p=j;
      while(p>0 && samples[p-1]>v){samples[p]=samples[p-1];p--;}
      samples[p]=v;
   }
   r.typical=0.5*(samples[used/2]+samples[(used-1)/2]);
   r.close15=m[0].close;r.bar=m[0].time+900;
   r.contiguous=(m[0].time-m[15].time==15*900);
   double width=Span(m,0,16,x,y);
   r.eff=width>0?100*MathAbs(m[0].close-m[15].open)/width:0;
   r.side=0;r.age=-1;r.invalid=0;r.edge=0;r.ext=0;r.origin=0;
   r.hasRoom=false;r.room=0;
   Span(h,0,6,r.hi,r.lo);r.anchor=h[5].time;
   double shortTR=TRmean(h,0,3),priorTR=TRmean(h,3,14);
   bool squeeze=priorTR>0 && shortTR<0.75*priorTR && r.hi-r.lo<=2.5*priorTR;
   r.phase=squeeze?"Tight":(shortTR>1.20*priorTR?"Wide":"Normal");
   r.stage=squeeze?"Compression":"Range";r.location="Inside";
   bool failed=false;
   for(int i=7;i>=0;i--)
   {
      if(m[0].time-m[i+1].time!=(i+1)*900)continue;
      if(r.side!=0 && r.side*(m[i].close-r.invalid)<=0)
      {r.side=0;failed=true;}
      if(r.side!=0)continue;
      int k=0;
      while(k<5 && h[k].time+3600>m[i].time)k++;
      if(k>=5 || m[i].time-h[k].time>=7200)continue;
      double upper,lower;
      if(Span(h,k,6,upper,lower)<=0)continue;
      int side=(m[i].close>upper && m[i+1].close<=upper)?1:
               ((m[i].close<lower && m[i+1].close>=lower)?-1:0);
      if(side==0)continue;
      r.side=side;r.age=i;r.origin=m[i].time+900;r.anchor=h[k+5].time;
      r.hi=upper;r.lo=lower;r.edge=side>0?upper:lower;
      r.invalid=r.edge-side*0.15*TRmean(h,k,14);failed=false;
   }
   if(r.side!=0)
   {
      r.ext=r.side*(r.close15-r.edge)/r.atr;
      double peak=0;
      for(int j=0;j<=r.age;j++)
         peak=MathMax(peak,r.side*((r.side>0?m[j].high:m[j].low)-r.edge)/r.atr);
      double push=r.side*(m[0].close-m[1].close)/r.atr;
      bool fading=r.age>=1 && peak>=0.75 && peak-r.ext>=0.35 && push<0;
      bool expanding=r.age>=1 && r.ext>=0.35 && push>0 &&
                     (r.phase=="Wide" || push>r.side*(m[1].close-m[2].close)/r.atr) &&
                     r.side*(m[0].close-m[2].close)>0;
      r.stage=fading?"Exhaustion":(expanding?"Expansion":"Breakout");
      r.location=r.ext>=1.0?"Extended":(r.ext<=0?"Retest":(r.ext<0.35?"Early":"Outside"));
   }
   else if(failed){r.stage="Failed";r.location="Re-entry";}
   else
   {
      double gap=MathMin(r.hi-r.close15,r.close15-r.lo);
      if(gap<0)r.location="Outside";
      else if(gap<=0.15*r.atr)r.location="At edge";
   }
   int way=r.side!=0?r.side:r.bias;
   if(way!=0)
   {
      r.room=way*((way>0?highD:lowD)-r.close15);
      r.hasRoom=r.room>=0;
   }
   return true;
}
void Judge(Reading &r,bool refine)
{
   if(r.stale){r.action="Stale";r.reason="Quote or bars out of date";return;}
   if(r.stage=="Failed"){r.action="Failed";r.reason="M15 invalidated the break";return;}
   if(r.stage=="Exhaustion"){r.action="Caution";r.reason="Push reversed from its peak";return;}
   if(r.location=="Extended"){r.action="Extended";r.reason="Already one H1 ATR beyond edge";return;}
   if(r.costPct>10){r.action="Costly";r.reason="Cost exceeds 10% of typical H4 range";return;}
   if(r.side==0)
   {
      bool near=r.stage=="Compression" || r.location=="At edge";
      r.action=near?"Watch":"Skip";r.reason=near?"Wait for an M15 close outside":"No recent M15 crossing";return;
   }
   if(!r.contiguous || r.bar-r.origin!=900*r.age){r.action="Watch";r.reason="Session gap in setup";return;}
   if(r.side!=r.bias){r.action="Skip";r.reason="H4 does not support this break";return;}
   if(r.ext<=0){r.action="Watch";r.reason="Price is back at the boundary";return;}
   if(r.age>=4){r.action="Watch";r.reason="Break is at least one hour old";return;}
   if(r.hasRoom && r.room<0.25*r.typical)
   {r.action="Caution";r.reason="Near the 20-day extreme";return;}
   if(r.eff<30){r.action="Watch";r.reason="Low four-hour efficiency";return;}
   if(refine && r.micro!=r.side){r.action="Watch";r.reason="M5 has not confirmed";return;}
   r.action="Review";r.reason="Fresh break aligned with H4";
}
// END calculation core
bool BarsOK(string sym,ENUM_TIMEFRAMES tf,int count,MqlRates &a[],datetime now)
{
   ArraySetAsSeries(a,true);
   if(CopyRates(sym,tf,1,count,a)!=count)return false;
   datetime start=iTime(sym,tf,0);
   if(start<=0 || start>now || now-start>=PeriodSeconds(tf) || a[0].time>=start)return false;
   for(int i=0;i<count;i++)
      if(a[i].time<=0 || a[i].high<a[i].low || a[i].low<=0 ||
         (i>0 && a[i].time>=a[i-1].time))return false;
   return true;
}
void Missing(Reading &r,string msg)
{
   if(r.good || r.reason!=msg){dirty=true;r.changed=true;}
   r.good=false;r.action=msg=="No fresh quote or session closed"?"Stale":"Loading";r.reason=msg;r.wasReview=false;r.started=false;
}
bool NewReview(Reading &r,bool enabled)
{
   bool review=r.action=="Review";
   bool fire=enabled && review && r.started && !r.wasReview && r.alerted!=r.origin;
   if(fire)r.alerted=r.origin;
   r.wasReview=review;r.started=!r.stale;
   return fire;
}
void Sample(Reading &r)
{
   string sym=r.name;
   if(!SymbolInfoInteger(sym,SYMBOL_SELECT) && !SymbolSelect(sym,true))
   {Missing(r,"Check broker symbol");return;}
   MqlTick tick;
   if(!SymbolInfoTick(sym,tick) || tick.bid<=0 || tick.ask<tick.bid)
   {Missing(r,"Waiting for bid and ask");return;}
   datetime now=TimeTradeServer();
   if(now<=0)now=TimeCurrent();
   datetime bar=iTime(sym,PERIOD_M15,0);
   if(bar==0){Missing(r,"Loading M15");return;}
   bool delayed=!TerminalInfoInteger(TERMINAL_CONNECTED) || now-tick.time>180 || now-bar>=900 ||
                tick.time<bar || bar>now;
   if(delayed && !r.good){Missing(r,"No fresh quote or session closed");return;}
   if(!delayed && (!r.good || r.bar!=bar))
   {
      MqlRates d[],h4[],h[],m[];
      if(!BarsOK(sym,PERIOD_D1,20,d,now) || !BarsOK(sym,PERIOD_H4,21,h4,now) ||
         !BarsOK(sym,PERIOD_H1,24,h,now) || !BarsOK(sym,PERIOD_M15,16,m,now) ||
         m[0].time+900!=bar || iTime(sym,PERIOD_M15,0)!=bar)
      {Missing(r,"Waiting for closed bars");return;}
      r.point=SymbolInfoDouble(sym,SYMBOL_POINT);
      r.digits=(int)SymbolInfoInteger(sym,SYMBOL_DIGITS);
      if(r.point<=0 || !Measure(r,d,h4,h,m)){Missing(r,"Insufficient usable history");return;}
      r.good=true;dirty=true;r.changed=true;
   }
   if(!delayed && (r.bar!=bar || iTime(sym,PERIOD_M15,0)!=bar)){Missing(r,"M15 changed during refresh");return;}
   if(UseM5 && !delayed)
   {
      datetime last=iTime(sym,PERIOD_M5,0);
      if(last==0 || now-last>=300 || tick.time<last || last>now)
      {Missing(r,"Waiting for M5");return;}
      if(last!=r.last5 || r.last5==0)
      {
         MqlRates f[];
         if(!BarsOK(sym,PERIOD_M5,1,f,now) || f[0].time+300!=last)
         {Missing(r,"Loading M5");return;}
         r.micro=f[0].close>f[0].open?1:(f[0].close<f[0].open?-1:0);
         r.last5=last;dirty=true;r.changed=true;
      }
   }
   double fee=tick.ask-tick.bid+tick.bid*ExtraCostBps/10000.0;
   if(r.cost!=fee || r.stale!=delayed){dirty=true;r.changed=true;}
   r.cost=fee;r.costPct=100*fee/r.typical;r.stale=delayed;r.quote=tick.time;
   Judge(r,UseM5);
   if(NewReview(r,ReviewAlerts))
   {
      Alert("GoldBug research | ",sym," | ",Dir(r.side)," ",r.stage,
            " | review only | M15 invalidation ",F(r.invalid,r.digits));
   }
}

string Price(Reading &r,double v){return F(v,r.digits);}
string Pts(Reading &r,double v){return F(v/r.point,0);}
string Room(Reading &r)
{
   if(r.side==0 && r.bias==0)return "-";
   return r.hasRoom?Pts(r,r.room):"Beyond";
}
string Invalidation(Reading &r){return r.side!=0?Price(r,r.invalid):"-";}
string Age(Reading &r){return r.side!=0?IntegerToString(15*r.age)+"m":"-";}
string Move(Reading &r){return r.side>0?"Up":(r.side<0?"Down":"-");}
string Micro(Reading &r){return UseM5?Dir(r.micro):"Off";}
void Base(string id,ENUM_OBJECT type,int left,int top)
{
   if(redrawAll && ObjectFind(0,id)<0)
   {
      ObjectCreate(0,id,type,0,0,0);
      ObjectSetInteger(0,id,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,id,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,id,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,id,OBJPROP_BACK,false);
   }
   ObjectSetInteger(0,id,OBJPROP_XDISTANCE,left);
   ObjectSetInteger(0,id,OBJPROP_YDISTANCE,top);
}
void Box(string key,int left,int top,int w,int h,color bg)
{
   string id=tag+key;Base(id,OBJ_RECTANGLE_LABEL,left,top);
   ObjectSetInteger(0,id,OBJPROP_XSIZE,w);ObjectSetInteger(0,id,OBJPROP_YSIZE,h);
   ObjectSetInteger(0,id,OBJPROP_BGCOLOR,bg);ObjectSetInteger(0,id,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   ObjectSetInteger(0,id,OBJPROP_COLOR,bg);ObjectSetInteger(0,id,OBJPROP_ZORDER,0);
   ObjectSetString(0,id,OBJPROP_TOOLTIP,"\n");
}
void Label(string key,int left,int top,string value,color fg,int size=9,string tip="")
{
   string id=tag+key;Base(id,OBJ_LABEL,left,top);
   ObjectSetInteger(0,id,OBJPROP_ANCHOR,ANCHOR_LEFT_UPPER);
   ObjectSetString(0,id,OBJPROP_FONT,"Segoe UI");
   int px=(int)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
   ObjectSetInteger(0,id,OBJPROP_FONTSIZE,(int)MathMax(5,MathRound(96.0*size/MathMax(96,px))));
   ObjectSetInteger(0,id,OBJPROP_COLOR,fg);
   ObjectSetString(0,id,OBJPROP_TEXT,value==""?" ":value);
   ObjectSetString(0,id,OBJPROP_TOOLTIP,tip==""?value:tip);
}
void Key(string key,int left,int top,int w,string title,color bg=C'24,40,58')
{
   string id=tag+key;Base(id,OBJ_BUTTON,left,top);
   ObjectSetInteger(0,id,OBJPROP_XSIZE,w);ObjectSetInteger(0,id,OBJPROP_YSIZE,21);
   ObjectSetInteger(0,id,OBJPROP_ZORDER,10);ObjectSetInteger(0,id,OBJPROP_STATE,false);
   ObjectSetInteger(0,id,OBJPROP_BGCOLOR,bg);ObjectSetInteger(0,id,OBJPROP_COLOR,Ink);
   ObjectSetInteger(0,id,OBJPROP_BORDER_COLOR,bg);ObjectSetString(0,id,OBJPROP_FONT,"Segoe UI");
   ObjectSetInteger(0,id,OBJPROP_FONTSIZE,(int)MathMax(5,MathRound(768.0/MathMax(96,TerminalInfoInteger(TERMINAL_SCREEN_DPI)))));
   ObjectSetString(0,id,OBJPROP_TEXT,title);ObjectSetString(0,id,OBJPROP_TOOLTIP,title);
}
string Describe(Reading &r)
{
   if(!r.good)return r.name+" | "+r.reason;
   return r.name+" | "+r.action+" | "+r.reason+"\nD1 "+r.structure+" third | H4 "+Dir(r.bias)+
          " | M15 "+Move(r)+" "+Age(r)+" | M5 "+Micro(r)+
          "\nH1 "+r.phase+" box "+Price(r,r.lo)+" - "+Price(r,r.hi)+" | "+r.location+
          "\nTypical H4 "+Pts(r,r.typical)+" pts | efficiency "+F(r.eff,0)+"% | cost "+F(r.costPct)+"%"+
          "\nRoom "+Room(r)+" pts | invalidation "+Invalidation(r)+" | M15 close "+TimeToString(r.bar,TIME_DATE|TIME_MINUTES);
}
string ShortName(string s,int n){return StringLen(s)>n?StringSubstr(s,0,n-1)+"~":s;}
void AddName(string name)
{
   StringTrimLeft(name);StringTrimRight(name);
   if(name=="")return;
   for(int i=0;i<total;i++)if(data[i].name==name)return;
   if(ArrayResize(data,total+1,64)!=total+1)return;
   ZeroMemory(data[total]);data[total].name=name;data[total].changed=true;data[total].reason="Waiting for scan";
   data[total].action="Loading";total++;
}

input bool ShowLevels=true; // Show H1 box boundaries and M15 invalidation
bool folded=false;
void Universe(){AddName(_Symbol);}
void Level(string key,datetime from,datetime until,double price,color tone,ENUM_LINE_STYLE style,string tip)
{
   string id=tag+key;
   if(ObjectFind(0,id)<0)ObjectCreate(0,id,OBJ_TREND,0,from,price,until,price);
   ObjectMove(0,id,0,from,price);ObjectMove(0,id,1,until,price);
   ObjectSetInteger(0,id,OBJPROP_RAY_RIGHT,false);ObjectSetInteger(0,id,OBJPROP_RAY_LEFT,false);
   ObjectSetInteger(0,id,OBJPROP_COLOR,tone);ObjectSetInteger(0,id,OBJPROP_STYLE,style);
   ObjectSetInteger(0,id,OBJPROP_SELECTABLE,false);ObjectSetInteger(0,id,OBJPROP_HIDDEN,true);
   ObjectSetString(0,id,OBJPROP_TOOLTIP,tip);
}
void Lines(Reading &r)
{
   bool show=ShowLevels && r.good && !r.stale;
   if(show)
   {
      Level("high",r.anchor,r.bar+1800,r.hi,Sky,STYLE_DASH,"H1 upper boundary "+Price(r,r.hi));
      Level("low",r.anchor,r.bar+1800,r.lo,Sky,STYLE_DASH,"H1 lower boundary "+Price(r,r.lo));
   }
   else{ObjectDelete(0,tag+"high");ObjectDelete(0,tag+"low");}
   if(show && r.side!=0)
      Level("inv",r.origin,r.bar+1800,r.invalid,Rose,STYLE_DOT,"M15 close invalidation "+Invalidation(r));
   else ObjectDelete(0,tag+"inv");
}
void PairLine(int j,string left,string right,color fg)
{
   int y=80+21*j;
   Label("l"+IntegerToString(j),20,y,left,Dim,9);
   Label("v"+IntegerToString(j),133,y,right,fg,9);
}
void Draw()
{
   Reading r=data[0];bool ok=r.good && !r.stale;
   bool small=folded || ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS)<355;
   Box("panel",8,10,345,small?58:331,Panel);
   Label("title",19,16,"GOLDBUG   /   ULTIMATE 2   |   3.00",Mint,10);
   Key("fold",316,14,26,folded?"+":"-");
   Label("state",19,41,ShortName(r.name,16)+"   /   "+(ok?r.stage+"   /   ":"")+r.action,Accent(r.action),10,Describe(r));
   if(small)
   {
      for(int j=0;j<10;j++)
      {ObjectDelete(0,tag+"l"+IntegerToString(j));ObjectDelete(0,tag+"v"+IntegerToString(j));}
      ObjectDelete(0,tag+"reason");ObjectDelete(0,tag+"stamp");
   }
   else
   {
      PairLine(0,"D1 structure",ok?r.structure+" third of 20-day range":"-",Ink);
      PairLine(1,"H4 bias",ok?Dir(r.bias):"-",ok?Tone(r.bias):Dim);
      PairLine(2,ok?"H1 "+r.phase:"H1 box",ok?Price(r,r.lo)+" - "+Price(r,r.hi):"-",Sky);
      PairLine(3,"M15 break",ok?Move(r)+"  "+Age(r)+"   |   M5 "+Micro(r):"-",ok?Tone(r.side):Dim);
      PairLine(4,"Location",ok?r.location+(r.side!=0?"  "+F(r.ext,2)+" ATR":""):"-",Ink);
      PairLine(5,"Typical H4",ok?Pts(r,r.typical)+" pts  |  Room "+Room(r):"-",Ink);
      PairLine(6,"Efficiency",ok?F(r.eff,0)+"%  |  Last 16 M15 bars":"-",Ink);
      PairLine(7,"Cost",ok?F(r.cost/r.point)+" pts  /  "+F(r.costPct)+"% H4":"-",ok && r.costPct>10?Amber:Ink);
      PairLine(8,"M15 invalid",ok?Invalidation(r):"-",Rose);
      PairLine(9,"M15 close",ok?TimeToString(r.bar,TIME_DATE|TIME_MINUTES):"-",Ink);
      Label("reason",20,295,r.reason,Accent(r.action),9);
      Label("stamp",20,317,"Research only   |   "+(ExtraCostBps>0?"Spread + fees":"Spread only")+"   |   Broker time",Dim,8);
   }
   Lines(r);
}
void Click(string id)
{
   if(id==tag+"fold"){folded=!folded;dirty=true;redrawAll=true;}
}

void RefreshView()
{
   if(!dirty || total==0)return;
   Draw();dirty=false;redrawAll=false;ChartRedraw(0);
}
void OnTimer()
{
   if(total==0)return;
   if(!TerminalInfoInteger(TERMINAL_CONNECTED))
   {
      for(int i=0;i<total;i++)
         if(data[i].good && !data[i].stale)
         {
            data[i].stale=true;data[i].started=false;data[i].changed=true;
            Judge(data[i],UseM5);dirty=true;
         }
   }
   int limit=(int)MathMin(8,total);
   for(int k=0;k<limit;k++)
   {
      Sample(data[cursor]);
      cursor=(cursor+1)%total;
   }
   RefreshView();
}
int OnInit()
{
   if(!MathIsValidNumber(ExtraCostBps) || ExtraCostBps<0)return INIT_PARAMETERS_INCORRECT;
   tag=GB_PREFIX+IntegerToString((long)GetMicrosecondCount())+"_";
   IndicatorSetString(INDICATOR_SHORTNAME,GB_TITLE);
   total=0;cursor=0;page=0;chosen=0;dirty=true;redrawAll=true;
   Universe();
   if(total==0 || !EventSetTimer(1))return INIT_FAILED;
   OnTimer();return INIT_SUCCEEDED;
}
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(StringLen(tag)>0)ObjectsDeleteAll(0,tag);
   ChartRedraw(0);
}
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   if(id==CHARTEVENT_CHART_CHANGE){dirty=true;redrawAll=true;}
   if(id==CHARTEVENT_OBJECT_CLICK)Click(sparam);
   RefreshView();
}
int OnCalculate(const int rates_total,const int prev_calculated,const datetime &time[],
                const double &open[],const double &high[],const double &low[],const double &close[],
                const long &tick_volume[],const long &volume[],const int &spread[])
{
   return rates_total;
}
