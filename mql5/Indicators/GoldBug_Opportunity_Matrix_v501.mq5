#property version "5.01"
#define GB_PREFIX "GBOM501_"
#define GB_TITLE "GoldBug Opportunity Matrix 5.01"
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
input int DashboardScale=150;       // Size and font scale in percent (75-225)
input bool ClickSymbolToChangeChart=true; // Click a market to change this chart, keep timeframe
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
bool dirty=true,redrawAll=true,focusCurrent=true;
int Pixels(int value){return (int)MathRound(value*DashboardScale/100.0);}
int FontPoints(int size)
{
   double dpi=(double)MathMax(96,TerminalInfoInteger(TERMINAL_SCREEN_DPI));
   return (int)MathMax(5,MathRound(96.0*size*DashboardScale/(100.0*dpi)));
}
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
   if(ObjectFind(0,id)<0)
   {
      ObjectCreate(0,id,type,0,0,0);
      ObjectSetInteger(0,id,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,id,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,id,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,id,OBJPROP_BACK,false);
   }
   ObjectSetInteger(0,id,OBJPROP_XDISTANCE,Pixels(left));
   ObjectSetInteger(0,id,OBJPROP_YDISTANCE,Pixels(top));
}
void Box(string key,int left,int top,int w,int h,color bg)
{
   string id=tag+key;Base(id,OBJ_RECTANGLE_LABEL,left,top);
   ObjectSetInteger(0,id,OBJPROP_XSIZE,Pixels(w));ObjectSetInteger(0,id,OBJPROP_YSIZE,Pixels(h));
   ObjectSetInteger(0,id,OBJPROP_BGCOLOR,bg);ObjectSetInteger(0,id,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   ObjectSetInteger(0,id,OBJPROP_COLOR,bg);ObjectSetInteger(0,id,OBJPROP_ZORDER,0);
   ObjectSetString(0,id,OBJPROP_TOOLTIP,"\n");
}
void Label(string key,int left,int top,string value,color fg,int size=9,string tip="",bool bold=false)
{
   string id=tag+key;Base(id,OBJ_LABEL,left,top);
   ObjectSetInteger(0,id,OBJPROP_ANCHOR,ANCHOR_LEFT_UPPER);
   ObjectSetString(0,id,OBJPROP_FONT,bold?"Segoe UI Semibold":"Segoe UI");
   ObjectSetInteger(0,id,OBJPROP_FONTSIZE,FontPoints(size));
   ObjectSetInteger(0,id,OBJPROP_COLOR,fg);
   ObjectSetString(0,id,OBJPROP_TEXT,value==""?" ":value);
   ObjectSetString(0,id,OBJPROP_TOOLTIP,tip==""?value:tip);
}
void Key(string key,int left,int top,int w,string title,color bg=C'24,40,58')
{
   string id=tag+key;Base(id,OBJ_BUTTON,left,top);
   ObjectSetInteger(0,id,OBJPROP_XSIZE,Pixels(w));ObjectSetInteger(0,id,OBJPROP_YSIZE,Pixels(25));
   ObjectSetInteger(0,id,OBJPROP_ZORDER,10);ObjectSetInteger(0,id,OBJPROP_STATE,false);
   ObjectSetInteger(0,id,OBJPROP_BGCOLOR,bg);ObjectSetInteger(0,id,OBJPROP_COLOR,Ink);
   ObjectSetInteger(0,id,OBJPROP_BORDER_COLOR,bg);ObjectSetString(0,id,OBJPROP_FONT,"Segoe UI");
   ObjectSetInteger(0,id,OBJPROP_FONTSIZE,FontPoints(9));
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

input string SymbolsToScan=""; // Exact broker names separated by commas. Blank = visible Market Watch
void Universe()
{
   string list=SymbolsToScan;StringTrimLeft(list);StringTrimRight(list);
   if(list!="")
   {
      StringReplace(list,";",",");string names[];
      int count=StringSplit(list,StringGetCharacter(",",0),names);
      for(int i=0;i<count;i++)AddName(names[i]);
   }
   else
   {
      int count=SymbolsTotal(true);
      for(int i=0;i<count;i++)
      {string s=SymbolName(i,true);if(SymbolInfoInteger(s,SYMBOL_VISIBLE))AddName(s);}
   }
   if(total==0)AddName(_Symbol);
}
int shown=-1,lastW=0;
int colX[10]={144,225,330,434,530,600,674,760,880,958};
int colW[10]={81,105,104,96,70,74,86,120,78,70};
string switchStatus="";
bool ColumnFits(int col,int width)
{
   return colX[col]+colW[col]<=width+8;
}

void MatrixRow(int j,int i,Reading &r,int w)
{
   int y=90+j*30;string k="r"+IntegerToString(j)+"_",tip=Describe(r);
   color bg=(j%2==0?C'18,32,49':Panel);
   if(r.good && r.action=="Review")bg=C'14,61,59';
   if(i==chosen)bg=C'36,57,80';
   Box(k+"bg",9,y,w-2,29,bg);
   color tone=Accent(r.action);
   Box(k+"mark",9,y,3,29,tone);
   Key("select"+IntegerToString(j),16,y+2,120,ShortName(r.name,14),r.action=="Review"?C'12,94,80':Mid);
   ObjectSetString(0,tag+"select"+IntegerToString(j),OBJPROP_TOOLTIP,tip+(ClickSymbolToChangeChart?"\nClick to open this symbol":""));
   bool ok=r.good && !r.stale;
   string vals[10];color inks[10];
   for(int z=0;z<10;z++){vals[z]="-";inks[z]=Dim;}
   vals[2]=r.action;inks[2]=tone;
   if(ok)
   {
      vals[0]=Dir(r.bias);inks[0]=Tone(r.bias);
      vals[1]=r.stage;inks[1]=Ink;
      vals[3]=Move(r)+" "+Age(r);inks[3]=Tone(r.side);
      vals[4]=F(r.eff,0)+"%";vals[5]=F(r.costPct)+"%";inks[5]=r.costPct>10?Amber:Ink;
      vals[6]=r.location;vals[7]=Invalidation(r);vals[8]=r.structure;vals[9]=Micro(r);
      for(int q=4;q<10;q++)if(inks[q]==Dim)inks[q]=Ink;
   }
   for(int z=0;z<10;z++)
      if(ColumnFits(z,w))Label(k+IntegerToString(z),colX[z],y+5,vals[z],inks[z],9,tip);
}
void Draw()
{
   double scale=DashboardScale/100.0;
   int w=(int)MathMin(1034,MathFloor(ChartGetInteger(0,CHART_WIDTH_IN_PIXELS)/scale)-16);
   int h=(int)MathFloor(ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS)/scale);
   capacity=(int)MathMax(1,MathMin(36,(h-216)/30));
   int pages=(total+capacity-1)/capacity;
   if(focusCurrent){page=chosen/capacity;focusCurrent=false;}
   page=(int)MathMax(0,MathMin(page,pages-1));
   int start=page*capacity,n=(int)MathMin(capacity,total-start);
   if(chosen<start || chosen>=start+n)chosen=start;
   if(n!=shown || w!=lastW){ObjectsDeleteAll(0,tag);shown=n;lastW=w;redrawAll=true;}
   if(w<434 || h<246)
   {
      ObjectsDeleteAll(0,tag);
      Label("small",10,18,"GoldBug | enlarge chart or reduce DashboardScale",Amber,10);
      shown=-1;return;
   }
   int y=90+30*n;
   Box("panel",8,8,w,y+116,Panel);
   Label("brand",18,12,w>=520?"GOLDBUG   /   OPPORTUNITY MATRIX":"GOLDBUG MATRIX",Mint,12,"",true);
   Label("meta",18,39,"5.01   |   Research   |   "+IntegerToString(total)+" markets",Dim,9);
   Key("prev",w-116,36,28,"<");Key("next",w-25,36,28,">");
   Label("page",w-83,40,IntegerToString(page+1)+"/"+IntegerToString(pages),Ink,9);
   if(w>730)Label("info",310,39,ClickSymbolToChangeChart?"Click market to switch chart":"Click market for details",Sky,9);
   string head[10]={"H4 bias","Stage","Assessment","M15 / age","Eff. 16","Cost","Location","Invalidation","D1","M5"};
   Label("market",18,66,"Market",Ink,10,"",true);
   for(int z=0;z<10;z++)
      if(ColumnFits(z,w))Label("h"+IntegerToString(z),colX[z],66,head[z],Ink,10,"",true);
   for(int j=0;j<n;j++)
   {
      if(redrawAll || data[start+j].changed)MatrixRow(j,start+j,data[start+j],w);
      data[start+j].changed=false;
   }
   Reading r=data[chosen];string tip=Describe(r);
   Box("detail",10,y+3,w-4,113,Mid);
   Label("a",18,y+8,ShortName(r.name,16)+"   /   "+r.action+"   /   "+ShortName(r.reason,(w<530?20:50)),Accent(r.action),10,tip,true);
   bool ok=r.good && !r.stale;
   Label("b",18,y+29,ok?"D1 "+r.structure+"  |  M15 "+Move(r)+" "+Age(r)+"  |  M5 "+Micro(r)+"  |  "+r.location:"No active assessment",Ink,9,tip);
   Label("c",18,y+49,ok?"H4 typical "+Pts(r,r.typical)+" pts  |  Eff "+F(r.eff,0)+"%  |  Cost "+F(r.costPct)+"%  |  Room "+Room(r):"",Ink,9,tip);
   Label("d",18,y+69,ok?"H1 "+r.phase+" "+Price(r,r.lo)+" - "+Price(r,r.hi)+"  |  Invalid "+Invalidation(r):"",Ink,9,tip);
   string msg=switchStatus!=""?switchStatus:(ok?"M15 close "+TimeToString(r.bar,TIME_DATE|TIME_MINUTES)+"  |  "+(ExtraCostBps>0?"Spread + fees":"Spread only"):"Check symbol, connection and available bars");
   Label("e",18,y+90,msg,switchStatus!=""?Amber:Dim,9,tip);
}
void Click(string id)
{
   if(id==tag+"next"){page=(page+1)%((total+capacity-1)/capacity);switchStatus="";}
   else if(id==tag+"prev"){page=(page+(total+capacity-1)/capacity-1)%((total+capacity-1)/capacity);switchStatus="";}
   else if(StringFind(id,tag+"select")==0)
   {
      int row=(int)StringToInteger(StringSubstr(id,StringLen(tag+"select")));
      int pos=page*capacity+row;
      if(row<0 || row>=capacity || pos<0 || pos>=total)return;
      chosen=pos;switchStatus="";
      string target=data[pos].name;
      // Preserve the current chart period and all broker symbol suffixes.
      // The command is queued asynchronously. MT5 may reinitialize the scanner.
      if(ClickSymbolToChangeChart && target!=_Symbol)
      {
         ResetLastError();
         if(!SymbolSelect(target,true))
            switchStatus="Cannot select "+target+" ("+IntegerToString(GetLastError())+")";
         else if(!ChartSetSymbolPeriod(0,target,_Period))
            switchStatus="Chart switch failed ("+IntegerToString(GetLastError())+")";
         else
            switchStatus="Opening "+target+"...";
         if(StringFind(switchStatus,"Opening ")!=0)Print("GoldBug: ",switchStatus);
      }
   }
   else return;
   dirty=true;redrawAll=true;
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
   if(!MathIsValidNumber(ExtraCostBps) || ExtraCostBps<0 || DashboardScale<75 || DashboardScale>225)return INIT_PARAMETERS_INCORRECT;
   tag=GB_PREFIX+IntegerToString((long)GetMicrosecondCount())+"_";
   IndicatorSetString(INDICATOR_SHORTNAME,GB_TITLE);
   total=0;cursor=0;page=0;chosen=0;dirty=true;redrawAll=true;focusCurrent=true;shown=-1;lastW=0;switchStatus="";
   Universe();
   for(int i=0;i<total;i++)if(data[i].name==_Symbol){chosen=i;break;}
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
