#property copyright "Original research implementation for Ismael Barba"
#property version "2.51"
#property strict
#property indicator_chart_window
#property indicator_buffers 43
#property indicator_plots 43
#ifndef GB_SCAN_ENGINE_MQH
#define GB_SCAN_ENGINE_MQH
#ifndef GB_SCAN_SERIES_MQH
#define GB_SCAN_SERIES_MQH
// Original research implementation. No third-party indicator dependency.
#ifndef GB_TREND_KERNEL_MQH
#define GB_TREND_KERNEL_MQH
enum GB_CANDLE_MODE
{
   GB_CLOSED_CANDLE=0, // Closed candle - confirmed
   GB_LIVE_CANDLE=1    // Live candle - provisional
};
enum GB_METHOD { GB_GANN=0, GB_SUPERTREND=1, GB_GANN_BREAKOUT=2 };
struct GBConfig
{
   int hilo,st_period,risk_period,breakout,warmup;
   double multiplier;
};
struct GBState
{
   datetime time;
   int count,gann,supertrend;
   double close,high,low,gline,gupper,glower,stline,supper,slower;
   double atr,risk_atr,tr_sum,risk_sum;
   bool breakout_up,breakout_down,ready;
};
void GBEmpty(GBState &s)
{
   s.time=0;s.count=0;s.gann=0;s.supertrend=0;s.close=0;s.high=0;s.low=0;
   s.gline=EMPTY_VALUE;s.gupper=EMPTY_VALUE;s.glower=EMPTY_VALUE;
   s.stline=EMPTY_VALUE;s.supper=EMPTY_VALUE;s.slower=EMPTY_VALUE;
   s.atr=0;s.risk_atr=0;s.tr_sum=0;s.risk_sum=0;
   s.breakout_up=false;s.breakout_down=false;s.ready=false;
}
// hi_average / lo_average and breakout bounds EXCLUDE this candle.
// ATR includes this completed candle; RMA is seeded by mean(first n TRs).
void GBAdvance(const GBConfig &cfg,const GBState &p,GBState &s,
               const datetime stamp,const double high,const double low,const double close,
               const bool have_hilo,const double hi_average,const double lo_average,
               const bool have_breakout,const double range_high,const double range_low)
{
   GBEmpty(s);s.time=stamp;s.count=p.count+1;s.close=close;s.high=high;s.low=low;
   double tr=high-low;
   if(p.count>0)tr=MathMax(tr,MathMax(MathAbs(high-p.close),MathAbs(low-p.close)));
   s.tr_sum=p.tr_sum+(s.count<=cfg.st_period ? tr:0.0);
   s.risk_sum=p.risk_sum+(s.count<=cfg.risk_period ? tr:0.0);
   if(s.count==cfg.st_period)s.atr=s.tr_sum/cfg.st_period;
   else if(s.count>cfg.st_period)s.atr=(p.atr*(cfg.st_period-1)+tr)/cfg.st_period;
   if(s.count==cfg.risk_period)s.risk_atr=s.risk_sum/cfg.risk_period;
   else if(s.count>cfg.risk_period)s.risk_atr=(p.risk_atr*(cfg.risk_period-1)+tr)/cfg.risk_period;
   s.gann=p.gann;
   if(have_hilo)
   {
      s.gupper=hi_average;s.glower=lo_average;
      if(close>hi_average)s.gann=1;
      else if(close<lo_average)s.gann=-1;
      if(s.gann!=0)s.gline=(s.gann==1 ? lo_average:hi_average);
   }
   if(s.count>=cfg.st_period)
   {
      double bu=(high+low)*0.5+cfg.multiplier*s.atr;
      double bl=(high+low)*0.5-cfg.multiplier*s.atr;
      if(p.count<cfg.st_period)
      {
         s.supper=bu;s.slower=bl;s.supertrend=-1;
      }
      else
      {
         s.supper=(bu<p.supper || p.close>p.supper ? bu:p.supper);
         s.slower=(bl>p.slower || p.close<p.slower ? bl:p.slower);
         if(p.supertrend==-1)s.supertrend=(close>s.supper ? 1:-1);
         else s.supertrend=(close<s.slower ? -1:1);
      }
      s.stline=(s.supertrend==1 ? s.slower:s.supper);
   }
   s.breakout_up=(have_breakout && close>range_high);
   s.breakout_down=(have_breakout && close<range_low);
   s.ready=(s.count>=cfg.warmup && have_hilo && have_breakout && s.risk_atr>0);
}
int GBDirection(const GBState &s,const GB_METHOD method)
{return(method==GB_SUPERTREND ? s.supertrend:s.gann);}
// A true reversal only: initialization from zero does not create an entry.
int GBSignal(const GBState &p,const GBState &s,const GBState &higher,const GB_METHOD method)
{
   if(!p.ready || !s.ready || !higher.ready)return 0;
   int old=GBDirection(p,method),now=GBDirection(s,method);
   if(old==0 || now==old || now!=GBDirection(higher,method))return 0;
   if(method==GB_GANN_BREAKOUT && !(now==1 ? s.breakout_up:s.breakout_down))return 0;
   return now;
}
#endif




// CFB adaptation covered by Mozilla Public License 2.0. https://mozilla.org/MPL/2.0/
// MT5 implementation of the publicly published CFB Adaptive Gann HiLo
// Activator Histogram by Loxx (TradingView jZqlUHwp, June 21 2022).
#ifndef GB_CFB_TREND_MQH
#define GB_CFB_TREND_MQH
struct CfbConfig
{
   bool enabled;
   int normal,depth,smooth,short_limit,long_limit,jurik_length;
   double phase,smooth_phase;
   int source;
};
struct CfbJurik
{
   double high,low,vsum,avolty,ma,det,e2,jma,volty;
};
struct CfbSample
{
   double price,movement,weighted,prices,aux,pre;
};
struct CfbPoint
{
   CfbJurik first,second,high,low;
   double line;
};

void CfbFilter(const double source,const int length,const double phase,
               const CfbJurik &p,const double old_vol,CfbJurik &v)
{
   double root=MathSqrt(0.5*(length-1));
   double len1=(root>0 ? MathMax(MathLog(root)/MathLog(2.0)+2,0):0);
   double len2=root*len1,pow1=MathMax(len1-2,0.5);
   double beta=0.45*(length-1)/(0.45*(length-1)+2);
   double div=1.0/(10+0.1*MathMin(MathMax(length-10,0),100));
   double phase_ratio=1.5+0.01*MathMax(-100,MathMin(100,phase));
   double d1=source-p.high,d2=source-p.low;
   v.volty=MathMax(MathAbs(d1),MathAbs(d2));
   v.vsum=p.vsum+div*(v.volty-old_vol);
   v.avolty=p.avolty+2.0/(MathMax(4.0*length,30)+1)*(v.vsum-p.avolty);
   double relative=(v.avolty>0 ? v.volty/v.avolty:0);
   double power=MathPow(MathMax(1,MathMin(MathPow(len1,1.0/pow1),relative)),pow1);
   double kv=MathPow(len2/(len2+1),MathSqrt(power));
   v.high=(d1>0 ? source:source-kv*d1);
   v.low=(d2<0 ? source:source-kv*d2);
   double alpha=MathPow(beta,power);
   v.ma=(1-alpha)*source+alpha*p.ma;
   v.det=(source-v.ma)*(1-beta)+beta*p.det;
   v.e2=(v.ma+phase_ratio*v.det-p.jma)*MathPow(1-alpha,2)+alpha*alpha*p.e2;
   v.jma=v.e2+p.jma;
}
class CCfbTrend
{
   CfbSample m_history[];
   CfbPoint m_recent[11];
   CfbConfig m_cfg;
   int m_depths[20],m_size,m_cap,m_seen;
   bool Available(const int index){return index>=0 && index<m_seen && index>=m_seen-m_cap;}
   double Source(const MqlRates &r)
   {
      switch(m_cfg.source)
      {
         case 1:return r.close;
         case 2:return r.open;
         case 3:return r.high;
         case 4:return r.low;
         case 5:return (r.high+r.low)*0.5;
         case 6:return (r.high+r.low+r.close)/3.0;
         case 7:return (r.open+r.high+r.low+r.close)*0.25;
      }
      return (r.high+r.low+2*r.close)*0.25;
   }
public:
   void Setup(const CfbConfig &cfg)
   {
      m_cfg=cfg;m_seen=0;m_size=2*cfg.depth;m_cap=0;
      ArrayFree(m_history);
      if(!cfg.enabled)return;
      int d=2;
      for(int k=0;k<m_size;k++){m_depths[k]=d;d+=1<<(k/2);}
      m_cap=(int)MathMax(m_depths[m_size-1]+2,MathMax(cfg.normal,cfg.smooth*2+2));
   }
   int Evaluate(const MqlRates &r,const bool commit)
   {
      if(!m_cfg.enabled)return 0;
      if(ArraySize(m_history)!=m_cap && ArrayResize(m_history,m_cap)!=m_cap)return 0;
      int t=m_seen;
      CfbPoint p,v,old;ZeroMemory(p);ZeroMemory(v);ZeroMemory(old);
      CfbSample sample,prior;ZeroMemory(sample);ZeroMemory(prior);
      if(t>0){p=m_recent[(t-1)%11];prior=m_history[(t-1)%m_cap];}
      if(t>=10)old=m_recent[(t-10)%11];
      sample.price=Source(r);
      double movement=MathAbs(sample.price-prior.price);
      sample.movement=prior.movement+movement;
      sample.weighted=prior.weighted+t*movement;
      sample.prices=prior.prices+sample.price;
      double past=0;
      int lag=t-m_cfg.smooth;
      // The later Pine branch has its own series buffer. Its array.get call
      // commits the final loop value once per bar.
      if(lag>m_cfg.smooth && Available(lag))past=m_history[lag%m_cap].aux;
      double sum=0,weighted=0,even=1,odd=1;
      for(int k=0;k<m_size;k++)
      {
         int d=m_depths[k];CfbSample cutoff;ZeroMemory(cutoff);
         if(Available(t-d))cutoff=m_history[(t-d)%m_cap];
         double count=sample.movement-cutoff.movement;
         double denom=(d+t)*count-(sample.weighted-cutoff.weighted);
         double prices=prior.prices;
         if(Available(t-d-1))prices-=m_history[(t-d-1)%m_cap].prices;
         double aux=(count>0 && denom>0 ? MathAbs(d*sample.price-prices)/denom:0);
         if(k==m_size-1)sample.aux=aux;
         double e=0;
         if(t>m_cfg.smooth)e=(aux-past)/m_cfg.smooth;
         else if(t>0)
         {
            // The early branch's separate history expression begins at bar 0.
            for(int j=0;j<t;j++)if(Available(j))e+=m_history[j%m_cap].aux;
            e/=t;
         }
         double x;
         if(k%2==0){x=even*e;even*=1-x;}
         else{x=odd*e;odd*=1-x;}
         sum+=x*x;weighted+=x*x*d;
      }
      sample.pre=EMPTY_VALUE;
      if(t>5)
      {
         CfbFilter((sum>0 ? weighted/sum:0),m_cfg.jurik_length,m_cfg.smooth_phase,p.first,old.first.volty,v.first);
         CfbFilter(v.first.jma,m_cfg.jurik_length,m_cfg.smooth_phase,p.second,old.second.volty,v.second);
         sample.pre=v.second.jma;
      }
      double min=sample.pre,max=sample.pre;
      for(int j=t-1;j>=0 && j>t-m_cfg.normal;j--)
      {
         double x=m_history[j%m_cap].pre;
         if(x==EMPTY_VALUE)continue;
         if(min==EMPTY_VALUE){min=x;max=x;}
         min=MathMin(min,x);max=MathMax(max,x);
      }
      double ratio=(sample.pre!=EMPTY_VALUE && max>min ? (sample.pre-min)/(max-min):0.5);
      int length=(int)MathCeil(m_cfg.short_limit+ratio*(m_cfg.long_limit-m_cfg.short_limit));
      CfbFilter(r.high,length,m_cfg.phase,p.high,old.high.volty,v.high);
      CfbFilter(r.low,length,m_cfg.phase,p.low,old.low.volty,v.low);
      v.line=(r.close>p.high.jma ? v.low.jma:(r.close<p.low.jma ? v.high.jma:p.line));
      if(commit){m_history[t%m_cap]=sample;m_recent[t%11]=v;m_seen++;}
      return(r.close>v.line ? 1:(r.close<v.line ? -1:0));
   }
};
#endif

struct ScanCandle { GBState value;datetime confirmed,changed_gann,changed_st,changed_cfb; int cfb; };
class CScanSeries
{
private:
   ScanCandle m_data[];
   GBConfig m_config;
   CCfbTrend m_cfb;
   string m_symbol;
   ENUM_TIMEFRAMES m_tf;
   int m_seed,m_cap;
public:
   void Setup(const string symbol,const ENUM_TIMEFRAMES tf,const GBConfig &cfg,const CfbConfig &cfb,const int seed,const int cap)
   {m_symbol=symbol;m_tf=tf;m_config=cfg;m_seed=seed;m_cap=cap;ArrayResize(m_data,0);m_cfb.Setup(cfb);}
   int Count(){return ArraySize(m_data);}
   bool Get(const int at,ScanCandle &s){if(at<0 || at>=Count())return false;s=m_data[at];return true;}
   int AtClose(const datetime stamp)
   {
      int lo=0,hi=Count()-1,result=-1;
      while(lo<=hi){int mid=(lo+hi)/2;if(m_data[mid].confirmed<=stamp){result=mid;lo=mid+1;}else hi=mid-1;}
      return result;
   }
   bool BoundsBefore(const int at,const int count,double &highest,double &lowest)
   {
      highest=-DBL_MAX;lowest=DBL_MAX;if(at<count)return false;
      for(int j=at-count;j<at;j++){highest=MathMax(highest,m_data[j].value.high);lowest=MathMin(lowest,m_data[j].value.low);}
      return true;
   }
   // Project shift 0 from the last COMPLETED state on every sample. Never
   // feed a previous live projection back into ATR or the Gann recurrence.
   // confirmed carries SAMPLE time here, not a candle-close confirmation.
   bool Live(const datetime now,ScanCandle &s)
   {
      int n=Count();if(n<1)return false;
      MqlRates r[];ArraySetAsSeries(r,false);
      if(CopyRates(m_symbol,m_tf,0,1,r)!=1 || r[0].time>now ||
         r[0].time<=m_data[n-1].value.time || m_data[n-1].value.time!=iTime(m_symbol,m_tf,1) ||
         !(bool)SeriesInfoInteger(m_symbol,m_tf,SERIES_SYNCHRONIZED))return false;
      bool hh=n>=m_config.hilo,hb=n>=m_config.breakout;
      double ah=0,al=0,rh=-DBL_MAX,rl=DBL_MAX;
      if(hh)for(int j=n-m_config.hilo;j<n;j++){ah+=m_data[j].value.high;al+=m_data[j].value.low;}
      if(hh){ah/=m_config.hilo;al/=m_config.hilo;}
      if(hb)for(int j=n-m_config.breakout;j<n;j++){rh=MathMax(rh,m_data[j].value.high);rl=MathMin(rl,m_data[j].value.low);}
      GBState prior=m_data[n-1].value;
      GBAdvance(m_config,prior,s.value,r[0].time,r[0].high,r[0].low,r[0].close,hh,ah,al,hb,rh,rl);
      s.cfb=m_cfb.Evaluate(r[0],false);
      s.changed_cfb=(s.cfb!=m_data[n-1].cfb ? now:m_data[n-1].changed_cfb);
      s.confirmed=now;s.changed_gann=m_data[n-1].changed_gann;s.changed_st=m_data[n-1].changed_st;
      if(s.value.gann!=prior.gann)s.changed_gann=now;
      if(s.value.supertrend!=prior.supertrend)s.changed_st=now;
      return true;
   }
   bool Refresh(const datetime now)
   {
      int n=Count();datetime expected=iTime(m_symbol,m_tf,1);
      if(n>0 && expected>0 && m_data[n-1].value.time==expected)
         return(bool)SeriesInfoInteger(m_symbol,m_tf,SERIES_SYNCHRONIZED);
      MqlRates r[];ArraySetAsSeries(r,false);int copied=0;
      if(n==0)
      {
         int available=Bars(m_symbol,m_tf),wanted=(available>1 ? (int)MathMin(available,m_seed):m_seed);
         copied=CopyRates(m_symbol,m_tf,0,wanted,r);
      }
      else copied=CopyRates(m_symbol,m_tf,m_data[n-1].value.time,now,r);
      if(copied<0)return false;
      for(int k=0;k+1<copied;k++)
      {
         if(r[k+1].time>now)break;n=Count();
         if(n>0 && r[k].time<=m_data[n-1].value.time)continue;
         GBState p,v;if(n>0)p=m_data[n-1].value;else GBEmpty(p);
         bool hh=n>=m_config.hilo,hb=n>=m_config.breakout;
         double ah=0,al=0,rh=-DBL_MAX,rl=DBL_MAX;
         if(hh)for(int j=n-m_config.hilo;j<n;j++){ah+=m_data[j].value.high;al+=m_data[j].value.low;}
         if(hh){ah/=m_config.hilo;al/=m_config.hilo;}
         if(hb)for(int j=n-m_config.breakout;j<n;j++){rh=MathMax(rh,m_data[j].value.high);rl=MathMin(rl,m_data[j].value.low);}
         GBAdvance(m_config,p,v,r[k].time,r[k].high,r[k].low,r[k].close,hh,ah,al,hb,rh,rl);
         ScanCandle s;s.value=v;s.confirmed=r[k+1].time;
         s.changed_gann=(n>0 ? m_data[n-1].changed_gann:0);s.changed_st=(n>0 ? m_data[n-1].changed_st:0);
         if(v.gann!=p.gann)s.changed_gann=s.confirmed;if(v.supertrend!=p.supertrend)s.changed_st=s.confirmed;
         if(ArrayResize(m_data,n+1,1024)!=n+1)return false;
         s.cfb=m_cfb.Evaluate(r[k],true);
         s.changed_cfb=(n==0 || s.cfb!=m_data[n-1].cfb ? s.confirmed:m_data[n-1].changed_cfb);
         m_data[n]=s;
         if(Count()>m_cap)ArrayRemove(m_data,0,Count()-m_cap);
      }
      n=Count();expected=iTime(m_symbol,m_tf,1);
      return n>0 && expected>0 && m_data[n-1].value.time==expected &&
             (bool)SeriesInfoInteger(m_symbol,m_tf,SERIES_SYNCHRONIZED);
   }
};
#endif


#ifndef GB_SCAN_POLICY_MQH
#define GB_SCAN_POLICY_MQH
// Causal six-timeframe setup state machine. Also tested as native C++.
#ifndef SIX_LOCK_MACHINE_MQH
#define SIX_LOCK_MACHINE_MQH
enum LOCK_ROLE { LOCK_PARENT=0,LOCK_PULLBACK=1,LOCK_TRIGGER=2 };
enum LOCK_RULE { LOCK_ANY_PULLBACK=0,LOCK_ALL_PULLBACKS=1 };
enum LOCK_STAGE { LOCK_WAITING=0,LOCK_ALIGNED=1,LOCK_PULLING=2,LOCK_RECOVERING=3,LOCK_VALID=4,LOCK_CANCELLED=5 };
enum LOCK_REASON
{
   LR_WAIT_ALIGNMENT=0,LR_DATA=1,LR_WAIT_PULLBACK=2,LR_WAIT_RECOVERY=3,
   LR_MORE_PULLBACKS=4,LR_PARENT_LOST=5,LR_EXPIRED=6,LR_STRUCTURE=7,
   LR_VALID=8,LR_SHALLOW=9
};
struct LockConfig
{
   LOCK_ROLE role[7];
   int slots;
   LOCK_RULE rule;
   int expiry;
   bool structure,wick_break;
};
struct LockObservation
{
   datetime closed;
   int dir[7];
   bool ready[7],bounds_ready;
   double close,high,low,buy_bound,sell_bound;
};
struct LockMemory
{
   LOCK_STAGE stage;
   LOCK_REASON reason;
   int bias,seen_mask,age,signal;
   datetime last_decision,pullback_started,last_entry;
   double boundary;
};
void LockReset(LockMemory &m)
{
   m.stage=LOCK_WAITING;m.reason=LR_WAIT_ALIGNMENT;m.bias=0;m.seen_mask=0;
   m.age=0;m.signal=0;m.last_decision=0;m.pullback_started=0;m.last_entry=0;m.boundary=EMPTY_VALUE;
}
void LockArm(LockMemory &m,const int bias,const LOCK_REASON reason)
{
   m.stage=LOCK_ALIGNED;m.reason=reason;m.bias=bias;m.seen_mask=0;
   m.age=0;m.pullback_started=0;m.boundary=EMPTY_VALUE;
}
void LockCancel(LockMemory &m,const LOCK_REASON reason)
{
   m.stage=LOCK_CANCELLED;m.reason=reason;m.seen_mask=0;m.age=0;
   m.pullback_started=0;m.boundary=EMPTY_VALUE;
}
// Exactly one invocation per distinct completed decision candle. Out-of-order or
// duplicate calls do nothing; an event belongs to its original last_decision.
bool LockStep(const LockConfig &c,LockMemory &m,const LockObservation &o,const int age_increment=1)
{
   if(o.closed<=m.last_decision)return false;
   m.last_decision=o.closed;m.signal=0;
   int slots=(c.slots==7 ? 7:6);
   int common=o.dir[0],required=0;
   for(int i=0;i<slots;i++)
   {
      if(!o.ready[i] || o.dir[i]==0)
      {
         m.stage=LOCK_WAITING;m.reason=LR_DATA;m.bias=0;m.seen_mask=0;m.age=0;
         m.boundary=EMPTY_VALUE;m.pullback_started=0;return true;
      }
      if(o.dir[i]!=common)common=0;
      if(c.role[i]==LOCK_PULLBACK)required|=(1<<i);
   }
   if(m.stage==LOCK_WAITING || m.stage==LOCK_CANCELLED)
   {
      m.bias=0;
      if(common!=0)LockArm(m,common,LR_WAIT_PULLBACK);
      else {m.stage=LOCK_WAITING;m.reason=LR_WAIT_ALIGNMENT;}
      return true;
   }
   // After an entry, start a genuinely new pullback cycle, not another entry.
   if(m.stage==LOCK_VALID)LockArm(m,m.bias,LR_WAIT_PULLBACK);
   for(int i=0;i<slots;i++)
      if(c.role[i]==LOCK_PARENT && o.dir[i]!=m.bias)
      {LockCancel(m,LR_PARENT_LOST);return true;}
   bool active=(m.stage==LOCK_PULLING || m.stage==LOCK_RECOVERING);
   if(active)
   {
      m.age+=age_increment;
      if(c.expiry>0 && m.age>c.expiry){LockCancel(m,LR_EXPIRED);return true;}
   }
   int opposing=0;
   for(int i=0;i<slots;i++)
      if(c.role[i]==LOCK_PULLBACK && o.dir[i]==-m.bias)opposing|=(1<<i);
   if(!active && opposing!=0)
   {
      if(c.structure && !o.bounds_ready)
      {LockCancel(m,LR_DATA);return true;}
      m.stage=LOCK_PULLING;m.age=0;m.pullback_started=o.closed;
      m.boundary=(c.structure ? (m.bias==1 ? o.buy_bound:o.sell_bound):EMPTY_VALUE);
      active=true;
   }
   if(!active){m.reason=LR_WAIT_PULLBACK;return true;}
   m.seen_mask|=opposing;
   if(c.structure)
   {
      double price=(c.wick_break ? (m.bias==1 ? o.low:o.high):o.close);
      if((m.bias==1 && price<m.boundary) || (m.bias==-1 && price>m.boundary))
      {LockCancel(m,LR_STRUCTURE);return true;}
   }
   bool qualified=(c.rule==LOCK_ANY_PULLBACK ? m.seen_mask!=0:(m.seen_mask&required)==required);
   if(common==m.bias)
   {
      if(qualified)
      {m.stage=LOCK_VALID;m.signal=m.bias;m.reason=LR_VALID;m.last_entry=o.closed;}
      else LockArm(m,m.bias,LR_SHALLOW);
      return true;
   }
   bool recovered=false;
   for(int i=0;i<slots;i++)if((m.seen_mask&(1<<i))!=0 && o.dir[i]==m.bias)recovered=true;
   m.stage=(recovered ? LOCK_RECOVERING:LOCK_PULLING);
   m.reason=(qualified ? LR_WAIT_RECOVERY:LR_MORE_PULLBACKS);
   return true;
}
#endif



// A highlight is a recent event, not merely a directional color.
bool ScanOpportunity(const bool ready,const int event_side,const int direction,const int parent_direction,
                     const int age,const int lifespan)
{return ready && event_side!=0 && direction==event_side && parent_direction==event_side && age>=0 && age<lifespan;}
int ScanParentSlot(const int slot,const int &seconds[])
{
   int result=-1;
   for(int j=0;j<ArraySize(seconds);j++)if(seconds[j]>seconds[slot] && (result<0 || seconds[j]<seconds[result]))result=j;
   return result;
}
void ScanLocalRules(LockConfig &c,const int expiry,const bool structure,const bool wick)
{
   c.slots=6;
   c.role[0]=LOCK_PARENT;c.role[1]=LOCK_PULLBACK;
   for(int i=2;i<6;i++)c.role[i]=LOCK_TRIGGER;
   c.rule=LOCK_ANY_PULLBACK;c.expiry=expiry;c.structure=structure;c.wick_break=wick;
}
#endif


struct ScanConfig
{
   ENUM_TIMEFRAMES tf[7];
   GBConfig trend;
   CfbConfig cfb;
   bool slot_live[7],use_cfb;
   LockConfig full_rules;
   bool supertrend,live;
   int seed,cap,local_expiry,structure_lookback,fresh_local,fresh_full;
   double structure_buffer;
};
ENUM_TIMEFRAMES ScanNextHigher(const ENUM_TIMEFRAMES tf)
{
   ENUM_TIMEFRAMES list[]={PERIOD_M1,PERIOD_M2,PERIOD_M3,PERIOD_M4,PERIOD_M5,PERIOD_M6,PERIOD_M10,
      PERIOD_M12,PERIOD_M15,PERIOD_M20,PERIOD_M30,PERIOD_H1,PERIOD_H2,PERIOD_H3,PERIOD_H4,
      PERIOD_H6,PERIOD_H8,PERIOD_H12,PERIOD_D1,PERIOD_W1,PERIOD_MN1};
   for(int i=0;i<ArraySize(list);i++)if(PeriodSeconds(list[i])>PeriodSeconds(tf))return list[i];
   return PERIOD_CURRENT; // MN1 has no larger built-in parent.
}
class CScanRow
{
private:
   CScanSeries m_series[9];
   ScanConfig m_cfg;
   LockConfig m_local_rules;
   LockMemory m_full,m_local[7];
   int m_parent[7],m_clock,m_total,m_slots;
   ENUM_TIMEFRAMES m_tf[9];
   datetime m_full_processed,m_local_processed[7],m_full_event,m_local_event[7];
   int m_full_side,m_local_side[7];
   bool m_initialized,m_ready,m_ever_loaded,m_core_synced,m_synced[9],m_full_usable,m_local_usable[7];
   string m_symbol,m_error,m_reason;
   datetime m_asof;
   ScanCandle m_live[9];
   bool m_live_ok[9];
   datetime m_live_seen,m_live_changed[9],m_live_bar[9];
   int m_live_dir[9];

   bool UseLive(const int i){return i<m_slots && m_cfg.slot_live[i];}
   datetime DirectionChange(const ScanCandle &s){return(m_cfg.use_cfb ? s.changed_cfb:(m_cfg.supertrend ? s.changed_st:s.changed_gann));}
   int Dir(const ScanCandle &s){return(m_cfg.use_cfb ? s.cfb:(m_cfg.supertrend ? s.value.supertrend:s.value.gann));}
   void Observe(const ScanCandle &d,const int series_index,const int at,LockObservation &o)
   {
      o.closed=d.confirmed;o.close=d.value.close;o.high=d.value.high;o.low=d.value.low;
      double rh=0,rl=0;o.bounds_ready=m_series[series_index].BoundsBefore(at,m_cfg.structure_lookback,rh,rl);
      o.buy_bound=rl-m_cfg.structure_buffer*d.value.risk_atr;o.sell_bound=rh+m_cfg.structure_buffer*d.value.risk_atr;
   }
   // Live sequence memory starts at attachment/reinitialization, never by
   // replaying completed OHLC as if the intrabar path had been observed.
   void ResetLiveCycle()
   {
      LockReset(m_full);m_full_usable=false;m_initialized=false;
      for(int i=0;i<m_slots;i++){LockReset(m_local[i]);m_local_usable[i]=false;}
   }
   bool UpdateLive(const datetime now)
   {
      if(now<=m_live_seen)return false;
      bool was_initialized=m_initialized;
      bool gap=(m_live_seen>0 && now-m_live_seen>=PeriodSeconds(m_tf[m_clock]));
      if(gap){ResetLiveCycle();was_initialized=false;}
      int elapsed[9];
      for(int i=0;i<m_total;i++)
      {
         elapsed[i]=(m_live_bar[i]>0 && !gap ? iBarShift(m_symbol,m_tf[i],m_live_bar[i],false):0);
         if(elapsed[i]<0){ResetLiveCycle();was_initialized=false;elapsed[i]=0;}
         m_live_ok[i]=m_synced[i] && (UseLive(i) ? m_series[i].Live(now,m_live[i]):m_series[i].Get(m_series[i].Count()-1,m_live[i]));
         if(!m_live_ok[i]){m_live_dir[i]=0;m_live_changed[i]=0;continue;}
         int d=Dir(m_live[i]);
         if(!UseLive(i) || m_live_dir[i]==0)m_live_changed[i]=DirectionChange(m_live[i]);
         else if(d!=m_live_dir[i])m_live_changed[i]=now;
         m_live_dir[i]=d;
      }
      m_core_synced=m_live_ok[m_clock];
      for(int i=0;i<m_slots;i++)if(!m_live_ok[i])m_core_synced=false;
      if(!m_core_synced)
      {
         ResetLiveCycle();m_ready=false;m_live_seen=0;
         for(int i=0;i<m_total;i++)m_live_bar[i]=0;
         m_reason="Waiting for live candle data; cycle reset";return false;
      }
      m_asof=now;
      LockObservation o;Observe(m_live[m_clock],m_clock,m_series[m_clock].Count()-(UseLive(m_clock) ? 0:1),o);o.closed=now;
      for(int i=0;i<m_slots;i++){o.dir[i]=Dir(m_live[i]);o.ready[i]=m_live[i].value.ready && m_live[m_clock].value.ready && o.dir[i]!=0;}
      LockStep(m_cfg.full_rules,m_full,o,elapsed[m_clock]);
      if(m_full.signal!=0){m_full_event=now;m_full_side=m_full.signal;m_full_usable=true;}
      else if(m_full.stage!=LOCK_ALIGNED && m_full.stage!=LOCK_VALID)m_full_usable=false;
      for(int i=0;i<m_slots;i++)
      {
         int parent=m_parent[i];
         if(parent<0 || !m_live_ok[parent])
         {LockReset(m_local[i]);m_local_usable[i]=false;continue;}
         LockObservation local;Observe(m_live[i],i,m_series[i].Count()-(UseLive(i) ? 0:1),local);local.closed=now;
         local.dir[0]=Dir(m_live[parent]);local.ready[0]=m_live[parent].value.ready && m_live[i].value.ready;
         for(int k=1;k<6;k++){local.dir[k]=Dir(m_live[i]);local.ready[k]=m_live[i].value.ready;}
         LockStep(m_local_rules,m_local[i],local,elapsed[i]);
         if(m_local[i].signal!=0){m_local_event[i]=now;m_local_side[i]=m_local[i].signal;m_local_usable[i]=true;}
         else if(m_local[i].stage!=LOCK_ALIGNED && m_local[i].stage!=LOCK_VALID)m_local_usable[i]=false;
      }
      for(int i=0;i<m_total;i++)if(m_live_ok[i])m_live_bar[i]=iTime(m_symbol,m_tf[i],0);
      m_live_seen=now;m_ready=true;
      for(int i=0;i<m_slots;i++)if(Direction(i)==0)m_ready=false;
      m_initialized=true;m_ever_loaded=true;
      m_reason=(m_ready ? "LIVE provisional snapshot":"Warming up / neutral live direction");
      return was_initialized;
   }

public:
   void Setup(const string symbol,const string error,const ScanConfig &cfg)
   {
      m_symbol=symbol;m_error=error;m_cfg=cfg;m_ready=false;m_initialized=false;m_ever_loaded=false;
      m_live_seen=0;for(int i=0;i<9;i++){m_live_ok[i]=false;m_live_changed[i]=0;m_live_bar[i]=0;m_live_dir[i]=0;}
      m_core_synced=false;m_asof=0;m_full_processed=0;m_full_event=0;m_full_side=0;m_full_usable=false;m_slots=(cfg.full_rules.slots==7 ? 7:6);m_total=m_slots;
      int seconds[];ArrayResize(seconds,m_slots);int fastest=0;
      for(int i=0;i<m_slots;i++){m_tf[i]=cfg.tf[i];seconds[i]=PeriodSeconds(m_tf[i]);if(seconds[i]<seconds[fastest])fastest=i;}
      ENUM_TIMEFRAMES fallback=ScanNextHigher(m_tf[fastest]);
      for(int i=0;i<m_slots;i++)
      {
         m_parent[i]=ScanParentSlot(i,seconds);
         if(m_parent[i]<0)
         {
            fallback=ScanNextHigher(m_tf[i]);
            if(fallback!=PERIOD_CURRENT){m_parent[i]=m_slots;m_tf[m_slots]=fallback;m_total=m_slots+1;}
         }
      }
      m_clock=fastest;
      for(int i=0;i<m_slots;i++)if(seconds[i]%seconds[fastest]!=0)
      {m_clock=m_total;m_tf[m_total]=PERIOD_M1;m_total++;break;}
      for(int i=0;i<m_total;i++){m_series[i].Setup(symbol,m_tf[i],cfg.trend,cfg.cfb,cfg.seed,cfg.cap);m_synced[i]=false;}
      LockReset(m_full);ScanLocalRules(m_local_rules,cfg.local_expiry,cfg.full_rules.structure,cfg.full_rules.wick_break);
      for(int i=0;i<m_slots;i++){LockReset(m_local[i]);m_local_processed[i]=0;m_local_event[i]=0;m_local_side[i]=0;m_local_usable[i]=false;}
      m_reason=(error!="" ? error:"Loading histories");
   }
   string Symbol(){return m_symbol;}
   string Error(){return m_error;}
   bool Ready(){return m_ready;}
   bool Loaded(){return m_ever_loaded;}
   datetime AsOf(){return m_asof;}
   string StatusReason()
   {
      if(!m_ready)return m_reason;
      if(m_full.reason==LR_WAIT_PULLBACK)return "Waiting for a designated pullback slot to reverse";
      if(m_full.reason==LR_WAIT_RECOVERY)return "Pullback qualified; waiting for all Time Locks to recover";
      if(m_full.reason==LR_MORE_PULLBACKS)return "Waiting for remaining ALL pullback reversals";
      if(m_full.reason==LR_PARENT_LOST)return "Parent direction invalidated the setup";
      if(m_full.reason==LR_EXPIRED)return "Pullback expired; wait for new alignment";
      if(m_full.reason==LR_STRUCTURE)return "Frozen structural boundary was broken";
      if(m_full.reason==LR_VALID)return (m_cfg.live ? "LIVE provisional continuation event observed":"Full Time Lock continuation event confirmed");
      if(m_full.reason==LR_SHALLOW)return "Shallow ALL-mode pullback discarded; rearmed";
      return "Waiting for initial full timeframe alignment";
   }
   ENUM_TIMEFRAMES DecisionTF(){return m_tf[m_clock];}
   ENUM_TIMEFRAMES ParentTF(const int slot){return(m_parent[slot]>=0 ? m_tf[m_parent[slot]]:PERIOD_CURRENT);}
   LOCK_STAGE Stage(){return m_full.stage;}
   int Bias(){return m_full.bias;}
   int PullAge(){return m_full.age;}
   int SeenMask(){return m_full.seen_mask;}
   LOCK_REASON Reason(){return m_full.reason;}
   datetime FullSignalTime(){return m_full_event;}
   int FullSignalSide(){return m_full_side;}
   datetime LocalSignalTime(const int slot){return m_local_event[slot];}
   int LocalSignalSide(const int slot){return m_local_side[slot];}
   int Direction(const int slot)
   {if(m_cfg.live)return(m_core_synced && m_live_ok[slot] && m_live[slot].value.ready ? Dir(m_live[slot]):0);ScanCandle s;if(!m_core_synced || !m_series[slot].Get(m_series[slot].AtClose(m_asof),s) || !s.value.ready)return 0;return Dir(s);}
   datetime Changed(const int slot)
   {if(m_cfg.live)return(m_live_ok[slot] ? m_live_changed[slot]:0);ScanCandle s;if(!m_series[slot].Get(m_series[slot].AtClose(m_asof),s))return 0;return DirectionChange(s);}
   LOCK_STAGE LocalStage(const int slot){return m_local[slot].stage;}
   int LocalBias(const int slot){return m_local[slot].bias;}
   int Opportunity(const int slot)
   {
      int parent=m_parent[slot];if(parent<0 || !m_core_synced || !m_synced[parent])return 0;
      if(m_cfg.live)
      {
         int age=(m_local_event[slot]>0 ? iBarShift(m_symbol,m_tf[slot],m_local_event[slot],false):-1);
         bool ok=m_live_ok[slot] && m_live_ok[parent] && m_live[slot].value.ready && m_live[parent].value.ready && m_local_usable[slot];
         return(ScanOpportunity(ok,m_local_side[slot],Direction(slot),Dir(m_live[parent]),age,m_cfg.fresh_local) ? m_local_side[slot]:0);
      }
      ScanCandle current,p;
      int at=m_series[slot].AtClose(m_asof),event_at=m_series[slot].AtClose(m_local_event[slot]);
      if(!m_series[slot].Get(at,current) || !m_series[parent].Get(m_series[parent].AtClose(m_asof),p))return 0;
      int age=(event_at>=0 ? at-event_at:-1);
      bool ok=current.value.ready && p.value.ready && m_local_usable[slot];
      return(ScanOpportunity(ok,m_local_side[slot],Dir(current),Dir(p),age,m_cfg.fresh_local) ? m_local_side[slot]:0);
   }
   int FullOpportunity()
   {
      if(!m_ready || !m_full_usable || m_full_event<=0)return 0;
      if(m_cfg.live)
      {
         int age=iBarShift(m_symbol,m_tf[m_clock],m_full_event,false);
         if(age<0 || age>=m_cfg.fresh_full)return 0;
         for(int i=0;i<m_slots;i++)if(Direction(i)!=m_full_side)return 0;
         return m_full_side;
      }
      int at=m_series[m_clock].AtClose(m_asof),event_at=m_series[m_clock].AtClose(m_full_event);
      if(event_at<0 || at-event_at>=m_cfg.fresh_full)return 0;
      for(int i=0;i<m_slots;i++)if(Direction(i)!=m_full_side)return 0;
      return m_full_side;
   }
   bool Update(const datetime now)
   {
      if(m_error!="")return false;
      bool sync[9];m_core_synced=true;
      for(int i=0;i<m_total;i++){sync[i]=m_series[i].Refresh(now);m_synced[i]=sync[i];}
      for(int i=0;i<m_slots;i++)if(!sync[i])m_core_synced=false;
      if(!sync[m_clock])m_core_synced=false;
      if(!m_core_synced)
      {
         if(m_cfg.live){m_live_seen=0;for(int i=0;i<9;i++){m_live_ok[i]=false;m_live_dir[i]=0;m_live_changed[i]=0;m_live_bar[i]=0;}m_full_processed=0;for(int i=0;i<m_slots;i++)m_local_processed[i]=0;}
         m_ready=false;m_reason="Loading/synchronizing histories";m_full_usable=false;
         LockReset(m_full);m_full.last_decision=m_full_processed;
         for(int i=0;i<m_slots;i++){m_local_usable[i]=false;LockReset(m_local[i]);m_local[i].last_decision=m_local_processed[i];}
         return false;
      }
      if(m_cfg.live)return UpdateLive(now);
      ScanCandle last;if(!m_series[m_clock].Get(m_series[m_clock].Count()-1,last))return false;
      m_asof=last.confirmed;
      int begin=m_series[m_clock].AtClose(m_full_processed)+1;
      // If a long disconnection outlasted the rolling cache, abandon the old cycle.
      ScanCandle first;m_series[m_clock].Get(0,first);
      if(m_full_processed>0 && m_full_processed<first.confirmed)
      {LockReset(m_full);m_full_processed=0;begin=0;m_initialized=false;m_full_usable=false;}
      for(int j=begin;j<m_series[m_clock].Count();j++)
      {
         ScanCandle d;m_series[m_clock].Get(j,d);LockObservation o;Observe(d,m_clock,j,o);
         for(int i=0;i<m_slots;i++)
         {
            ScanCandle s;bool ok=m_series[i].Get(m_series[i].AtClose(o.closed),s);
            o.dir[i]=(ok ? Dir(s):0);o.ready[i]=ok && s.value.ready && d.value.ready && o.dir[i]!=0;
         }
         LockStep(m_cfg.full_rules,m_full,o);m_full_processed=o.closed;
         if(m_full.signal!=0){m_full_event=o.closed;m_full_side=m_full.signal;m_full_usable=true;}
         else if(m_full.stage!=LOCK_ALIGNED && m_full.stage!=LOCK_VALID)m_full_usable=false;
      }
      for(int i=0;i<m_slots;i++)
      {
         int parent=m_parent[i];
         if(parent<0 || !sync[parent])
         {m_local_usable[i]=false;LockReset(m_local[i]);m_local[i].last_decision=m_local_processed[i];continue;}
         int start=m_series[i].AtClose(m_local_processed[i])+1;
         ScanCandle first_child;m_series[i].Get(0,first_child);
         if(m_local_processed[i]>0 && m_local_processed[i]<first_child.confirmed)
         {LockReset(m_local[i]);m_local_processed[i]=0;start=0;m_local_usable[i]=false;}
         for(int j=start;j<m_series[i].Count();j++)
         {
            ScanCandle d,p;m_series[i].Get(j,d);LockObservation o;Observe(d,i,j,o);
            bool ok=m_series[parent].Get(m_series[parent].AtClose(o.closed),p);
            o.dir[0]=(ok ? Dir(p):0);o.ready[0]=ok && p.value.ready;
            for(int k=1;k<6;k++){o.dir[k]=Dir(d);o.ready[k]=d.value.ready;}
            LockStep(m_local_rules,m_local[i],o);m_local_processed[i]=o.closed;
            if(m_local[i].signal!=0){m_local_event[i]=o.closed;m_local_side[i]=m_local[i].signal;m_local_usable[i]=true;}
            else if(m_local[i].stage!=LOCK_ALIGNED && m_local[i].stage!=LOCK_VALID)m_local_usable[i]=false;
         }
      }
      m_ready=true;for(int i=0;i<m_slots;i++)if(Direction(i)==0)m_ready=false;
      bool fresh_update=m_initialized;m_initialized=true;m_ever_loaded=true;
      m_reason=(m_ready ? "Confirmed data":"Warming up / neutral direction");
      return fresh_update;
   }
};
#endif


#ifndef TL_BREAKOUT_READER_MQH
#define TL_BREAKOUT_READER_MQH
#ifndef TL_BREAKOUT_POLICY_MQH
#define TL_BREAKOUT_POLICY_MQH
enum BO_HIGHLIGHT { BO_NONE=0,BO_FULL_UP=1,BO_FULL_DOWN=-1,BO_PAIR_UP=2,BO_PAIR_DOWN=-2,BO_CONFLICT=9 };
struct BOPacket
{
   bool enabled[5],valid[5],full_up,full_down,closed_valid[5];
   double pct[5],closed_pct[5],size[5],closed_size[5]; // size = box height / ATR(14)
   int tf[5],lookback[5],mode[5];
   datetime signal_time[5],closed_time[5],updated;
};
void BOEmpty(BOPacket &p)
{
   p.full_up=false;p.full_down=false;p.updated=0;
   for(int i=0;i<5;i++){p.enabled[i]=false;p.valid[i]=false;p.pct[i]=0;p.size[i]=0;p.closed_size[i]=0;p.tf[i]=0;p.lookback[i]=0;p.mode[i]=0;p.signal_time[i]=0;p.closed_valid[i]=false;p.closed_pct[i]=0;p.closed_time[i]=0;}
}
BO_HIGHLIGHT BOClassify(const BOPacket &p)
{
   int enabled=0;for(int i=0;i<5;i++)if(p.enabled[i])enabled++;
   if(enabled==0)return BO_NONE;
   // These flags come from the exact rendered GoldBug full-row condition.
   // Never replace them with the separate any-three +/-99 rule or rounded text.
   if(p.full_up && p.full_down)return BO_CONFLICT;
   if(p.full_up)return BO_FULL_UP;
   if(p.full_down)return BO_FULL_DOWN;
   int previous=0;bool up=false,down=false;
   for(int i=0;i<5;i++)
   {
      if(!p.enabled[i])continue;
      // An unavailable enabled slot breaks adjacency. Disabled slots are skipped.
      int side=(p.valid[i] ? (p.pct[i]>=100.0 ? 1:(p.pct[i]<=-100.0 ? -1:0)):0);
      if(side==1 && previous==1)up=true;
      if(side==-1 && previous==-1)down=true;
      previous=side;
   }
   if(up && down)return BO_CONFLICT;
   if(up)return BO_PAIR_UP;if(down)return BO_PAIR_DOWN;return BO_NONE;
}
#endif


#endif


#ifndef GB_PIP_COUNTER_MQH
#define GB_PIP_COUNTER_MQH
enum PIP_VIEW { PIPS_SPLIT=0, PIPS_NET=1 };
struct PipSummary
{
   int count,winners,losers,flat,no_sl,quoted;
   bool valid,fx;
   double sum,open_lots,profit,volume,weighted,win_volume,loss_volume,win_weighted,loss_weighted,unit;
   datetime quote_time;
   string units;
};
void PipReset(PipSummary &p)
{
   p.count=0;p.quoted=0;p.no_sl=0;p.sum=0;p.open_lots=0;p.profit=0;p.fx=false;p.winners=0;p.losers=0;p.flat=0;p.valid=true;p.volume=0;p.weighted=0;
   p.win_volume=0;p.loss_volume=0;p.win_weighted=0;p.loss_weighted=0;p.unit=0;p.quote_time=0;p.units="pips";
}
double PipNet(const PipSummary &p){return(p.volume>0 ? p.weighted/p.volume:0);}
double PipPositive(const PipSummary &p){return(p.win_volume>0 ? p.win_weighted/p.win_volume:0);}
double PipNegative(const PipSummary &p){return(p.loss_volume>0 ? p.loss_weighted/p.loss_volume:0);}
// Price movement marked to the executable close side. Pips exclude money costs.
void PipAdd(PipSummary &p,const bool buy,const double entry,const double lots,const double bid,const double ask)
{
   p.count++;
   double mark=(buy ? bid:ask);
   if(!MathIsValidNumber(entry) || !MathIsValidNumber(lots) || lots<=0 || !MathIsValidNumber(mark) ||
      mark<=0 || (bid>0 && ask>0 && ask<bid) || p.unit<=0 || !MathIsValidNumber(p.unit))
   {p.valid=false;return;}
   double value=(buy ? mark-entry:entry-mark)/p.unit;
   p.quoted++;p.sum+=value;p.volume+=lots;p.weighted+=value*lots;
   if(value>1e-8){p.winners++;p.win_volume+=lots;p.win_weighted+=value*lots;}
   else if(value<-1e-8){p.losers++;p.loss_volume+=lots;p.loss_weighted+=value*lots;}
   else p.flat++;
}
double PipAutoUnit(const long mode,const int digits,const double point,const string base,string &units)
{
   bool fx=(mode==SYMBOL_CALC_MODE_FOREX || mode==SYMBOL_CALC_MODE_FOREX_NO_LEVERAGE);
   if(base=="XAU" || base=="XAG" || base=="XPT" || base=="XPD")fx=false;
   units=(fx ? "pips":"pts");
   return(fx ? point*((digits==3 || digits==5) ? 10:1):1.0);
}
class CPipCounter
{
private:
   string m_symbol[64],m_override_symbol[64];
   double m_override_unit[64];
   int m_count,m_overrides;
   long m_magic;
   PipSummary m_data[64];
public:
   bool Setup(const string overrides,const long magic,string &error)
   {
      m_count=0;m_overrides=0;m_magic=magic;error="";
      if(overrides=="")return true;
      string items[];int n=StringSplit(overrides,',',items);
      if(n>64){error="Too many pip-size overrides (maximum 64)";return false;}
      for(int i=0;i<n;i++)
      {
         string pair[];if(StringSplit(items[i],'=',pair)!=2){error="Use exact symbol=price-unit, separated by commas";return false;}
         StringTrimLeft(pair[0]);StringTrimRight(pair[0]);StringTrimLeft(pair[1]);StringTrimRight(pair[1]);
         double size=StringToDouble(pair[1]);
         if(pair[0]=="" || !MathIsValidNumber(size) || size<=0){error="Invalid positive pip-size override";return false;}
         m_data[i].fx=(m_data[i].units=="pips");
         for(int j=0;j<m_overrides;j++)if(m_override_symbol[j]==pair[0]){error="Duplicate pip-size override";return false;}
         m_override_symbol[m_overrides]=pair[0];m_override_unit[m_overrides]=size;m_overrides++;
      }
      return true;
   }
   void AddSymbol(const string symbol)
   {if(m_count<64){m_symbol[m_count]=symbol;PipReset(m_data[m_count]);m_count++;}}
   void Refresh()
   {
      for(int i=0;i<m_count;i++)
      {
         PipReset(m_data[i]);if(m_symbol[i]=="")continue;
         m_data[i].unit=PipAutoUnit(SymbolInfoInteger(m_symbol[i],SYMBOL_TRADE_CALC_MODE),
            (int)SymbolInfoInteger(m_symbol[i],SYMBOL_DIGITS),SymbolInfoDouble(m_symbol[i],SYMBOL_POINT),
            SymbolInfoString(m_symbol[i],SYMBOL_CURRENCY_BASE),m_data[i].units);
         m_data[i].fx=(m_data[i].units=="pips");
         for(int j=0;j<m_overrides;j++)if(m_override_symbol[j]==m_symbol[i])
         {m_data[i].unit=m_override_unit[j];m_data[i].units=(m_data[i].fx ? "pips*":"pts*");break;}
      }
      for(int k=PositionsTotal()-1;k>=0;k--)
      {
         ulong ticket=PositionGetTicket(k);if(ticket==0)continue;
         if(m_magic>=0 && PositionGetInteger(POSITION_MAGIC)!=m_magic)continue;
         string symbol=PositionGetString(POSITION_SYMBOL);int at=-1;
         for(int i=0;i<m_count;i++)if(m_symbol[i]==symbol){at=i;break;}
         if(at<0)continue;
         m_data[at].open_lots+=PositionGetDouble(POSITION_VOLUME);
         m_data[at].profit+=PositionGetDouble(POSITION_PROFIT);
         if(PositionGetDouble(POSITION_SL)==0)m_data[at].no_sl++;
         MqlTick quote;
         if(!SymbolInfoTick(symbol,quote) || quote.time<=0){m_data[at].count++;m_data[at].valid=false;continue;}
         m_data[at].quote_time=quote.time;
         PipAdd(m_data[at],PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY,
                PositionGetDouble(POSITION_PRICE_OPEN),PositionGetDouble(POSITION_VOLUME),quote.bid,quote.ask);
      }
   }
   void TotalFx(double &sum,int &positions,int &missing)
   {
      sum=0;positions=0;missing=0;
      for(int i=0;i<m_count;i++)if(m_data[i].fx)
      {sum+=m_data[i].sum;positions+=m_data[i].count;missing+=m_data[i].count-m_data[i].quoted;}
   }
   bool Get(const int row,PipSummary &p)
   {if(row<0 || row>=m_count)return false;p=m_data[row];return true;}
};
#endif

enum GB_PROFILE { PROFILE_LOCKS=0,PROFILE_BREAKOUT_XU=1,PROFILE_M30=2 };
// v2.20: SETUP_BLOCKED means the rule is met but a quality filter (late, extended,
// spread, session, price back in box) is stopping the entry.
enum GB_SETUP_STATE { SETUP_DATA=0,SETUP_WATCH=1,SETUP_PREVIEW=2,SETUP_CONFIRMED=3,SETUP_BLOCKED=4 };
struct SetupReading
{
   GB_SETUP_STATE state;
   int side;
   string reason,trigger,brief;
   datetime event;
   double entry,stop,target;
};
struct SetupAlert
{
   bool initialized;
   int preview_side,ready_side;
   datetime preview_event,ready_event;
   int last_alert_side;   // v2.20: side of the last ready alert sent
   datetime off_since;    // when that side stopped being Confirmed/Live
};
void SetupStart(SetupReading &s)
{s.state=SETUP_WATCH;s.side=0;s.reason="Watching";s.trigger="";s.brief="";s.event=0;s.entry=0;s.stop=0;s.target=0;}
// Adds v to the list once. Returns true when it was new.
bool AddUnique(int &list[],int &n,const int v)
{for(int j=0;j<n;j++)if(list[j]==v)return false;list[n++]=v;return true;}
// v2.20: counts unique TIMEFRAMES (not slots) at +/-99, and ignores boxes smaller
// than the minimum ATR size. Settings are passed in because inputs are declared later.
void SetupScoresEx(const BOPacket &p,const bool closed,const bool unique,const double min_box_atr,
                   int &up,int &down,int &missing,int &enabled)
{
   up=0;down=0;missing=0;enabled=0;
   int ul[5],dl[5],el[5],nu=0,nd=0,ne=0;
   for(int i=0;i<5;i++)
   {
      if(!p.enabled[i])continue;
      int key=(unique ? p.tf[i]:100000+i);
      AddUnique(el,ne,key);
      // v2.11: a slot set to SIGNAL_LIVE_CANDLE uses its live candle even in the closed pass.
      bool use_closed=(closed && p.mode[i]!=0);
      if(!(use_closed ? p.closed_valid[i]:p.valid[i])){missing++;continue;}
      double size=(use_closed ? p.closed_size[i]:p.size[i]);
      if(min_box_atr>0 && size<min_box_atr)continue;
      double value=(use_closed ? p.closed_pct[i]:p.pct[i]);
      if(value>=99.0)AddUnique(ul,nu,key);
      if(value<=-99.0)AddUnique(dl,nd,key);
   }
   up=nu;down=nd;enabled=ne;
}
int SetupTransition(SetupAlert &m,const SetupReading &s)
{
   if(s.state==SETUP_DATA)return 0;
   bool alert=m.initialized;m.initialized=true;
   if(s.state==SETUP_WATCH || s.state==SETUP_BLOCKED)
   {m.preview_side=0;m.ready_side=0;return 0;}
   if(s.state==SETUP_PREVIEW)
   {
      bool fresh=(m.preview_side!=s.side || (s.event>0 && m.preview_event!=s.event));
      m.preview_side=s.side;m.preview_event=s.event;m.ready_side=0;
      return(alert && fresh ? 1:0);
   }
   bool upgrade=m.preview_side==s.side;
   bool fresh=(s.event>0 ? m.ready_event!=s.event:m.ready_side!=s.side);
   m.ready_side=s.side;m.ready_event=s.event;m.preview_side=0;
   return(alert && fresh ? (upgrade ? 3:2):0);
}

enum LOCK_MODE { LOCK_INHERIT=0,LOCK_CLOSED=1,LOCK_LIVE=2 };
enum CFB_PRICE { CFB_HLCC4=0,CFB_CLOSE=1,CFB_OPEN=2,CFB_HIGH=3,CFB_LOW=4,CFB_HL2=5,CFB_HLC3=6,CFB_OHLC4=7 };
input group "Loxx CFB Adaptive Gann HiLo"
input int InpCFBLength=10; // Published input, unused by the Pine calculation
input CFB_PRICE InpCFBSource=CFB_HLCC4;
input int InpCFBNormalLength=50;
input int InpCFBDepth=10;
input int InpCFBSmoothLength=8;
input int InpCFBShortLimit=10;
input int InpCFBLongLimit=20;
input double InpCFBJurikPhase=0;
input int InpCFBJurikSmoothLength=10;
input double InpCFBJurikSmoothPhase=0;
input group "Setup profile"
input GB_PROFILE InpSetupProfile=PROFILE_BREAKOUT_XU; // v2.20 default: GoldBug + XU
input bool InpProfileRequireTimeLocks=false;
input bool InpRequireCFBAgreement=false;
input ENUM_TIMEFRAMES InpCFBConfirmTF1=PERIOD_H4;
input ENUM_TIMEFRAMES InpCFBConfirmTF2=PERIOD_H1; // CURRENT disables an optional gate
input ENUM_TIMEFRAMES InpCFBConfirmTF3=PERIOD_CURRENT;
input bool InpAlertSetupReady=true; // v2.30: setup alerts on (one per breakout, re-armed after one H2 candle off)
input bool InpAlertPreviewConfirmed=false;
enum GB_SETUP_CANDLE { SETUP_ON_CLOSED=0, SETUP_ON_LIVE=1, SETUP_PER_FRAME=2 };
input group "Setup quality (GoldBug + XU, v2.20)"
input GB_SETUP_CANDLE InpSetupCandle=SETUP_PER_FRAME; // Per timeframe (default, every frame live) uses each frame's own Live/Closed input; All live / All closed override them
input int    InpMinUniqueTF=3;          // Slots (or timeframes, if counting unique) that must reach +/-99 on one side
input bool   InpCountUniqueTF=false;    // Ismae: count slots (any 3 of 4). true = two slots on the same timeframe count once
input int    InpMaxSetupAgeBars=2;      // GUESS: bars of the fastest slot TF since the crossing
input double InpMinBoxATR=1.0;          // GUESS: box height must be >= this x ATR(14) of its TF
input double InpMaxExtensionATR=1.0;    // GUESS: block entry if price is this many ATR past the box edge
input double InpXuNeutralATR=0.10;      // GUESS: XU is neutral when |midpoint-MA| < this x ATR(14)
input double InpSwingBufferATR=0.05;    // GUESS: "just beyond" = this x ATR(14) of the stop TF (sell stops also add the spread)
input double InpStopBufferATR=0.10;     // Extra room beyond the stop level, in ATR
input double InpMaxSpreadRiskPct=10.0;  // GUESS: block if spread > this % of stop distance (0 = off)
input int    InpMaxSpreadPoints=0;      // Hard spread cap in points (0 = off)
input bool   InpUseSessionFilter=false;  // Daily hours filter, off: the weekly window replaces it (Ismae starts 7 PM Chicago)
input string InpSessionStart="09:00";   // GUESS: broker server time (London open on a GMT+2 server)
input string InpSessionEnd="19:00";     // GUESS: broker server time
enum GB_DOT_METHOD { DOT_XU_MA=0, DOT_KALMAN=1, DOT_MA_SLOPE=2 };
enum GB_KALMAN_READ { KALMAN_SLOPE=0, KALMAN_PRICE_VS_ESTIMATE=1 };
// ===================== v2.50 MATRIX IMPROVEMENTS AND ADD-ONS (Ismae, 2026-12-11) =====================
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
input bool   InpQualityGate=true;     // 1) Breakout quality: score below must reach the minimum (shown in the setup either way)
input double InpQualityMin=0.98;       //    Minimum score (0.98 = top third of 2021-24 Matrix breakouts)
input double InpQDistMed=0.49;         //    Score = distance past the box (ATR) ...
input double InpQDistIQR=0.79;
input double InpQSpeedMed=1.09;        //    ... + last-hour move (H1 ATR) ...
input double InpQSpeedIQR=0.95;
input double InpQVolMed=1.46;          //    ... + tick volume of the last closed bar vs its 20-bar average, each as (x - median) / IQR
input double InpQVolIQR=1.09;
input int    InpQSpeedBars=4;          //    Speed: fastest-TF bars back (4 x M15 = 1 hour)
input int    InpQVolBars=20;           //    Volume average length
input GB_ORDER InpOrderFilter=SLOTORDER_HIGHER_LEADS; // 2) Slot order (v2.51: on; the test found no difference)
input GB_REGIME InpRegime=REGIME_RANGING; // 3) Market regime gate (v2.51: on, ranging = the side that tested better)
input ENUM_TIMEFRAMES InpRegimeTF=PERIOD_H4;
input int    InpRegimeADXPeriod=14;
input double InpRegimeADXLevel=25.0;   //    Ranging below, trending at or above
input int    InpMinHeldBars=2;         // 4) Matrix side must have held this many fastest-TF bars (0/1 = off; v2.51: 2; test: no gain)
input bool   InpOnlyStrongest=true;    // 5) Only the strongest Ready breakout (by quality) per fastest-TF bar across the scanner (test: no gain)
input bool   InpCurrencyMapGate=true;  // Add-on: currency breakout map must back the trade (base minus quote breakouts)
input int    InpCurrencyMapMin=4;      //    Minimum base-minus-quote net Matrix breakouts in the trade's direction
input bool   InpShowCurrencyMap=true;  // Add-on: show net Matrix breakouts per currency next to Currency Strength
input bool   InpAlertOppositeBreak=true; // Add-on: alert an open trade when the Matrix breaks the other way (test: closing then helped every entry type)
input bool   InpShowOptionsBar=true;   // v2.51: options bar on the dashboard (click a button to switch that option)
bool   G_GateTimeLocks=true,G_GateDots=true,G_GatePairStrength=true,G_GateCurrency=true;
bool   G_BreakDistOn=true,G_BreakHoldOn=true,G_BreakBodyOn=true,G_Xu=true,G_Quality=false,G_CurMap=false;
double G_MaxExtensionATR=1.0;
GB_REGIME G_Regime=REGIME_OFF;
GB_ORDER G_Order=SLOTORDER_ANY;int G_MinHeld=0;bool G_Strongest=false,G_ShowMap=true,G_AlertOpp=true;int OppNow=0;
void ApplyPreset()
{
   G_GateTimeLocks=InpGateTimeLocks;G_GateDots=InpGateDots;G_GatePairStrength=InpGatePairStrength;G_GateCurrency=InpGateCurrency;
   G_BreakDistOn=InpBreakDistOn;G_BreakHoldOn=InpBreakHoldOn;G_BreakBodyOn=InpBreakBodyOn;G_MaxExtensionATR=InpMaxExtensionATR;
   G_Xu=true;G_Quality=InpQualityGate;G_CurMap=InpCurrencyMapGate;G_Regime=InpRegime;
   G_Order=InpOrderFilter;G_MinHeld=InpMinHeldBars;G_Strongest=InpOnlyStrongest;G_ShowMap=InpShowCurrencyMap;G_AlertOpp=InpAlertOppositeBreak;
   if(InpMatrixPreset==PRESET_TESTED)
   {
      G_GateTimeLocks=false;G_GateDots=false;G_GatePairStrength=false;G_GateCurrency=false;G_Xu=false;
      G_BreakDistOn=false;G_BreakHoldOn=false;G_BreakBodyOn=false;G_MaxExtensionATR=0;
      G_Quality=true;G_CurMap=true;G_Regime=REGIME_RANGING;
   }
}
input group "Entry gates (v2.20, all must match the breakout side)"
input bool   InpGateTimeLocks=true;           // Time Locks on the frames below must all point the breakout way
input string InpGateLockFrames="H4;H1;M30;M15;M5"; // Must be Time Lock slot timeframes
input bool   InpGateDots=true;                // All five dots (Dot frames) must point the breakout way
input GB_DOT_METHOD InpDotMethod=DOT_XU_MA;   // What drives the five dots: XU MA (default), Kalman, or MA slope
input bool   InpDotsLive=true;                // Per timeframe mode: dots read the live candle
input GB_KALMAN_READ InpKalmanRead=KALMAN_SLOPE; // GUESS: dot is up when the Kalman estimate is rising
input double InpKalmanQ=0.05;                 // GUESS: process/measurement noise ratio (higher = faster, noisier)
input int    InpKalmanBars=300;               // Bars used to settle the filter
input double InpDotNeutralATR=0.02;           // GUESS: dot is flat when the move is below this x ATR(14)
input bool   InpGatePairStrength=true;        // Pair Strength (meter) must be green for buy, red for sell
input double InpPairStrengthMin=5.0;          // Meter green/red line is 5; Ismae may raise this to 90 later
input bool   InpGateCurrency=true;            // Buy: base green, quote not green. Sell: base red, quote not red
input bool   InpSkipFxGatesNonFx=true;        // GUESS: gold, indices etc. have no meter reading, so skip those two gates
input bool   InpDrawPlanLines=true;     // Draw entry, stop, breakeven and trail levels on the chart symbol
input group "Trade management (Ismae's rule)"
input int    InpTrailBars=1;            // From Target R: trail just beyond this many candles of the stop TF (1 = current H2 candle)
input bool   InpEntryAtM15Close=true;   // Decide setups (and alert) only at each fastest-slot (M15) candle close; false = every refresh
input int    InpM15CloseDelaySec=10;    // Seconds after the close to let all timeframes refresh before deciding
input bool   InpOneTradePerSide=true;   // Block a new setup while a position in the same direction is open on the pair
input ENUM_TIMEFRAMES InpRearmTF=PERIOD_H2; // A setup alert re-arms only after the setup has been off for one candle of this TF
input bool   InpAlertManagement=true;   // Alert open positions at breakeven R and trail-start R (uses Popup/Push/Email switches)
input group "Scanner display and open positions"
input bool InpShowXU=true;
input bool InpPinOpenPositions=true;
input PIP_VIEW InpPipView=PIPS_SPLIT;
input string InpPipSizeOverrides=""; // Exact broker symbol=price unit, comma-separated
input long InpPipMagic=-1; // All open positions on scanner symbols
input color InpPipPositiveColor=clrLimeGreen;
input color InpPipNegativeColor=clrTomato;
input color InpPipNeutralColor=clrSilver;

// Calculation blocks carried over from XU39 Forex Meter Pro Combined v1.30.
enum ExtraDigits
  {
   digit0 = 0,
   digit1 = 1
  };

input ExtraDigits InpExtraDigits = digit0;  // Additional displayed digits
input string         InpTimeframes = "M1;M5;M15;M30;H1;H4;D1;W1;MN1";
input int            InpMAPeriod   = 24;
input ENUM_MA_METHOD InpMAMethod   = MODE_EMA;
input ENUM_APPLIED_PRICE InpMAPrice = PRICE_MEDIAN;
input bool           InpUseClosedBarForMA = true;
input bool  InpHighlightFullAlignment = true;
enum FMP_FM_SIGNAL_MODE { FMP_LIVE=0, FMP_CLOSED_CANDLE=1 };
input group "Calculation and data"
input ENUM_TIMEFRAMES FMP_CalculationTimeframe=PERIOD_D1;
input FMP_FM_SIGNAL_MODE FMP_SignalMode=FMP_LIVE;
input int FMP_RefreshSeconds=2;
input int FMP_MaxLiveQuoteAgeSeconds=0; // 0: allow last quoted prices (weekends)
input bool FMP_RequireCompleteCurrencyBasket=false;
input string FMP_BrokerPrefix="";
input string FMP_BrokerSuffix="";
input string FMP_SymbolOverrides=""; // EURUSD=EURUSD.a;GBPUSD=GBPUSD.a
input double FMP_PairNeutralThreshold=5.0;
input double FMP_CurrencyNeutralHalfWidth=0.5; // Around 4.5 on the 0-9 scale
input group "Combined XU + Meter confirmation"
input bool ConfirmHighlightEnabled=true;
input double ConfirmScoreThreshold=100.0; // 100 or -100 at default tolerance
input bool ConfirmRequireCompleteBasket=true;
struct FMP_PairReading
  {
   string FMP_canonical;
   string FMP_broker;
   string FMP_reason;
   bool FMP_pair_ok;
   bool FMP_currency_ok;
   double FMP_score;
   int FMP_bucket;
   datetime FMP_bar_time;
   datetime FMP_quote_time;
  };
struct FMP_CurrencyReading
  {
   string FMP_name;
   double FMP_score;
   int FMP_count;
   bool FMP_valid;
  };

string FMP_basket[28]={"EURUSD","GBPUSD","AUDUSD","USDJPY","USDCHF","USDCAD",
 "EURAUD","EURCAD","EURCHF","EURGBP","EURJPY","GBPJPY","GBPCHF",
 "NZDUSD","AUDCAD","AUDJPY","CHFJPY","AUDNZD","NZDJPY","NZDCAD",
 "NZDCHF","GBPNZD","EURNZD","GBPCAD","GBPAUD","AUDCHF","CADCHF","CADJPY"};
string FMP_currencies[8]={"USD","EUR","GBP","CHF","JPY","CAD","AUD","NZD"};
FMP_PairReading FMP_pairs[28];
FMP_CurrencyReading FMP_strength[8];
ENUM_TIMEFRAMES FMP_calc_tf;
string FMP_chart_pair="";
string FMP_inferred_prefix="",FMP_inferred_suffix="";
datetime FMP_last_resolve=0;
datetime FMP_oldest_quote=0;
datetime FMP_snapshot_bar=0;
bool FMP_connected=false;

string FMP_Trim(string FMP_s) { StringTrimLeft(FMP_s); StringTrimRight(FMP_s); return FMP_s; }
string FMP_Signed(const double value) { return (value>0.0 ? "+" : "")+DoubleToString(value,1); }
string FMP_OverrideFor(const string pair)
  {
   string FMP_entries[]; int FMP_n=StringSplit(FMP_SymbolOverrides,';',FMP_entries);
   for(int FMP_i=0;FMP_i<FMP_n;FMP_i++)
     {
      int FMP_eq=StringFind(FMP_entries[FMP_i],"="); if(FMP_eq<0) continue;
      string FMP_key=FMP_Trim(StringSubstr(FMP_entries[FMP_i],0,FMP_eq)); StringToUpper(FMP_key);
      if(FMP_key==pair) return FMP_Trim(StringSubstr(FMP_entries[FMP_i],FMP_eq+1));
     }
   return "";
  }
bool FMP_MatchesForex(const string symbol,const string pair)
  {
   bool FMP_custom=false;
   if(!SymbolExist(symbol,FMP_custom)) return false;
   long FMP_mode=SymbolInfoInteger(symbol,SYMBOL_TRADE_CALC_MODE);
   if(FMP_mode!=SYMBOL_CALC_MODE_FOREX && FMP_mode!=SYMBOL_CALC_MODE_FOREX_NO_LEVERAGE) return false;
   return SymbolInfoString(symbol,SYMBOL_CURRENCY_BASE)==StringSubstr(pair,0,3)
       && SymbolInfoString(symbol,SYMBOL_CURRENCY_PROFIT)==StringSubstr(pair,3,3);
  }
void FMP_DetectChartPair()
  {
   for(int FMP_i=0;FMP_i<28;FMP_i++) if(FMP_MatchesForex(_Symbol,FMP_basket[FMP_i]))
     {
      FMP_chart_pair=FMP_basket[FMP_i]; int at=StringFind(_Symbol,FMP_chart_pair);
      if(at>=0)
        {
         FMP_inferred_prefix=StringSubstr(_Symbol,0,at);
         FMP_inferred_suffix=StringSubstr(_Symbol,at+6);
        }
      return;
     }
  }
string FMP_Resolve(const string pair,string &FMP_reason)
  {
   string FMP_specific=FMP_OverrideFor(pair);
   if(FMP_specific!="")
     {
      if(FMP_MatchesForex(FMP_specific,pair)) return FMP_specific;
      FMP_reason="invalid override (needs matching forex base/quote)"; return "";
     }
   if(FMP_BrokerPrefix!="" || FMP_BrokerSuffix!="")
     {
      FMP_specific=FMP_BrokerPrefix+pair+FMP_BrokerSuffix;
      if(FMP_MatchesForex(FMP_specific,pair)) return FMP_specific;
      FMP_reason="configured prefix/suffix symbol missing"; return "";
     }
   if(FMP_chart_pair!="")
     {
      FMP_specific=FMP_inferred_prefix+pair+FMP_inferred_suffix;
      if(FMP_MatchesForex(FMP_specific,pair)) return FMP_specific;
     }
   if(FMP_MatchesForex(pair,pair)) return pair;
   int FMP_count=0; string found="";
   for(int FMP_i=0;FMP_i<SymbolsTotal(false);FMP_i++)
     {
      string FMP_s=SymbolName(FMP_i,false);
      if(FMP_MatchesForex(FMP_s,pair)) { found=FMP_s; FMP_count++; }
     }
   if(FMP_count==1) return found;
   FMP_reason=FMP_count==0 ? "FMP_broker has no matching forex symbol" : "ambiguous symbol; set override or prefix/suffix";
   return "";
  }
void FMP_ResolveAll()
  {
   for(int FMP_i=0;FMP_i<28;FMP_i++)
     {
      FMP_pairs[FMP_i].FMP_canonical=FMP_basket[FMP_i]; FMP_pairs[FMP_i].FMP_reason="";
      FMP_pairs[FMP_i].FMP_broker=FMP_Resolve(FMP_basket[FMP_i],FMP_pairs[FMP_i].FMP_reason);
      if(FMP_pairs[FMP_i].FMP_broker!="" && !SymbolSelect(FMP_pairs[FMP_i].FMP_broker,true))
        { FMP_pairs[FMP_i].FMP_broker=""; FMP_pairs[FMP_i].FMP_reason="cannot select FMP_broker symbol"; }
     }
   FMP_last_resolve=TimeLocal();
  }

// Literal original thresholds: strictly greater, not greater-or-equal.
int FMP_Bucket(const double percent)
  {
   int FMP_b=0;
   if(percent>3.0) FMP_b=1;
   if(percent>10.0) FMP_b=2;
   if(percent>25.0) FMP_b=3;
   if(percent>40.0) FMP_b=4;
   if(percent>50.0) FMP_b=5;
   if(percent>60.0) FMP_b=6;
   if(percent>75.0) FMP_b=7;
   if(percent>90.0) FMP_b=8;
   if(percent>97.0) FMP_b=9;
   return FMP_b;
  }
double FMP_PairScore(const MqlRates &r)
  {
   double FMP_range=r.high-r.low;
   if(r.open>r.close) return -100.0*(r.high-r.close)/FMP_range;
   return 100.0*(r.close-r.low)/FMP_range;
  }
datetime FMP_BarEnd(const datetime start)
  {
   if(FMP_calc_tf!=PERIOD_MN1) return start+PeriodSeconds(FMP_calc_tf);
   MqlDateTime d; TimeToStruct(start,d);
   d.mon++; if(d.mon==13) { d.mon=1; d.year++; }
   d.day=1;
   return StructToTime(d);
  }
void FMP_ReadPair(const int index)
  {
   FMP_pairs[index].FMP_pair_ok=false; FMP_pairs[index].FMP_currency_ok=false;
   FMP_pairs[index].FMP_bar_time=0; FMP_pairs[index].FMP_quote_time=0;
   string FMP_s=FMP_pairs[index].FMP_broker;
   if(FMP_s=="") return;
   FMP_pairs[index].FMP_reason="";
   if(SymbolInfoDouble(FMP_s,SYMBOL_POINT)<=0.0) { FMP_pairs[index].FMP_reason="invalid symbol point size"; return; }
   if(FMP_SignalMode==FMP_LIVE && !FMP_connected) { FMP_pairs[index].FMP_reason="disconnected"; return; }
   MqlRates r[]; ArraySetAsSeries(r,true);
   int FMP_needed=FMP_SignalMode==FMP_LIVE ? 1 : 2;
   // Call first to trigger asynchronous history loading; retry on next timer.
   if(CopyRates(FMP_s,FMP_calc_tf,0,FMP_needed,r)!=FMP_needed || !SeriesInfoInteger(FMP_s,FMP_calc_tf,SERIES_SYNCHRONIZED))
     { FMP_pairs[index].FMP_reason="history loading/not synchronized"; return; }
   int FMP_shift=FMP_SignalMode==FMP_LIVE ? 0 : 1;
   double FMP_range=r[FMP_shift].high-r[FMP_shift].low;
   if(r[FMP_shift].time<=0 || r[FMP_shift].low<=0.0 || FMP_range<=0.0
      || !MathIsValidNumber(r[FMP_shift].open) || !MathIsValidNumber(r[FMP_shift].close)
      || !MathIsValidNumber(r[FMP_shift].high) || !MathIsValidNumber(r[FMP_shift].low)
      || !MathIsValidNumber(FMP_range) || r[FMP_shift].open<r[FMP_shift].low || r[FMP_shift].open>r[FMP_shift].high
      || r[FMP_shift].close<r[FMP_shift].low || r[FMP_shift].close>r[FMP_shift].high)
     { FMP_pairs[index].FMP_reason="invalid/zero-FMP_range bar"; return; }
   if(FMP_SignalMode==FMP_CLOSED_CANDLE && (r[0].time<=r[1].time || r[0].time>TimeTradeServer()))
     { FMP_pairs[index].FMP_reason="cannot confirm bar is closed"; return; }
   double FMP_position_price=r[FMP_shift].close;
   if(FMP_SignalMode==FMP_LIVE)
     {
      MqlTick tick;
      if(!SymbolInfoTick(FMP_s,tick) || tick.bid<=0.0 || tick.time<=0)
        { FMP_pairs[index].FMP_reason="no FMP_valid bid quote"; return; }
      FMP_pairs[index].FMP_quote_time=tick.time;
      if(FMP_MaxLiveQuoteAgeSeconds>0 && TimeTradeServer()-tick.time>FMP_MaxLiveQuoteAgeSeconds)
        { FMP_pairs[index].FMP_reason="stale bid quote"; return; }
      // Never mix an old daily bar with a quote from a newer daily session.
      // During a bar/tick race, retry rather than clamp or alter the formula.
      if(tick.time<r[0].time || tick.time>=FMP_BarEnd(r[0].time) || iBarShift(FMP_s,FMP_calc_tf,tick.time,true)!=0
         || tick.bid<r[0].low || tick.bid>r[0].high)
        { FMP_pairs[index].FMP_reason="bar/quote not aligned yet"; return; }
      FMP_position_price=tick.bid;
     }
   FMP_pairs[index].FMP_bar_time=r[FMP_shift].time;
   FMP_pairs[index].FMP_score=FMP_PairScore(r[FMP_shift]);
   FMP_pairs[index].FMP_bucket=FMP_Bucket(100.0*(FMP_position_price-r[FMP_shift].low)/FMP_range);
   FMP_pairs[index].FMP_pair_ok=MathIsValidNumber(FMP_pairs[index].FMP_score);
   FMP_pairs[index].FMP_currency_ok=FMP_pairs[index].FMP_pair_ok;
  }
void FMP_Calculate()
  {
   FMP_connected=(bool)TerminalInfoInteger(TERMINAL_CONNECTED);
   if(TimeLocal()-FMP_last_resolve>=30) FMP_ResolveAll();
   datetime FMP_most_recent=0;
   FMP_oldest_quote=0;
   for(int FMP_i=0;FMP_i<28;FMP_i++)
     {
      FMP_ReadPair(FMP_i);
      if(FMP_pairs[FMP_i].FMP_pair_ok && FMP_pairs[FMP_i].FMP_bar_time>FMP_most_recent) FMP_most_recent=FMP_pairs[FMP_i].FMP_bar_time;
     }
   // Same FMP_broker bar-open timestamp required across the usable FMP_basket.
   // Lagging FMP_pairs show N/A instead of contributing a different session.
   FMP_snapshot_bar=FMP_most_recent;
   for(int FMP_i=0;FMP_i<28;FMP_i++)
     {
      if(FMP_pairs[FMP_i].FMP_pair_ok && FMP_pairs[FMP_i].FMP_bar_time!=FMP_most_recent)
        {
         FMP_pairs[FMP_i].FMP_pair_ok=false; FMP_pairs[FMP_i].FMP_currency_ok=false;
         FMP_pairs[FMP_i].FMP_reason="bar session differs from current FMP_basket";
        }
      if(FMP_pairs[FMP_i].FMP_currency_ok && FMP_pairs[FMP_i].FMP_quote_time>0
         && (FMP_oldest_quote==0 || FMP_pairs[FMP_i].FMP_quote_time<FMP_oldest_quote)) FMP_oldest_quote=FMP_pairs[FMP_i].FMP_quote_time;
     }
   for(int FMP_c=0;FMP_c<8;FMP_c++)
     {
      FMP_strength[FMP_c].FMP_name=FMP_currencies[FMP_c]; FMP_strength[FMP_c].FMP_count=0; FMP_strength[FMP_c].FMP_score=0;
      for(int FMP_i=0;FMP_i<28;FMP_i++)
        {
         if(!FMP_pairs[FMP_i].FMP_currency_ok) continue;
         if(StringSubstr(FMP_basket[FMP_i],0,3)==FMP_currencies[FMP_c])
           { FMP_strength[FMP_c].FMP_score+=FMP_pairs[FMP_i].FMP_bucket; FMP_strength[FMP_c].FMP_count++; }
         else if(StringSubstr(FMP_basket[FMP_i],3,3)==FMP_currencies[FMP_c])
           { FMP_strength[FMP_c].FMP_score+=9-FMP_pairs[FMP_i].FMP_bucket; FMP_strength[FMP_c].FMP_count++; }
        }
      FMP_strength[FMP_c].FMP_valid=FMP_strength[FMP_c].FMP_count>0 && (!FMP_RequireCompleteCurrencyBasket || FMP_strength[FMP_c].FMP_count==7);
      if(FMP_strength[FMP_c].FMP_count>0) FMP_strength[FMP_c].FMP_score/=FMP_strength[FMP_c].FMP_count;
     }
  }

int FMP_CurrencyIndex(const string code)
  {
   for(int i=0;i<8;i++) if(FMP_currencies[i]==code) return i;
   return -1;
  }
// Bullish: BASE green, QUOTE not green. Bearish: BASE red, QUOTE not red.
// Uses signed pair range-position and ORIGINAL 0-9 basket strength.
int FMP_ConfirmDirection(const int i)
  {
   if(!ConfirmHighlightEnabled || !FMP_pairs[i].FMP_pair_ok) return 0;
   int b=FMP_CurrencyIndex(StringSubstr(FMP_basket[i],0,3));
   int q=FMP_CurrencyIndex(StringSubstr(FMP_basket[i],3,3));
   if(b<0 || q<0 || !FMP_strength[b].FMP_valid || !FMP_strength[q].FMP_valid) return 0;
   if(ConfirmRequireCompleteBasket && (FMP_strength[b].FMP_count!=7 || FMP_strength[q].FMP_count!=7)) return 0;
   double middle=4.5,half=FMP_CurrencyNeutralHalfWidth;
   bool base_green=FMP_strength[b].FMP_score>middle+half;
   bool base_red=FMP_strength[b].FMP_score<middle-half;
   bool quote_green=FMP_strength[q].FMP_score>middle+half;
   bool quote_red=FMP_strength[q].FMP_score<middle-half;
   if(FMP_pairs[i].FMP_score>=ConfirmScoreThreshold && base_green && !quote_green) return 1;
   if(FMP_pairs[i].FMP_score<=-ConfirmScoreThreshold && base_red && !quote_red) return -1;
   return 0;
  }

int DisplayDigits(const string sym)
  {
   long d=0;
   if(SymbolInfoInteger(sym,SYMBOL_DIGITS,d))
      return (int)d + (int)InpExtraDigits;
   return 5 + (int)InpExtraDigits;
  }

double PipPrecision(const string sym)
  {
   string u=Upper(sym);
   if(StringFind(u,"JPY")>=0) return 100.0;
   if(StringFind(u,"WS3")>=0 || StringFind(u,"DJ")>=0 || StringFind(u,"DOW")>=0 || StringFind(u,"US3")>=0 || StringFind(u,"#US")>=0) return 1.0;
   if(StringFind(u,"US5")>=0 || StringFind(u,"S&P")>=0 || StringFind(u,"SP5")>=0 || StringFind(u,"SPX")>=0) return 10.0;
   if(StringFind(u,"UST")>=0 || StringFind(u,"NDX")>=0 || StringFind(u,"US1")>=0 || StringFind(u,"NAS")>=0) return 1.0;
   if(StringFind(u,"US2")>=0) return 10.0;
   if(StringFind(u,"HK5")>=0 || StringFind(u,"HKC")>=0 || StringFind(u,"NIK")>=0 || StringFind(u,"JP2")>=0 || StringFind(u,"JPN")>=0 || StringFind(u,"CHI")>=0) return 1.0;
   if(StringFind(u,"CAC")>=0 || StringFind(u,"FRA")>=0 || StringFind(u,"DAX")>=0 || StringFind(u,"GER")>=0 || StringFind(u,"DE3")>=0) return 1.0;
   if(StringFind(u,"ESP")>=0 || StringFind(u,"SPA")>=0 || StringFind(u,"ASX")>=0 || StringFind(u,"FTS")>=0 || StringFind(u,"UK1")>=0) return 1.0;
   if(StringFind(u,"UKO")>=0 || StringFind(u,"WTI")>=0 || StringFind(u,"BRE")>=0) return 1000.0;
   if(StringFind(u,"USO")>=0 || StringFind(u,"XAG")>=0 || StringFind(u,"SIL")>=0 || StringFind(u,"NAT")>=0) return 100.0;
   if(StringFind(u,"XAU")>=0 || StringFind(u,"GOL")>=0) return 10.0;
   return 10000.0;
  }

bool DailyData(const string sym,double &op,double &cl,double &hi,double &lo)
  {
   MqlRates r[1];
   if(CopyRates(sym,PERIOD_D1,0,1,r)!=1)
      return false;
   op=r[0].open;
   cl=r[0].close;
   hi=r[0].high;
   lo=r[0].low;
   MqlTick tick;
   if(SymbolInfoTick(sym,tick) && tick.bid>0.0)
      cl=tick.bid;
   return true;
  }

ENUM_TIMEFRAMES XuParse(string s)
{
   s=FMP_Trim(s);StringToUpper(s);
   ENUM_TIMEFRAMES options[]={PERIOD_M1,PERIOD_M2,PERIOD_M3,PERIOD_M4,PERIOD_M5,PERIOD_M6,
      PERIOD_M10,PERIOD_M12,PERIOD_M15,PERIOD_M20,PERIOD_M30,PERIOD_H1,PERIOD_H2,PERIOD_H3,
      PERIOD_H4,PERIOD_H6,PERIOD_H8,PERIOD_H12,PERIOD_D1,PERIOD_W1,PERIOD_MN1};
   for(int i=0;i<ArraySize(options);i++)
   {
      string name=EnumToString(options[i]);StringReplace(name,"PERIOD_","");
      if(s==name || s==IntegerToString(PeriodSeconds(options[i])/60))return options[i];
   }
   return PERIOD_CURRENT;
}
ENUM_TIMEFRAMES XuTF[21],XuKey[3]={PERIOD_M15,PERIOD_H1,PERIOD_H4};
input string InpDotFrames="H4;H2;H1;M30;M15";
ENUM_TIMEFRAMES DotTF[5];int DotIndex[5];
bool XuNeeded[21];
int XuCount=0,XuDisplayed=0,XuIndex[3];
bool XuConfigure()
{
   XuCount=0;string names[];
   int count=StringSplit(InpTimeframes,';',names);
   for(int i=0;i<count;i++)
   {
      ENUM_TIMEFRAMES tf=XuParse(names[i]);if(tf==PERIOD_CURRENT)continue;
      bool exists=false;for(int j=0;j<XuCount;j++)if(XuTF[j]==tf)exists=true;
      if(!exists)XuTF[XuCount++]=tf;
   }
   XuDisplayed=XuCount;if(XuDisplayed==0)return false;
   for(int k=0;k<3;k++)
   {
      int at=0;while(at<XuCount && XuTF[at]!=XuKey[k])at++;
      if(at==XuCount)XuTF[XuCount++]=XuKey[k];
      XuIndex[k]=at;
   }
   if(StringSplit(InpDotFrames,';',names)!=5)return false;
   for(int k=0;k<5;k++){
      DotTF[k]=XuParse(names[k]);if(DotTF[k]==PERIOD_CURRENT)return false;
      int at=0;while(at<XuCount && XuTF[at]!=DotTF[k])at++;
      if(at==XuCount)XuTF[XuCount++]=DotTF[k];DotIndex[k]=at;
   }
   return true;
}
// v2.11: XU directions are computed from cached rates instead of one iMA
// handle per symbol and timeframe (about 250 handles in v2.10). The moving
// average is rebuilt only when that timeframe closes a bar; between bars only
// the live candle is read. Only the timeframes that are shown or used by the
// setup rule are calculated (XuNeeded).
double XuPrice(const MqlRates &r)
{
   switch(InpMAPrice)
   {
      case PRICE_CLOSE:return r.close;
      case PRICE_OPEN:return r.open;
      case PRICE_HIGH:return r.high;
      case PRICE_LOW:return r.low;
      case PRICE_TYPICAL:return (r.high+r.low+r.close)/3.0;
      case PRICE_WEIGHTED:return (r.high+r.low+2.0*r.close)*0.25;
   }
   return (r.high+r.low)*0.5;
}
// MA at the last (n-1) and second-to-last (n-2) element of an oldest-first array.
// EMA/SMMA are seeded far enough back (10x period) to match iMA to many decimals.
void XuMovingAverage(const double &p[],const int n,const int period,double &at_last,double &at_prev)
{
   at_last=EMPTY_VALUE;at_prev=EMPTY_VALUE;
   if(n<period+2)return;
   if(InpMAMethod==MODE_SMA || InpMAMethod==MODE_LWMA)
   {
      for(int e=n-2;e<=n-1;e++)
      {
         double sum=0,wsum=0;
         for(int k=0;k<period;k++){double w=(InpMAMethod==MODE_LWMA ? (double)(period-k):1.0);sum+=w*p[e-k];wsum+=w;}
         if(e==n-1)at_last=sum/wsum;else at_prev=sum/wsum;
      }
      return;
   }
   double v=0;int start=1;
   if(InpMAMethod==MODE_SMMA){for(int k=0;k<period;k++)v+=p[k];v/=period;start=period;}
   else v=p[0];
   double a=(InpMAMethod==MODE_EMA ? 2.0/(period+1.0):1.0/period);
   for(int k=start;k<n;k++)
   {
      v+=a*(p[k]-v);
      if(k==n-2)at_prev=v;
      if(k==n-1)at_last=v;
   }
}
class CXuRow
{
   // v2.11 engine: no iMA handles; the MA is rebuilt from cached rates when a bar closes.
   // v2.20 additions: validity flags, neutral zone, and the selectable dot method.
   int m_live[21],m_closed[21];
   bool m_ok[21],m_live_ok[21],m_closed_ok[21];
   datetime m_bar1[21];
   double m_ma1[21],m_ma2[21],m_med1[21],m_atr[21];
   double m_win[]; // last InpMAPeriod closed prices per timeframe, oldest first
   int m_dot_live[5],m_dot_closed[5];
   bool m_dot_live_ok[5],m_dot_closed_ok[5];
   datetime m_kbar[5];
   double m_kx[5],m_kx_prev[5],m_kp[5],m_kclose[5],m_katr[5];
   bool Rebuild(const string symbol,const int i,const ENUM_TIMEFRAMES tf)
   {
      int period=InpMAPeriod;
      int want=(InpMAMethod==MODE_SMA || InpMAMethod==MODE_LWMA ? period+2:(int)MathMax(period*10,period+2));
      want=(int)MathMax(want,16);
      MqlRates r[];ArraySetAsSeries(r,false);
      int got=CopyRates(symbol,tf,1,want,r); // bars 1..want, oldest first
      if(got<period+2 || got<16)return false;
      double p[];ArrayResize(p,got);
      for(int k=0;k<got;k++)p[k]=XuPrice(r[k]);
      XuMovingAverage(p,got,period,m_ma1[i],m_ma2[i]);
      if(m_ma1[i]==EMPTY_VALUE || m_ma2[i]==EMPTY_VALUE)return false;
      m_bar1[i]=r[got-1].time;m_med1[i]=(r[got-1].high+r[got-1].low)*0.5;
      double atr=0;for(int k=got-14;k<got;k++)atr+=MathMax(r[k].high,r[k-1].close)-MathMin(r[k].low,r[k-1].close);
      m_atr[i]=atr/14.0;
      for(int k=0;k<period;k++)m_win[i*period+k]=p[got-period+k];
      return true;
   }
   double LiveMA(const int i,const double price0)
   {
      int period=InpMAPeriod;
      if(InpMAMethod==MODE_EMA)return m_ma1[i]+2.0/(period+1.0)*(price0-m_ma1[i]);
      if(InpMAMethod==MODE_SMMA)return m_ma1[i]+(price0-m_ma1[i])/period;
      double sum=0,wsum=0;
      for(int k=0;k<period;k++)
      {
         double w=(InpMAMethod==MODE_LWMA ? (double)(period-k):1.0);
         double x=(k==0 ? price0:m_win[i*period+period-k]);
         sum+=w*x;wsum+=w;
      }
      return sum/wsum;
   }
   // v2.20 neutral zone: a midpoint hugging the MA is neither up nor down.
   int SideOf(const double gap,const double atr)
   {
      if(InpXuNeutralATR>0 && MathAbs(gap)<InpXuNeutralATR*atr)return 0;
      return(gap>0 ? 1:-1);
   }
   void Kalman(const string symbol,const int k)
   {
      ENUM_TIMEFRAMES tf=DotTF[k];
      datetime bar1=iTime(symbol,tf,1);
      if(bar1<=0)return;
      if(m_kbar[k]!=bar1)
      {
         MqlRates r[];ArraySetAsSeries(r,false); // oldest first
         int got=CopyRates(symbol,tf,1,InpKalmanBars,r);
         if(got<30 || r[got-1].time!=bar1){m_kbar[k]=0;return;}
         double x=r[0].close,P=1.0,prev=x;
         for(int j=1;j<got;j++){prev=x;P+=InpKalmanQ;double K=P/(P+1.0);x+=K*(r[j].close-x);P*=(1.0-K);}
         double atr=0;for(int j=got-14;j<got;j++)atr+=MathMax(r[j].high,r[j-1].close)-MathMin(r[j].low,r[j-1].close);
         m_kx[k]=x;m_kx_prev[k]=prev;m_kp[k]=P;m_kclose[k]=r[got-1].close;m_katr[k]=atr/14.0;m_kbar[k]=bar1;
      }
      double band=InpDotNeutralATR*m_katr[k];
      double c=(InpKalmanRead==KALMAN_SLOPE ? m_kx[k]-m_kx_prev[k]:m_kclose[k]-m_kx[k]);
      m_dot_closed[k]=(MathAbs(c)<=band ? 0:(c>0 ? 1:-1));m_dot_closed_ok[k]=true;
      MqlRates z[1];
      if(CopyRates(symbol,tf,0,1,z)!=1)return;
      double P2=m_kp[k]+InpKalmanQ,K2=P2/(P2+1.0),x0=m_kx[k]+K2*(z[0].close-m_kx[k]);
      double v=(InpKalmanRead==KALMAN_SLOPE ? x0-m_kx[k]:z[0].close-x0);
      m_dot_live[k]=(MathAbs(v)<=band ? 0:(v>0 ? 1:-1));m_dot_live_ok[k]=true;
   }
public:
   void Setup()
   {
      for(int i=0;i<21;i++){m_live[i]=0;m_closed[i]=0;m_ok[i]=false;m_live_ok[i]=false;m_closed_ok[i]=false;m_bar1[i]=0;
                            m_ma1[i]=EMPTY_VALUE;m_ma2[i]=EMPTY_VALUE;m_med1[i]=0;m_atr[i]=0;}
      ArrayResize(m_win,21*(int)MathMax(1,InpMAPeriod));ArrayInitialize(m_win,0);
      for(int k=0;k<5;k++){m_dot_live[k]=0;m_dot_closed[k]=0;m_dot_live_ok[k]=false;m_dot_closed_ok[k]=false;m_kbar[k]=0;m_kx[k]=0;m_kx_prev[k]=0;m_kp[k]=1;m_kclose[k]=0;m_katr[k]=0;}
   }
   void Release(){} // nothing to release: no indicator handles any more
   bool Complete(){for(int i=0;i<XuCount;i++)if(XuNeeded[i] && !m_ok[i])return false;return true;}
   void Refresh(const string symbol)
   {
      if(symbol=="")return;
      for(int i=0;i<XuCount;i++)
      {
         m_live_ok[i]=false;m_closed_ok[i]=false;
         if(!XuNeeded[i]){m_live[i]=0;m_closed[i]=0;continue;}
         ENUM_TIMEFRAMES tf=XuTF[i];
         datetime bar1=iTime(symbol,tf,1);
         if(bar1<=0){m_ok[i]=false;m_live[i]=0;m_closed[i]=0;continue;}
         if(!m_ok[i] || m_bar1[i]!=bar1)m_ok[i]=Rebuild(symbol,i,tf);
         if(!m_ok[i]){m_live[i]=0;m_closed[i]=0;continue;}
         bool synced=(bool)SeriesInfoInteger(symbol,tf,SERIES_SYNCHRONIZED);
         double closed_ma=(InpUseClosedBarForMA ? m_ma2[i]:m_ma1[i]);
         m_closed[i]=(synced ? SideOf(m_med1[i]-closed_ma,m_atr[i]):0);m_closed_ok[i]=synced;
         MqlRates r[1];
         if(CopyRates(symbol,tf,0,1,r)!=1 || r[0].time<=0){m_live[i]=0;continue;}
         double live_ma=(InpUseClosedBarForMA ? m_ma1[i]:LiveMA(i,XuPrice(r[0])));
         if(!MathIsValidNumber(live_ma)){m_live[i]=0;continue;}
         m_live[i]=SideOf((r[0].high+r[0].low)*0.5-live_ma,m_atr[i]);m_live_ok[i]=true;
      }
      for(int k=0;k<5;k++)
      {
         m_dot_live[k]=0;m_dot_closed[k]=0;m_dot_live_ok[k]=false;m_dot_closed_ok[k]=false;
         int i=DotIndex[k];
         if(InpDotMethod==DOT_KALMAN)Kalman(symbol,k);
         else if(InpDotMethod==DOT_MA_SLOPE)
         {
            if(!m_ok[i])continue;
            double d=m_ma1[i]-m_ma2[i];m_dot_closed[k]=(d>0 ? 1:(d<0 ? -1:0));m_dot_closed_ok[k]=m_closed_ok[i];
            MqlRates r[1];
            if(CopyRates(symbol,DotTF[k],0,1,r)!=1)continue;
            double dl=LiveMA(i,XuPrice(r[0]))-m_ma1[i];m_dot_live[k]=(dl>0 ? 1:(dl<0 ? -1:0));m_dot_live_ok[k]=true;
         }
         else
         {
            m_dot_live[k]=m_live[i];m_dot_live_ok[k]=m_live_ok[i];
            m_dot_closed[k]=m_closed[i];m_dot_closed_ok[k]=m_closed_ok[i];
         }
      }
   }
   int Dot(const int k,const bool closed){return(closed ? m_dot_closed[k]:m_dot_live[k]);}
   bool DotValid(const int k,const bool closed){return(closed ? m_dot_closed_ok[k]:m_dot_live_ok[k]);}
   int Get(const int index,const bool closed){return(closed ? m_closed[index]:m_live[index]);}
   bool Valid(const int index,const bool closed){return(closed ? m_closed_ok[index]:m_live_ok[index]);}
   int Alignment()
   {
      if(!InpHighlightFullAlignment)return 0;
      int side=m_live[0];for(int k=1;k<XuDisplayed;k++)if(m_live[k]!=side)return 0;
      return side;
   }
};
int XuPair(const string symbol)
{
   if(symbol=="")return -1;
   for(int i=0;i<28;i++)if(FMP_pairs[i].FMP_broker==symbol)return i;
   return -1;
}

enum DASH_METHOD { DASH_HILO=0,DASH_SUPERTREND=1,DASH_CFB=2 };
input group "Symbols"
input bool InpUseMarketWatch=false;
input string InpSymbols="EURUSD,GBPUSD,USDJPY,USDCAD,AUDUSD,NZDUSD,EURGBP,EURJPY,GBPJPY,AUDJPY,NZDJPY,CADJPY,EURAUD,EURCAD,EURNZD,GBPAUD,GBPCAD,GBPNZD,AUDCAD,AUDNZD,NZDCAD,XAUUSD,NAS100";
input bool InpUseChartAffixes=true;
input string InpSymbolPrefix="";
input string InpSymbolSuffix="";
input bool InpExcludeCHF=true;
input int InpMaxSymbols=32;
input group "Time Lock method"
input DASH_METHOD InpMethod=DASH_HILO;
input GB_CANDLE_MODE InpCandleState=GB_LIVE_CANDLE; // Time Locks: live open bar (v2.11 default) or closed
input int InpHiLoPeriod=3;
input int InpSTATRPeriod=10;
input double InpSTMultiplier=3.0;
input int InpWarmupBars=100;
input int InpHistoryBars=600;
input group "Timeframe slots 1-6"
input ENUM_TIMEFRAMES InpTF1=PERIOD_D1;
input LOCK_ROLE InpRole1=LOCK_PARENT;
input ENUM_TIMEFRAMES InpTF2=PERIOD_H4;
input LOCK_ROLE InpRole2=LOCK_PARENT;
input ENUM_TIMEFRAMES InpTF3=PERIOD_H1;
input LOCK_ROLE InpRole3=LOCK_PULLBACK;
input ENUM_TIMEFRAMES InpTF4=PERIOD_M30;
input LOCK_ROLE InpRole4=LOCK_PULLBACK;
input ENUM_TIMEFRAMES InpTF5=PERIOD_M15;
input LOCK_ROLE InpRole5=LOCK_TRIGGER;
input ENUM_TIMEFRAMES InpTF6=PERIOD_M5;
input LOCK_ROLE InpRole6=LOCK_TRIGGER;
input group "Optional seventh Time Lock"
input bool InpSlot7Enabled=false;
input ENUM_TIMEFRAMES InpTF7=PERIOD_M1;
input LOCK_ROLE InpRole7=LOCK_TRIGGER;
input group "Per-lock candle mode"
input LOCK_MODE InpMode1=LOCK_INHERIT;
input LOCK_MODE InpMode2=LOCK_INHERIT;
input LOCK_MODE InpMode3=LOCK_INHERIT;
input LOCK_MODE InpMode4=LOCK_INHERIT;
input LOCK_MODE InpMode5=LOCK_CLOSED; // Ismae: M15 Time Lock on the closed candle
input LOCK_MODE InpMode6=LOCK_INHERIT;
input LOCK_MODE InpMode7=LOCK_INHERIT;
input group "GoldBug symbol colors"
input color InpBreakoutFullUpColor=C'137,207,240';
input color InpBreakoutFullDownColor=clrMagenta;
input color InpBreakoutPairUpColor=clrBlue;
input color InpBreakoutPairDownColor=clrRed;
input color InpSelectedSymbolBorder=clrGold;
input group "Pullback and opportunity rules"
input LOCK_RULE InpFullPullbackRule=LOCK_ANY_PULLBACK;
input int InpFullExpiryBars=36;
input int InpLocalExpiryBars=12;
input bool InpStructureInvalidation=false;
input int InpStructureLookback=20;
input double InpStructureATRBuffer=0.25;
input bool InpStructureUseWicks=false;
input int InpLocalHighlightBars=2;
input int InpFullHighlightBars=3;
input group "Dashboard"
input int InpPanelX=12;
input int InpPanelY=40;
input int InpFontSize=10;
input int InpRowsPerPage=40;
input bool InpShowCurrencyStrength=true; // Show ranked FMP currency strength
input bool InpShowDetailFooter=false; // Show bottom detail labels (uses chart height)
input int InpCellWidth=72;
input int InpSymbolWidth=142;
input color InpBuyColor=C'137,207,240'; // baby blue
input color InpSellColor=clrMagenta;
input bool InpPulseHighlights=false;
input int InpRefreshSeconds=1;
input int InpRowsPerTimer=4;
input group "Optional alerts"
input bool InpAlertFullSixLocks=false;
input bool InpAlertTimeframeOpportunities=false;
input bool InpPopupAlert=true; // v2.20: on so trade-management alerts show; other alerts still need their own switch
input bool InpPushAlert=false;
input bool InpEmailAlert=false;
input int InpMaxAlertAgeSeconds=120;

CScanRow Rows[64];
ScanConfig Config;
enum ENUM_SIGNAL_MODE
{
   SIGNAL_LIVE_CANDLE=0,
   SIGNAL_CLOSED_CANDLE=1
};

enum ENUM_GOLDBUG_SORT_MODE
{
   GB_SORT_NONE=0,
   GB_SORT_BREAKOUT_POWER=1
};

input group "Breakout Engine"
input bool InpExcludeSignalBarFromBox = true;

input group "Slot 1"
input bool            InpSlot1Enabled  = true;
input ENUM_TIMEFRAMES InpSlot1TF       = PERIOD_H1;
input int             InpSlot1Lookback = 16;
input ENUM_SIGNAL_MODE InpSlot1Mode    = SIGNAL_LIVE_CANDLE;

input group "Slot 2"
input bool            InpSlot2Enabled  = true;
input ENUM_TIMEFRAMES InpSlot2TF       = PERIOD_H4;
input int             InpSlot2Lookback = 2;
input ENUM_SIGNAL_MODE InpSlot2Mode    = SIGNAL_LIVE_CANDLE;

input group "Slot 3"
input bool            InpSlot3Enabled  = true;
input ENUM_TIMEFRAMES InpSlot3TF       = PERIOD_H1;
input int             InpSlot3Lookback = 8;
input ENUM_SIGNAL_MODE InpSlot3Mode    = SIGNAL_LIVE_CANDLE;

input group "Slot 4"
input bool            InpSlot4Enabled  = true;
input ENUM_TIMEFRAMES InpSlot4TF       = PERIOD_M15;
input int             InpSlot4Lookback = 16;
input ENUM_SIGNAL_MODE InpSlot4Mode    = SIGNAL_CLOSED_CANDLE; // Ismae: M15 slot on the closed candle

input group "Slot 5"
input bool            InpSlot5Enabled  = false; // v2.11 default: 4 Matrix slots (H1/16, H4/2, H1/8, M15/16)
input ENUM_TIMEFRAMES InpSlot5TF       = PERIOD_M15;
input int             InpSlot5Lookback = 16;
input ENUM_SIGNAL_MODE InpSlot5Mode    = SIGNAL_LIVE_CANDLE;

enum RR_STOP { RR_STOP_CANDLES=0, RR_STOP_BOX_MID=1, RR_STOP_BOX_EDGE=2 };
input group "UI options (v2.40, display only: trading logic is identical to v2.30)"
input bool InpUiEdgeBar=false;      // 1) Symbol cell stays plain; breakout colour shows as a thin edge bar (off: full colour, as in earlier versions)
input bool InpLightOnReady=true;    // Symbol cell lights up in the buy / sell colour when the full setup is READY
input bool InpUiBlockedWords=true;  // 2) Blocked setups say why in plain words instead of the gate chips
input bool InpUiBoldGates=true;     // 3) Brighter gate chips with check / cross marks, gold border on the first failing gate
input bool InpUiStatusBar=true;     // 4) Status line: trading window, next pause / open, next M15 decision countdown
input bool InpUiNearFilter=true;    // 5) Filter button gets "Near" (one gate away); rows with more gates passed sort higher
input bool InpUiSlimLocks=true;     // 6) Time Locks as slim arrows, more room for the Matrix
input bool InpUiTradeR=true;        // 7) Open trades show current R with BE / TRAIL stage; no-stop trades get a red border
input bool InpUiMatrixBars=true;    // 8) Matrix cells show a strength bar instead of the number (number in the tooltip)
input group "Setup column and R:R preview (v2.11)"
input bool    InpSortFreshFirst=true;      // Sort: fresh Ready > Preview > older Ready > Watching
input int     InpFreshMinutes=60;          // A Ready setup counts as fresh for this many minutes
input RR_STOP InpRRStop=RR_STOP_CANDLES;   // R:R stop: beyond last candles (your rule), box middle or box edge
input ENUM_TIMEFRAMES InpRRStopTF=PERIOD_H2; // Candle stop: timeframe you trade on
input int     InpRRStopBars=3;             // Candle stop: candles counted, including the current one
input double  InpRRTargetR=2.0;            // Your target, in R (risk multiples): trail from here
input double  InpRRBreakevenR=1.0;         // Your breakeven move, in R
input double  InpRRTargetBoxes=1.0;        // Room check: box heights projected past the breakout edge
input int     InpForceRefreshSeconds=30;   // Recalculate quiet symbols at least this often
input group "Live or closed candle per rule timeframe (v2.11)"
input ENUM_SIGNAL_MODE InpXuM15Mode=SIGNAL_CLOSED_CANDLE; // XU M15 gate (Ismae: closed candle)
input ENUM_SIGNAL_MODE InpXuH1Mode=SIGNAL_LIVE_CANDLE;  // XU H1 gate
input ENUM_SIGNAL_MODE InpXuH4Mode=SIGNAL_LIVE_CANDLE;  // XU H4 gate
input ENUM_SIGNAL_MODE InpCFBGate1Mode=SIGNAL_LIVE_CANDLE; // CFB gate 1
input ENUM_SIGNAL_MODE InpCFBGate2Mode=SIGNAL_LIVE_CANDLE; // CFB gate 2
input ENUM_SIGNAL_MODE InpCFBGate3Mode=SIGNAL_LIVE_CANDLE; // CFB gate 3
// Matrix slots use InpSlot1Mode..InpSlot5Mode, Time Locks use InpMode1..InpMode7,
// and the R:R stop candles always include the live candle.
// In the confirmed pass, a frame set to live reads its live candle.
bool XuClosed(const int k,const bool closed)
{
   ENUM_SIGNAL_MODE m=(k==0 ? InpXuM15Mode:(k==1 ? InpXuH1Mode:InpXuH4Mode));
   return closed && m==SIGNAL_CLOSED_CANDLE;
}
bool CfbClosed(const int k,const bool closed)
{
   ENUM_SIGNAL_MODE m=(k==0 ? InpCFBGate1Mode:(k==1 ? InpCFBGate2Mode:InpCFBGate3Mode));
   return closed && m==SIGNAL_CLOSED_CANDLE;
}

struct BoxState
{
   bool valid;
   int rank;
   double pct;
   double close_price;
   double top;
   double bottom;
   double avgHigh;
   double avgLow;
   double trendHigh;
   double trendLow;
   double atr;      // v2.20: ATR(14) of the bars before the signal bar
   datetime signal_time;
};

bool SlotEnabled(int slot)
{
   switch(slot)
   {
      case 0:return InpSlot1Enabled;
      case 1:return InpSlot2Enabled;
      case 2:return InpSlot3Enabled;
      case 3:return InpSlot4Enabled;
      case 4:return InpSlot5Enabled;
   }
   return false;
}

ENUM_TIMEFRAMES SlotTF(int slot)
{
   switch(slot)
   {
      case 0:return InpSlot1TF;
      case 1:return InpSlot2TF;
      case 2:return InpSlot3TF;
      case 3:return InpSlot4TF;
      case 4:return InpSlot5TF;
   }
   return PERIOD_CURRENT;
}

int SlotLookback(int slot)
{
   int v=16;
   switch(slot)
   {
      case 0:v=InpSlot1Lookback;break;
      case 1:v=InpSlot2Lookback;break;
      case 2:v=InpSlot3Lookback;break;
      case 3:v=InpSlot4Lookback;break;
      case 4:v=InpSlot5Lookback;break;
   }
   return MathMax(2,v);
}

ENUM_SIGNAL_MODE SlotMode(int slot)
{
   switch(slot)
   {
      case 0:return InpSlot1Mode;
      case 1:return InpSlot2Mode;
      case 2:return InpSlot3Mode;
      case 3:return InpSlot4Mode;
      case 4:return InpSlot5Mode;
   }
   return SIGNAL_CLOSED_CANDLE;
}

int SlotSignalShift(int slot)
{
   return (SlotMode(slot)==SIGNAL_CLOSED_CANDLE ? 1 : 0);
}

int DetermineRank(double c,const BoxState &s)
{
   if(c>=s.top)       return 6;
   if(c>=s.trendHigh) return 5;
   if(c>=s.avgHigh)   return 4;
   if(c>s.avgLow)     return 3;
   if(c>s.trendLow)   return 2;
   if(c>s.bottom)     return 1;
   return 0;
}

bool CalculateBox(string symbol,ENUM_TIMEFRAMES tf,int signalShift,int lookback,BoxState &s)
{
   s.valid=false;s.signal_time=0;
   lookback=MathMax(2,lookback);

   int rangeStart=signalShift+(InpExcludeSignalBarFromBox ? 1 : 0);
   int need=rangeStart+MathMax(lookback,15)+2;

   MqlRates rates[];
   ArraySetAsSeries(rates,true);
   int copied=CopyRates(symbol,tf,0,need,rates);
   if(copied<need)
      return false;

   s.top=-DBL_MAX;
   s.bottom=DBL_MAX;
   double sumHigh=0.0;
   double sumLow=0.0;

   for(int i=rangeStart;i<rangeStart+lookback;i++)
   {
      s.top=MathMax(s.top,rates[i].high);
      s.bottom=MathMin(s.bottom,rates[i].low);
      sumHigh+=rates[i].high;
      sumLow+=rates[i].low;
   }

   // v2.20: simple ATR(14) over the 14 bars that precede the signal bar.
   s.atr=0.0;
   for(int i=signalShift+1;i<=signalShift+14;i++)
      s.atr+=MathMax(rates[i].high,rates[i+1].close)-MathMin(rates[i].low,rates[i+1].close);
   s.atr/=14.0;

   s.avgHigh=sumHigh/lookback;
   s.avgLow=sumLow/lookback;
   s.trendHigh=(s.top+s.avgHigh)/2.0;
   s.trendLow=(s.bottom+s.avgLow)/2.0;
   s.close_price=rates[signalShift].close;
   s.signal_time=rates[signalShift].time;

   double half=(s.top-s.bottom)/2.0;
   if(half<=0.0)
      return false;

   s.pct=100.0*(s.close_price-(s.top+s.bottom)/2.0)/half;
   s.rank=DetermineRank(s.close_price,s);
   s.valid=true;
   return true;
}


input bool InpSortPower=true;
input bool InpAlertMatrixAlignment=false;
int LastAlignment[64];
input int InpDotSize=18;
input string InpDotFont="Segoe UI Symbol"; // Font for the XU arrows (thick up/down arrows)
input int InpRowHeight=46;

input bool InpStrictTrend=false;
input int InpPullbackExpiry=8;
input double InpPullbackDepth=0.5;
input int InpMaxQuoteAge=180;
ulong CycleMs=0;
long SlowestScanAge=0;
// v2.11 fix: true while the broker's trading session for this symbol is open.
// Outside sessions (weekends, holidays, daily breaks) a quote is naturally old,
// so the quote-age check must not blank the panel. v2.10 showed NO DATA then.
bool InTradeSession(const string sym)
{
   MqlDateTime dt;TimeToStruct(TimeTradeServer(),dt);
   datetime sec=(datetime)(dt.hour*3600+dt.min*60+dt.sec);
   datetime from,to;
   for(uint k=0;k<10 && SymbolInfoSessionTrade(sym,(ENUM_DAY_OF_WEEK)dt.day_of_week,k,from,to);k++)
   {
      if(sec>=from && (sec<to || to==0))return true;
   }
   return false;
}
class CBreakoutEngine
{
   BOPacket packets[64];
   BoxState sample[64][5];
   BoxState closed[64][5];
   datetime closedAt[64][5];
   string names[64];
   double powers[64];
public:
double ComputePower(int row,bool &allUp,bool &allDn,int &used)
{
   used=0;
   int upBreakouts=0;
   int downBreakouts=0;
   double strengthSum=0.0;
   double signedSum=0.0;
   double absSignedSum=0.0;
   double extensionSum=0.0;

   for(int slot=0;slot<5;slot++)
   {
      if(!SlotEnabled(slot))
         continue;

      BoxState s;
      s=sample[row][slot];
      if(!s.valid)
         continue;

      used++;
      int d=s.rank-3;
      double ad=(double)MathAbs(d);
      strengthSum+=ad/3.0;
      signedSum+=(double)d;
      absSignedSum+=ad;

      if(s.rank==6) upBreakouts++;
      if(s.rank==0) downBreakouts++;

      double ext=(MathAbs(s.pct)-100.0)/100.0;
      if(ext<0.0) ext=0.0;
      if(ext>1.0) ext=1.0;
      extensionSum+=ext;
   }

   int active=0;
   for(int slot=0;slot<5;slot++)
      if(SlotEnabled(slot))
         active++;

   allUp=(active>0 && used==active && upBreakouts==active);
   allDn=(active>0 && used==active && downBreakouts==active);

   if(used<=0)
      return 0.0;

   double avgStrength=strengthSum/(double)used;
   double coherence=(absSignedSum>0.0 ? MathAbs(signedSum)/absSignedSum : 0.0);
   double avgExtension=extensionSum/(double)used;

   double score=0.0;
   score+=50.0*avgStrength*(0.25+0.75*coherence);
   score+=20.0*coherence;
   score+=10.0*avgExtension;
   if(allUp || allDn)
      score+=20.0;

   if(score<0.0) score=0.0;
   if(score>100.0) score=100.0;
   return score;
}
   void Reset(){for(int i=0;i<64;i++) names[i]="";}
   void Update(int row,string sym)
   {
      names[row]=sym;
      BOPacket p; BOEmpty(p);
      for(int k=0;k<5;k++){
         p.enabled[k]=SlotEnabled(k); if(!p.enabled[k])continue;
         ENUM_TIMEFRAMES tf=SlotTF(k);
         p.tf[k]=tf;p.lookback[k]=SlotLookback(k);p.mode[k]=SlotMode(k);
         datetime current=iTime(sym,tf,0);
         sample[row][k].valid=false;
         if(current<=0 || !SeriesInfoInteger(sym,tf,SERIES_SYNCHRONIZED) || !TerminalInfoInteger(TERMINAL_CONNECTED)){closedAt[row][k]=0;continue;}
         if(closedAt[row][k]!=current || !closed[row][k].valid){
            if(CalculateBox(sym,tf,1,p.lookback[k],closed[row][k]))closedAt[row][k]=current;
         }
         BoxState b=closed[row][k];
         p.closed_valid[k]=b.valid;p.closed_pct[k]=b.pct;p.closed_time[k]=b.signal_time;
         p.closed_size[k]=(b.valid && b.atr>0 ? (b.top-b.bottom)/b.atr:0);
         if(p.mode[k]==0)CalculateBox(sym,tf,0,p.lookback[k],b);
         sample[row][k]=b;p.valid[k]=b.valid;p.pct[k]=b.pct;p.signal_time[k]=b.signal_time;
         p.size[k]=(b.valid && b.atr>0 ? (b.top-b.bottom)/b.atr:0);
      }
      int used=0;powers[row]=ComputePower(row,p.full_up,p.full_down,used);
      p.updated=TimeLocal();packets[row]=p;
   }
   bool Fresh(int row){
      MqlTick t;
      return names[row]!="" && TimeLocal()-packets[row].updated<=MathMax(10,InpRefreshSeconds*70/InpRowsPerTimer)
         && SymbolInfoTick(names[row],t) && t.time>0 && TerminalInfoInteger(TERMINAL_CONNECTED)
         && (TimeTradeServer()-t.time<=InpMaxQuoteAge || !InTradeSession(names[row]));
   }
   bool Get(string sym,BOPacket &p){
      for(int i=0;i<64;i++)if(names[i]==sym && Fresh(i)){p=packets[i];return true;}
      BOEmpty(p);return false;
   }
   double Power(int i){return powers[i];}
   // v2.11 helpers: row-indexed access (no name search), skip support, box access.
   bool GetRow(int row,BOPacket &p){if(row<0 || row>=64 || !Fresh(row)){BOEmpty(p);return false;}p=packets[row];return true;}
   bool Complete(int row)
   {
      if(row<0 || row>=64 || names[row]=="")return false;
      for(int k=0;k<5;k++)if(SlotEnabled(k) && !sample[row][k].valid)return false;
      return true;
   }
   // No new tick: the packet is still correct, so only its sample time moves.
   void Touch(int row){if(row>=0 && row<64 && names[row]!="")packets[row].updated=TimeLocal();}
   bool Box(int row,int slot,bool closedBox,BoxState &b)
   {if(row<0 || row>=64 || slot<0 || slot>=5)return false;if(closedBox)b=closed[row][slot];else b=sample[row][slot];return b.valid;}
   BO_HIGHLIGHT HighlightRow(int row){BOPacket p;if(GetRow(row,p))return BOClassify(p);return BO_NONE;}
   BO_HIGHLIGHT Highlight(string sym){BOPacket p;if(Get(sym,p))return BOClassify(p);return BO_NONE;}
   string Status(){
      long age=0;for(int i=0;i<64;i++)if(names[i]!="")age=MathMax(age,TimeLocal()-packets[i].updated);
      return StringFormat("Standalone | previous refresh %d ms | breakout age %d s | lock/XU age %d s",CycleMs,age,SlowestScanAge);
   }
};

CBreakoutEngine GoldBug;
int SlotCount=6;
string Requested[64],Prefix,ChartPrefix="",ChartSuffix="",Notice="";
int RowCount=0,Cursor=0,Page=0,Capacity=18,PanelWidth=0,UiFont=10;
bool Busy=false;
double B34[],B35[],B36[],B37[],B38[],B39[],B40[],B41[],B42[];
double B18[],B19[],B20[],B21[],B22[],B23[],B24[],B25[],B26[],B27[],B28[],B29[],B30[],B31[],B32[],B33[];
double B0[],B1[],B2[],B3[],B4[],B5[],B6[],B7[],B8[],B9[],B10[],B11[],B12[],B13[],B14[],B15[],B16[],B17[];
color Base=C'18,23,31',RowBase=C'25,32,43',Muted=clrSilver;

string StateLabel(){return(Config.live ? "LIVE/MIXED previews":"CLOSED confirmation");}
string TFName(const ENUM_TIMEFRAMES tf){string s=EnumToString(tf);StringReplace(s,"PERIOD_","");return s;}
string RoleCode(const LOCK_ROLE role){if(role==LOCK_PARENT)return "P";if(role==LOCK_PULLBACK)return "PB";return "T";}
string Side(const int dir){if(dir==1)return "UP";if(dir==-1)return "DOWN";return "WAIT";}
string ShortStage(const LOCK_STAGE stage)
{
   if(stage==LOCK_ALIGNED)return "ARMED";if(stage==LOCK_PULLING)return "PULLBACK";
   if(stage==LOCK_RECOVERING)return "RECOVERY";if(stage==LOCK_VALID)return "VALID";
   if(stage==LOCK_CANCELLED)return "CANCELLED";return "WAIT";
}
string Cut(const string s,const int limit){return(StringLen(s)>limit ? StringSubstr(s,0,limit-2)+"..":s);}
string Upper(string s){StringToUpper(s);return s;}
bool Exists(const string symbol){bool custom=false;return SymbolExist(symbol,custom);}
bool Bare(const string s){return StringLen(s)==6 && s==Upper(s) && StringFind(s,".")<0 && StringFind(s,"_")<0;}
void InferAffixes()
{
   ChartPrefix=InpSymbolPrefix;ChartSuffix=InpSymbolSuffix;
   if(!InpUseChartAffixes || ChartPrefix!="" || ChartSuffix!="")return;
   string names[];StringSplit(InpSymbols,',',names);
   for(int i=0;i<ArraySize(names);i++)
   {
      StringTrimLeft(names[i]);StringTrimRight(names[i]);if(!Bare(names[i]))continue;
      int at=StringFind(Upper(_Symbol),names[i]);if(at<0)continue;
      ChartPrefix=StringSubstr(_Symbol,0,at);ChartSuffix=StringSubstr(_Symbol,at+6);return;
   }
}
string Resolve(const string request,string &error)
{
   error="";
   if(Bare(request) && (ChartPrefix!="" || ChartSuffix!=""))
   {string preferred=ChartPrefix+request+ChartSuffix;if(Exists(preferred))return preferred;}
   if(Exists(request))return request;
   if(!Bare(request)){error="Symbol not found; enter exact broker name";return "";}
   string only="",watched="";int count=0,watch_count=0;
   for(int j=0;j<SymbolsTotal(false);j++)
   {
      string candidate=SymbolName(j,false);if(StringFind(Upper(candidate),request)<0)continue;
      only=candidate;count++;
      if(SymbolInfoInteger(candidate,SYMBOL_SELECT)){watched=candidate;watch_count++;}
   }
   if(count==1)return only;
   if(watch_count==1)return watched;
   error=(count==0 ? "Symbol not found; enter exact broker name":"Ambiguous symbol; specify full broker name");return "";
}
CScanRow ConfirmedRows[64];
CXuRow XuRows[64];
CScanSeries GateSeries[64][3];
bool GateSync[64][3];
ENUM_TIMEFRAMES GateTF[3];
CPipCounter Pips;
SetupReading SetupRows[64];
SetupAlert AlertRows[64];
datetime ScanSample[64],MeterSample=0;
int DetailRow=-1,ViewFilter=0,VisibleRows[64],VisibleCount=0;

string ProfileName()
{if(InpSetupProfile==PROFILE_M30)return "H4/H2/H1 + M30";return(InpSetupProfile==PROFILE_LOCKS ? "Time Locks":(InpProfileRequireTimeLocks ? "GoldBug + XU + Locks":"GoldBug + XU")+(InpSetupCandle==SETUP_ON_LIVE ? " (live bar)":(InpSetupCandle==SETUP_PER_FRAME ? " (per-TF candles)":" (closed bar)")));}
string SetupLabel(const GB_SETUP_STATE state)
{
   if(state==SETUP_DATA)return "Data unavailable";
   if(state==SETUP_PREVIEW)return "Preview";
   if(state==SETUP_CONFIRMED)return(SetupAnyLive() && InpSetupProfile==PROFILE_BREAKOUT_XU ? "Live":"Confirmed");
   if(state==SETUP_BLOCKED)return "Blocked";
   return "Watching";
}
int GateDirection(const int row,const int k,const bool closed,const datetime now)
{
   if(!GateSync[row][k])return 0;
   ScanCandle s;
   bool ok=(closed ? GateSeries[row][k].Get(GateSeries[row][k].Count()-1,s):GateSeries[row][k].Live(now,s));
   return(ok && s.value.ready ? s.cfb:0);
}
bool TimeLockSetup(CScanRow &r,SetupReading &s)
{
   s.reason=r.StatusReason();
   int bias=r.Bias();
   if(bias!=0 && (r.Stage()==LOCK_PULLING || r.Stage()==LOCK_RECOVERING))
      for(int k=0;k<SlotCount;k++)if(r.Direction(k)!=bias)
      {s.reason="Waiting on "+TFName(Config.tf[k])+" "+Side(bias)+" | "+s.reason;break;}
   if(!r.Ready()){s.state=SETUP_DATA;return false;}
   int direction=r.FullOpportunity();
   if(direction==0)return false;
   s.side=direction;s.event=r.FullSignalTime();s.trigger=TFName(r.DecisionTF());
   return true;
}
// ---------------------------------------------------------------------------
// v2.20 fresh-cross tracker for the GoldBug + XU profile.
// Confirmed fires only when the qualifying-timeframe count CROSSES the minimum,
// and only for InpMaxSetupAgeBars bars of the fastest enabled slot timeframe.
// Closed mode: the crossing bar is a closed bar. Live mode: the open bar counts
// as age 0 and can repaint until it closes.
// ---------------------------------------------------------------------------
#define FRESH_MAX 12
// Which candle each setup input reads. Per timeframe mode uses each GoldBug slot's
// own Live/Closed setting (Slot 1-5 groups) and the XU switches.
bool SlotLiveForSetup(const int k)
{
   if(InpSetupCandle==SETUP_ON_LIVE)return true;
   if(InpSetupCandle==SETUP_PER_FRAME)return SlotMode(k)==SIGNAL_LIVE_CANDLE;
   return false;
}
bool XuLiveForSetup(const int k) // k: 0 M15, 1 H1, 2 H4
{
   if(InpSetupCandle==SETUP_ON_LIVE)return true;
   if(InpSetupCandle==SETUP_PER_FRAME)return(k==0 ? InpXuM15Mode:(k==1 ? InpXuH1Mode:InpXuH4Mode))==SIGNAL_LIVE_CANDLE;
   return false;
}
bool CfbClosedFor(const int k)
{
   if(InpSetupCandle==SETUP_ON_CLOSED)return true;
   if(InpSetupCandle==SETUP_ON_LIVE)return false;
   return(k==0 ? InpCFBGate1Mode:(k==1 ? InpCFBGate2Mode:InpCFBGate3Mode))==SIGNAL_CLOSED_CANDLE;
}
bool DotsLiveForSetup()
{
   if(InpSetupCandle==SETUP_ON_LIVE)return true;
   if(InpSetupCandle==SETUP_PER_FRAME)return InpDotsLive;
   return false;
}
string DotMethodName(){return(InpDotMethod==DOT_KALMAN ? "Kalman":(InpDotMethod==DOT_MA_SLOPE ? "MA slope":"XU MA"));}
ENUM_TIMEFRAMES GateLockTF[6];int GateLockCount=0;
bool SetupAnyLive()
{
   for(int k=0;k<5;k++)if(SlotEnabled(k) && SlotLiveForSetup(k))return true;
   for(int k=0;k<3;k++)if(XuLiveForSetup(k))return true;
   if(G_GateDots && DotsLiveForSetup())return true;
   return false;
}
struct FreshCount
{
   bool ok;            // every enabled slot had data
   int up,down,missing,enabled;
   int fast[2];        // fastest qualifying slot for up [0] and down [1]
   BoxState box[5];
   string up_tfs,down_tfs;
};
struct FreshSetup
{
   datetime bar;       // fastest-TF bar the closed history was built for
   int depth;          // closed history entries actually computed
   FreshCount hist[FRESH_MAX]; // hist[j] = state at the close of fast bar j (1 = latest closed)
};
FreshSetup FreshRows[64];
ENUM_TIMEFRAMES FastTF=PERIOD_M15;
int SessionStartMin=0,SessionEndMin=0;

int ParseHHMM(const string text)
{
   string parts[];if(StringSplit(text,':',parts)!=2)return -1;
   int h=(int)StringToInteger(parts[0]),m=(int)StringToInteger(parts[1]);
   if(h<0 || h>23 || m<0 || m>59)return -1;
   return h*60+m;
}
bool InSession(string &why)
{
   if(!InpUseSessionFilter)return true;
   MqlDateTime t;TimeToStruct(TimeTradeServer(),t);
   int now=t.hour*60+t.min;
   bool inside=(SessionStartMin<=SessionEndMin ? (now>=SessionStartMin && now<SessionEndMin)
                                               : (now>=SessionStartMin || now<SessionEndMin));
   if(!inside)why="Outside session "+InpSessionStart+"-"+InpSessionEnd+" server time";
   return inside;
}
// Index of the last bar of tf that had CLOSED by time T.
int ClosedShiftAt(const string sym,const ENUM_TIMEFRAMES tf,const datetime T)
{
   int b=iBarShift(sym,tf,T-1,false);if(b<0)return -1;
   datetime open=iTime(sym,tf,b);if(open<=0)return -1;
   if(open+PeriodSeconds(tf)>T)b++;
   return b;
}
bool BoxSizeOk(const BoxState &b)
{return InpMinBoxATR<=0 || (b.atr>0 && b.top-b.bottom>=InpMinBoxATR*b.atr);}
// T==0 means "now": live slots read their open bar, closed slots their last closed bar.
void FreshCountAt(const string sym,const datetime T,FreshCount &c)
{
   c.ok=true;c.up=0;c.down=0;c.missing=0;c.enabled=0;c.fast[0]=-1;c.fast[1]=-1;c.up_tfs="";c.down_tfs="";
   int ul[5],dl[5],el[5],nu=0,nd=0,ne=0;
   for(int k=0;k<5;k++)
   {
      c.box[k].valid=false;
      if(!SlotEnabled(k))continue;
      ENUM_TIMEFRAMES tf=SlotTF(k);
      int key=(InpCountUniqueTF ? (int)tf:100000+k);
      AddUnique(el,ne,key);
      int shift=(T!=0 ? ClosedShiftAt(sym,tf,T):(SlotLiveForSetup(k) ? 0:ClosedShiftAt(sym,tf,iTime(sym,FastTF,0))));
      if(shift<0 || !CalculateBox(sym,tf,shift,SlotLookback(k),c.box[k])){c.missing++;c.ok=false;continue;}
      if(!BoxSizeOk(c.box[k]))continue;
      for(int side=0;side<2;side++)
      {
         bool hit=(side==0 ? c.box[k].pct>=99.0:c.box[k].pct<=-99.0);
         if(!hit)continue;
         bool fresh_tf=(side==0 ? AddUnique(ul,nu,key):AddUnique(dl,nd,key));
         if(fresh_tf){if(side==0)c.up_tfs+=" "+TFName(tf);else c.down_tfs+=" "+TFName(tf);}
         if(c.fast[side]<0 || PeriodSeconds(tf)<PeriodSeconds(SlotTF(c.fast[side])))c.fast[side]=k;
      }
   }
   c.up=nu;c.down=nd;c.enabled=ne;
}
int FreshSide(const FreshCount &c)
{
   bool u=c.up>=InpMinUniqueTF,d=c.down>=InpMinUniqueTF;
   return(u && !d ? 1:(d && !u ? -1:0));
}
// Rebuilds the closed history only when a new fastest-TF bar has closed.
void FreshRefresh(const int row,const string sym)
{
   datetime last=iTime(sym,FastTF,1);
   if(last<=0){FreshRows[row].bar=0;FreshRows[row].depth=0;return;}
   if(FreshRows[row].bar==last && FreshRows[row].depth>0 && FreshRows[row].hist[1].ok)return;
   int want=(int)MathMin(FRESH_MAX-1,MathMax(InpMaxSetupAgeBars+2,(G_Order!=SLOTORDER_ANY ? FRESH_MAX-1:0)));
   FreshRows[row].depth=0;
   for(int j=1;j<=want;j++)
   {
      datetime T=iTime(sym,FastTF,j-1); // close of bar j = open of bar j-1
      if(T<=0)break;
      FreshCountAt(sym,T,FreshRows[row].hist[j]);
      FreshRows[row].depth=j;
   }
   FreshRows[row].bar=last;
}
struct FreshResult
{
   bool data;          // false = cannot decide
   int side,age;       // age in fastest-TF bars since the crossing
   bool late;
   datetime event;
   FreshCount now;
};
void FreshEvaluate(const int row,const string sym,FreshResult &r)
{
   r.data=true;r.side=0;r.age=0;r.late=false;r.event=0;
   FreshRefresh(row,sym);
   int depth=FreshRows[row].depth;
   bool live=SetupAnyLive();
   if(depth<1){r.data=false;return;}
   if(live)FreshCountAt(sym,0,r.now);else r.now=FreshRows[row].hist[1];
   r.side=FreshSide(r.now);
   if(r.side==0){r.data=(r.now.ok || MathMax(r.now.up,r.now.down)+r.now.missing<InpMinUniqueTF);return;}
   // Walk back through closed bars until the count was below the minimum.
   int first=(live ? 1:2);
   for(int j=first;j<=depth;j++)
   {
      int count=(r.side==1 ? FreshRows[row].hist[j].up:FreshRows[row].hist[j].down);
      if(!FreshRows[row].hist[j].ok){r.late=true;r.age=j-first+1;return;} // unknown history: stay conservative
      if(count<InpMinUniqueTF || FreshSide(FreshRows[row].hist[j])!=r.side)
      {
         r.age=j-first;
         // Event = close time of the crossing bar (closed) or open time of the live bar.
         r.event=(live && r.age==0 ? iTime(sym,FastTF,0):iTime(sym,FastTF,j-2));
         // Fix (v2.30): the history holds one extra bar in live mode, so cap the age explicitly.
         if(r.age>InpMaxSetupAgeBars)r.late=true;
         return;
      }
   }
   r.late=true;r.age=depth-first+1;
}
// Just beyond the high/low of the last InpRRStopBars candles of InpRRStopTF, current candle included.
bool SwingStop(const string sym,const int side,const int bars,double &stop)
{
   MqlRates h[];ArraySetAsSeries(h,true);
   int need=MathMax(bars,15)+1;
   if(CopyRates(sym,InpRRStopTF,0,need,h)<need)return false;
   double hi=-DBL_MAX,lo=DBL_MAX,satr=0;
   for(int j=0;j<bars;j++){hi=MathMax(hi,h[j].high);lo=MathMin(lo,h[j].low);}
   for(int j=1;j<=14;j++)satr+=MathMax(h[j].high,h[j+1].close)-MathMin(h[j].low,h[j+1].close);
   double sbuf=InpSwingBufferATR*satr/14.0;
   double spread=SymbolInfoDouble(sym,SYMBOL_ASK)-SymbolInfoDouble(sym,SYMBOL_BID);
   stop=(side==1 ? lo-sbuf:hi+sbuf+MathMax(spread,0));
   return true;
}
// Entry, stop and target from the fastest qualifying box.
bool FreshPlan(const string sym,const FreshResult &r,SetupReading &s,double &ext,double &spread,double &risk,string &why)
{
   int k=r.now.fast[r.side==1 ? 0:1];
   if(k<0){why="No qualifying box";return false;}
   BoxState b=r.now.box[k];
   MqlTick t;if(!SymbolInfoTick(sym,t) || t.bid<=0 || t.ask<=0){why="No quote";return false;}
   double entry=(r.side==1 ? t.ask:t.bid),mid=(b.top+b.bottom)*0.5,buf=InpStopBufferATR*b.atr;
   double stop=0;
   if(InpRRStop==RR_STOP_CANDLES)
   {if(!SwingStop(sym,r.side,InpRRStopBars,stop)){why="Stop TF history loading";return false;}}
   else if(InpRRStop==RR_STOP_BOX_MID)stop=(r.side==1 ? mid-buf:mid+buf);
   else stop=(r.side==1 ? b.bottom-buf:b.top+buf);
   risk=r.side*(entry-stop);spread=t.ask-t.bid;
   ext=(b.atr>0 ? (r.side==1 ? (t.bid-b.top):(b.bottom-t.ask))/b.atr:0);
   int digits=(int)SymbolInfoInteger(sym,SYMBOL_DIGITS);
   s.entry=NormalizeDouble(entry,digits);s.stop=NormalizeDouble(stop,digits);
   s.target=NormalizeDouble(entry+r.side*InpRRTargetR*risk,digits);
   if(risk<=0){why="Price back past the stop level";return false;}
   why="";return true;
}
string PlanText(const string sym,const SetupReading &s)
{
   int d=(int)SymbolInfoInteger(sym,SYMBOL_DIGITS);
   double be=s.entry+(s.target-s.entry)*InpRRBreakevenR/InpRRTargetR;
   return "E "+DoubleToString(s.entry,d)+" SL "+DoubleToString(s.stop,d)+" BE@"+DoubleToString(be,d)+" Trail@"+DoubleToString(s.target,d);
}
// ===================== ANTI-SPIKE BREAKOUT FILTERS + TRADING DAYS (Ismae, 2026-11-28) =====================
// Self-contained: needs only FastTF, SlotTF, SlotLookback, ClosedShiftAt, CalculateBox, TimeTradeServer (dashboard) and the
// slot index of the breakout box (FreshCount.fast[]). The same block can be pasted into the v2.30 dashboard.
// Candles are CLOSED candles of the fastest slot timeframe (M15). The box is the one of the fastest slot that is
// at +/-99 on the trade side, as it stood when the breakout candle closed (signal bar excluded from the box).
input group "Anti-spike breakout filters"
input bool   InpBreakDistOn=true;        // 1) Breakout candle closes beyond the box by a minimum distance
input double InpBreakMinATR=0.5;         //    Minimum distance beyond the box edge, in ATR(14) of the box timeframe
input bool   InpBreakHoldOn=true;        // 2) Hold: the next closed candle does not close back inside the box
input bool   InpBreakBodyOn=true;        // 3) Body strength of the breakout candle
input double InpBreakBodyPct=60.0;       //    Body at least this % of the candle's range
input double InpBreakOuterPct=33.0;      //    Close within this % of the range from the breakout-side extreme
input group "Weekly trading window (Ismae, Chicago time)"
input bool   InpDayFilter=true;          // Trade only from Monday evening (Chicago) until Friday before the New York open
input string InpWeekOpenChicago="19:00"; // Monday start, Chicago time (Ismae: 7 PM)
input string InpFridayCloseNY="08:00";   // Friday stop, New York time (before the 09:30 NY open; = 07:00 Chicago)
input bool   InpDailyPauseOn=true;       // No new trades every day between the two Chicago times below
input string InpPauseStartChicago="14:00"; // Daily pause start, Chicago time (Ismae: 2 PM)
input string InpPauseEndChicago="19:00";   // Daily pause end, Chicago time (Ismae: 7 PM)
input int    InpServerMinusNYHours=7;    // Tester: server time minus New York time (7 for brokers on GMT+2/+3 with US DST)

struct BreakCheck
{
   int bar;                              // FastTF shift of the breakout candle (0 = none found)
   double dist_atr,body_pct,outer_pct;
   bool dist_ok,hold_ok,body_ok,ok;
};
int WeekOpenChicagoMin=19*60,FridayCloseNYMin=8*60,PauseStartMin=14*60,PauseEndMin=19*60;

// Box edge and ATR for slot k as they stood when FastTF candle j (closed) closed.
bool BreakEdgeAt(const string sym,const int k,const int j,const int side,double &edge,double &atr)
{
   datetime T=iTime(sym,FastTF,j-1);if(T<=0)return false;
   ENUM_TIMEFRAMES tf=SlotTF(k);
   int shift=ClosedShiftAt(sym,tf,T);
   BoxState b;
   if(shift<0 || !CalculateBox(sym,tf,shift,SlotLookback(k),b))return false;
   edge=(side==1 ? b.top:b.bottom);atr=b.atr;
   return(atr>0);
}
// Breakout candle = the newest closed candle that closed beyond its box edge with no later close back inside.
// With the hold filter on it must have at least one later closed candle (so it is bar 2 or older).
void BreakoutCheck(const string sym,const int k,const int side,BreakCheck &c)
{
   c.bar=0;c.dist_atr=0;c.body_pct=0;c.outer_pct=100;c.dist_ok=false;c.hold_ok=false;c.body_ok=false;c.ok=false;
   if(k<0 || side==0)return;
   int maxj=MathMax(2,InpMaxSetupAgeBars+2);
   MqlRates r[];ArraySetAsSeries(r,true);
   if(CopyRates(sym,FastTF,0,maxj+1,r)<maxj+1)return;
   int j1=0,j2=0;double e1=0,a1=0,e2=0,a2=0;
   for(int j=1;j<=maxj && j2==0;j++)
   {
      double e=0,a=0;if(!BreakEdgeAt(sym,k,j,side,e,a))break;
      if(side*(r[j].close-e)<=0)continue;
      bool held=true;for(int i=1;i<j;i++)if(side*(r[i].close-e)<=0){held=false;break;}
      if(!held)continue;
      if(j1==0){j1=j;e1=e;a1=a;}
      if(j>=2){j2=j;e2=e;a2=a;}
   }
   c.hold_ok=(j2>0);
   int jb=(G_BreakHoldOn ? j2:j1);double eb=(G_BreakHoldOn ? e2:e1),ab=(G_BreakHoldOn ? a2:a1);
   if(jb>0)
   {
      c.bar=jb;
      double range=r[jb].high-r[jb].low;
      c.dist_atr=side*(r[jb].close-eb)/ab;
      if(range>0)
      {
         c.body_pct=100.0*MathAbs(r[jb].close-r[jb].open)/range;
         c.outer_pct=100.0*(side==1 ? r[jb].high-r[jb].close:r[jb].close-r[jb].low)/range;
      }
      c.dist_ok=(c.dist_atr>=InpBreakMinATR);
      c.body_ok=(side*(r[jb].close-r[jb].open)>0 && c.body_pct>=InpBreakBodyPct && c.outer_pct<=InpBreakOuterPct);
   }
   c.ok=((!G_BreakDistOn || c.dist_ok) && (!G_BreakHoldOn || c.hold_ok) && (!G_BreakBodyOn || c.body_ok));
}
// Dashboard: New York time from the computer's UTC clock with US DST rules
// (2nd Sunday of March 02:00 to 1st Sunday of November 02:00 local).
datetime NthSunday(const int year,const int mon,const int n)
{
   MqlDateTime d;ZeroMemory(d);d.year=year;d.mon=mon;d.day=1;
   datetime first=StructToTime(d);MqlDateTime f;TimeToStruct(first,f);
   int add=(7-f.day_of_week)%7;
   return first+(add+7*(n-1))*86400;
}
datetime NYTime()
{
   datetime utc=TimeGMT();
   if(utc<=0)return TimeTradeServer()-InpServerMinusNYHours*3600;
   MqlDateTime u;TimeToStruct(utc,u);
   datetime start=NthSunday(u.year,3,2)+7*3600;  // 02:00 EST = 07:00 UTC
   datetime end=NthSunday(u.year,11,1)+6*3600;   // 02:00 EDT = 06:00 UTC
   return utc-((utc>=start && utc<end) ? 4:5)*3600;
}
bool DayOk(string &why){if(!InpDayFilter)return true;return DayOkAt(NYTime(),why);}
// Weekly window in New York time. Chicago is always 1 hour behind New York (same DST dates).
bool DayOkAt(const datetime ny,string &why)
{
   MqlDateTime t;TimeToStruct(ny,t);
   int wm=t.day_of_week*1440+t.hour*60+t.min;           // minutes since Sunday 00:00 New York
   int open=1*1440+WeekOpenChicagoMin+60;                 // Monday, Chicago start + 1 h
   int close=5*1440+FridayCloseNYMin;                     // Friday, New York stop
   if(wm>=open && wm<close)
   {
      if(!InpDailyPauseOn)return true;
      int cm=(t.hour*60+t.min-60+1440)%1440;              // Chicago minute of day
      bool paused=(PauseStartMin<=PauseEndMin ? (cm>=PauseStartMin && cm<PauseEndMin):(cm>=PauseStartMin || cm<PauseEndMin));
      if(!paused)return true;
      why="Daily pause "+InpPauseStartChicago+"-"+InpPauseEndChicago+" Chicago";
      return false;
   }
   why=(t.day_of_week==5 ? "After Friday "+InpFridayCloseNY+" New York":"Before Monday "+InpWeekOpenChicago+" Chicago");
   return false;
}


// True when a position in this direction is already open on the symbol (same magic filter as the pip counter).
bool HasOpenTrade(const string sym,const int side)
{
   for(int k=PositionsTotal()-1;k>=0;k--)
   {
      ulong ticket=PositionGetTicket(k);if(ticket==0)continue;
      if(PositionGetString(POSITION_SYMBOL)!=sym)continue;
      if(InpPipMagic>=0 && PositionGetInteger(POSITION_MAGIC)!=InpPipMagic)continue;
      bool buy=(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY);
      if((buy ? 1:-1)==side)return true;
   }
   return false;
}
// ---- v2.50 helpers ----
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
void SetupBlock(SetupReading &s,const int side,const string brief,const string detail)
{s.state=SETUP_BLOCKED;s.side=side;s.brief=brief;s.reason=brief+" | "+detail;}
// closed=true is the actionable evaluation (closed or live per InpSetupCandle, with the
// fresh-cross, age and quality filters). closed=false is the old live preview.
bool ProfileSetup(const int row,const BOPacket &packet,const bool closed,const datetime now,SetupReading &s)
{
   int N=InpMinUniqueTF;
   bool on_live=SetupAnyLive();
   bool primary=closed;
   bool use_closed=(primary ? !on_live:false); // which XU / CFB readings to use
   string sym=Rows[row].Symbol();
   int up=0,down=0,missing=0,enabled=0,side=0;
   string tfs="";
   FreshResult fr;fr.data=true;fr.side=0;fr.age=0;fr.late=false;fr.event=0;
   if(primary)
   {
      FreshEvaluate(row,sym,fr);
      up=fr.now.up;down=fr.now.down;missing=fr.now.missing;enabled=fr.now.enabled;side=fr.side;
      tfs=(side==1 ? fr.now.up_tfs:fr.now.down_tfs);
   }
   else
   {
      SetupScoresEx(packet,false,InpCountUniqueTF,InpMinBoxATR,up,down,missing,enabled);
      side=(up>=N && down<N ? 1:(down>=N && up<N ? -1:0));
   }
   string counts="GB TFs +"+IntegerToString(up)+" / -"+IntegerToString(down)+" of "+IntegerToString(enabled);
   s.reason=counts;s.brief="";
   if(enabled<N){s.reason+=" | enable "+IntegerToString(N)+" different GoldBug timeframes";return false;}
   if(side==0)
   {
      if((primary && !fr.data) || (missing>0 && (up+missing>=N || down+missing>=N)))
      {s.state=SETUP_DATA;s.reason+=" | GoldBug data missing";}
      else s.reason+=" | need "+IntegerToString(N)+" timeframes same side";
      return false;
   }
   if(G_Xu)for(int k=2;k>=0;k--)
   {
      bool xu_closed=(primary ? !XuLiveForSetup(k):false);
      if(!XuRows[row].Valid(XuIndex[k],xu_closed)){s.state=SETUP_DATA;s.reason+=" | XU "+TFName(XuKey[k])+" data";return false;}
      int dir=XuRows[row].Get(XuIndex[k],xu_closed);
      if(dir==0){s.reason="Waiting on XU "+TFName(XuKey[k])+" (flat, inside neutral zone) | "+s.reason;return false;}
      if(dir!=side){s.reason="Waiting on XU "+TFName(XuKey[k])+" | "+s.reason;return false;}
   }
   // ---- v2.20 entry gates ----
   if(G_GateTimeLocks)
      for(int g=0;g<GateLockCount;g++)
      {
         int slot=-1;for(int k=0;k<SlotCount;k++)if(Config.tf[k]==GateLockTF[g]){slot=k;break;}
         int dir=(slot>=0 ? Rows[row].Direction(slot):0);
         if(dir==0){s.state=SETUP_DATA;s.reason+=" | Time Lock "+TFName(GateLockTF[g])+" data";return false;}
         if(dir!=side){s.reason="Waiting on Time Lock "+TFName(GateLockTF[g])+" | "+s.reason;return false;}
      }
   if(G_GateDots)
   {
      bool dc=(primary ? !DotsLiveForSetup():false);
      for(int k=0;k<5;k++)
      {
         if(!XuRows[row].DotValid(k,dc)){s.state=SETUP_DATA;s.reason+=" | "+DotMethodName()+" "+TFName(DotTF[k])+" data";return false;}
         int dir=XuRows[row].Dot(k,dc);
         if(dir!=side){s.reason="Waiting on "+DotMethodName()+" "+TFName(DotTF[k])+(dir==0 ? " (flat)":"")+" | "+s.reason;return false;}
      }
   }
   if(G_GatePairStrength || G_GateCurrency)
   {
      int f=XuPair(sym);
      if(f<0)
      {
         if(!InpSkipFxGatesNonFx){s.state=SETUP_DATA;s.reason+=" | no meter reading for this symbol";return false;}
      }
      else
      {
         if(!FMP_pairs[f].FMP_pair_ok){s.state=SETUP_DATA;s.reason+=" | Pair Strength data";return false;}
         if(G_GatePairStrength && !(side*FMP_pairs[f].FMP_score>InpPairStrengthMin))
         {s.reason="Waiting on Pair Strength "+FMP_Signed(FMP_pairs[f].FMP_score)+" (need "+(side==1 ? "above +":"below -")+DoubleToString(InpPairStrengthMin,0)+") | "+s.reason;return false;}
         if(G_GateCurrency)
         {
            int b=FMP_CurrencyIndex(StringSubstr(FMP_basket[f],0,3)),q=FMP_CurrencyIndex(StringSubstr(FMP_basket[f],3,3));
            if(b<0 || q<0 || !FMP_strength[b].FMP_valid || !FMP_strength[q].FMP_valid){s.state=SETUP_DATA;s.reason+=" | currency meter data";return false;}
            double hi=4.5+FMP_CurrencyNeutralHalfWidth,lo=4.5-FMP_CurrencyNeutralHalfWidth;
            double bs=FMP_strength[b].FMP_score,qs=FMP_strength[q].FMP_score;
            bool okc=(side==1 ? (bs>hi && !(qs>hi)):(bs<lo && !(qs<lo)));
            if(!okc){s.reason="Waiting on currency meter "+FMP_strength[b].FMP_name+" "+DoubleToString(bs,1)+" / "+FMP_strength[q].FMP_name+" "+DoubleToString(qs,1)+" | "+s.reason;return false;}
         }
      }
   }
   if(InpRequireCFBAgreement)
      for(int k=0;k<3;k++)
      {
         if(GateTF[k]==PERIOD_CURRENT)continue;
         int dir=GateDirection(row,k,(primary ? CfbClosedFor(k):false),now);
         if(dir==0){s.state=SETUP_DATA;s.reason+=" | CFB "+TFName(GateTF[k])+" data/neutral";return false;}
         if(dir!=side){s.reason="Waiting on CFB "+TFName(GateTF[k])+" | "+s.reason;return false;}
      }
   s.reason+=(G_Xu ? " | XU H4/H1/M15 agree":" | XU gate off (preset)")+(G_GateTimeLocks ? " | locks agree":"")+(G_GateDots ? " | "+DotMethodName()+" dots agree":"")+
             (G_GatePairStrength || G_GateCurrency ? " | meter agrees":"");
   s.trigger="XU M15/H1/H4 + GoldBug";
   if(primary)s.trigger+=tfs;
   else for(int k=0;k<5;k++)
   {
      if(!packet.enabled[k] || !packet.valid[k])continue;
      if(packet.pct[k]*side>=99.0)s.trigger+=" "+TFName((ENUM_TIMEFRAMES)packet.tf[k]);
   }
   if(InpProfileRequireTimeLocks)
   {
      SetupReading lock;SetupStart(lock);
      bool ok;
      if(use_closed && Config.live)ok=TimeLockSetup(ConfirmedRows[row],lock);
      else ok=TimeLockSetup(Rows[row],lock);
      if(!ok || lock.side!=side)
      {s.reason+=" | "+lock.reason;s.state=lock.state;return false;}
   }
   s.side=side;
   if(!primary)return true;
   // ---- v2.20 quality filters on the actionable evaluation ----
   s.event=fr.event;
   BreakCheck brk;BreakoutCheck(sym,fr.now.fast[side==1 ? 0:1],side,brk);
   if(InpOneTradePerSide && HasOpenTrade(sym,side))
   {SetupBlock(s,side,"Already in a "+(side==1 ? "BUY":"SELL")+" trade","one trade per pair per direction | "+counts);return false;}
   string bar_word=(on_live ? "live/mixed ":"closed ");
   if(fr.late)
   {SetupBlock(s,side,"Late, missed",IntegerToString(N)+"+ timeframes reached more than "+IntegerToString(InpMaxSetupAgeBars)+" "+TFName(FastTF)+" bars ago | "+counts);return false;}
   double ext=0,spread=0,risk=0;string why="";
   if(!FreshPlan(sym,fr,s,ext,spread,risk,why)){SetupBlock(s,side,why,counts);return false;}
   string plan=PlanText(sym,s);
   if(!InSession(why)){SetupBlock(s,side,"Out of session",why+" | "+plan);return false;}
   // Anti-spike filters and trading days (same order as the replay tester: DAY, BREAK DIST, HOLD, BODY).
   if(!DayOk(why)){SetupBlock(s,side,"Day filter",why+" | "+plan);return false;}
   if(G_BreakDistOn && !brk.dist_ok)
   {SetupBlock(s,side,"Break too small","breakout candle closed "+DoubleToString(brk.dist_atr,2)+" ATR beyond the box, need "+DoubleToString(InpBreakMinATR,2)+" | "+plan);return false;}
   if(G_BreakHoldOn && !brk.hold_ok)
   {SetupBlock(s,side,"No hold yet","waiting for a second "+TFName(FastTF)+" close outside the box | "+plan);return false;}
   if(G_BreakBodyOn && !brk.body_ok)
   {SetupBlock(s,side,"Weak candle","body "+DoubleToString(brk.body_pct,0)+"% (need "+DoubleToString(InpBreakBodyPct,0)+"%), close "+DoubleToString(brk.outer_pct,0)+"% from the extreme (max "+DoubleToString(InpBreakOuterPct,0)+"%) | "+plan);return false;}
   double point=SymbolInfoDouble(sym,SYMBOL_POINT);
   if(InpMaxSpreadPoints>0 && point>0 && spread/point>InpMaxSpreadPoints)
   {SetupBlock(s,side,"Spread too wide",DoubleToString(spread/point,0)+" points > "+IntegerToString(InpMaxSpreadPoints)+" | "+plan);return false;}
   if(InpMaxSpreadRiskPct>0 && spread>InpMaxSpreadRiskPct/100.0*risk)
   {SetupBlock(s,side,"Spread too wide",DoubleToString(100.0*spread/risk,0)+"% of stop > "+DoubleToString(InpMaxSpreadRiskPct,0)+"% | "+plan);return false;}
   if(G_MaxExtensionATR>0 && ext>G_MaxExtensionATR)
   {SetupBlock(s,side,"Extended "+DoubleToString(ext,1)+" ATR","price is past the box edge by more than "+DoubleToString(G_MaxExtensionATR,1)+" ATR; wait for a pullback | "+plan);return false;}
   // ---- v2.50 Matrix improvements (v2.51: all on by default; the options bar switches them) ----
   double qscore=0,qd=0,qsp=0,qv=0;bool qok=MatrixQuality(sym,fr,qscore,qd,qsp,qv);
   RowScore[row]=(qok ? qscore:-1e9);RowScoreBar[row]=iTime(sym,FastTF,0);
   string qtext=(qok ? "quality "+DoubleToString(qscore,2)+" (past box "+DoubleToString(qd,2)+" ATR, 1h move "+DoubleToString(qsp,2)+" ATR, volume x"+DoubleToString(qv,2)+")":"quality n/a");
   if(G_MinHeld>1 && fr.age<G_MinHeld-1)
   {SetupBlock(s,side,"Not held yet","Matrix side shown for "+IntegerToString(fr.age+1)+" of "+IntegerToString(G_MinHeld)+" "+TFName(FastTF)+" bars | "+plan);return false;}
   if(G_Quality)
   {
      if(!qok){s.state=SETUP_DATA;s.reason="Quality data loading | "+plan;return false;}
      if(qscore<InpQualityMin){SetupBlock(s,side,"Weak breakout",qtext+" < "+DoubleToString(InpQualityMin,2)+" | "+plan);return false;}
   }
   if(G_Order!=SLOTORDER_ANY)
   {
      int lead=MatrixLeader(row,fr),fastk=fr.now.fast[side==1 ? 0:1];
      bool fast_led=(lead>=0 && fastk>=0 && PeriodSeconds(SlotTF(lead))<=PeriodSeconds(SlotTF(fastk)));
      if(lead<0 || (G_Order==SLOTORDER_HIGHER_LEADS && fast_led) || (G_Order==SLOTORDER_FAST_LEADS && !fast_led))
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
   if(G_Strongest)
      for(int j=0;j<RowCount;j++)
         if(j!=row && j<64 && RowScoreBar[j]==RowScoreBar[row] && SetupRows[j].state==SETUP_CONFIRMED && RowScore[j]>RowScore[row])
         {SetupBlock(s,side,"Not the strongest","stronger breakout on "+Rows[j].Symbol()+" this "+TFName(FastTF)+" bar | "+plan);return false;}
   s.brief=plan;
   s.reason="Fresh: crossed "+(fr.age==0 ? "on this ":IntegerToString(fr.age)+" bar(s) ago, ")+bar_word+TFName(FastTF)+" bar | "+
            plan+" (BE at "+DoubleToString(InpRRBreakevenR,1)+"R, trail from "+DoubleToString(InpRRTargetR,1)+"R) | ext "+DoubleToString(ext,2)+" ATR | "+qtext+regime_text+map_text+" | "+counts+" |"+tfs;
   return true;
}
struct PullCycle {
   datetime bar;
   int bias,stage,age;
   double trigger,stop;
   SetupReading reading;
};
PullCycle cycles[64];
void AdvancePull(PullCycle &p,int bias,const MqlRates &b,const MqlRates &prior,datetime end,int digits)
{
   SetupStart(p.reading);
   p.reading.side=bias;
   if(!bias || bias!=p.bias || p.stage==3){
      bool lost=p.bias!=0 && bias!=p.bias;
      p.stage=0;p.bias=bias;p.age=0;
      p.reading.reason=lost?"Invalidated: trend changed":(bias?"Armed: wait for M30 pullback":"Wait for H4/H2/H1 trend");
      return;
   }
   if(p.stage==0){
      double depth=InpPullbackDepth*(prior.high-prior.low);
      double level=(bias>0?prior.close-depth:prior.close+depth);
      if(depth>0 && bias*(b.close-level)<=0 && bias*(b.close-b.open)<0){
         p.stage=1;p.age=0;p.trigger=(bias>0?b.high:b.low);p.stop=(bias>0?b.low:b.high);
         p.reading.reason="Pullback active | trigger "+DoubleToString(p.trigger,digits);
      }else p.reading.reason="Armed | need opposing close, depth "+DoubleToString(InpPullbackDepth,2)+" x prior range";
      return;
   }
   p.age++;
   if(p.age>InpPullbackExpiry || bias*(b.close-p.stop)<0){
      p.stage=0;p.reading.reason="Invalidated | "+(p.age>InpPullbackExpiry?"expired":"pullback extreme lost");return;
   }
   if(bias*(b.close-p.trigger)>0){
      p.stage=3;p.reading.state=SETUP_CONFIRMED;p.reading.event=end;
      p.reading.trigger="M30 close "+DoubleToString(b.close,digits);
      p.reading.reason=(bias>0?"Long":"Short")+" trigger confirmed | "+p.reading.trigger;return;
   }
   p.stage=2;p.reading.reason="Wait: M30 close "+(bias>0?"above ":"below ")+DoubleToString(p.trigger,digits);
}
void ReadPull(int row,SetupReading &s)
{
   string sym=Rows[row].Symbol();s.state=SETUP_DATA;s.reason="Data loading or quote stale";
   if(!GoldBug.Fresh(row))return;
   MqlRates b[];ArraySetAsSeries(b,true);
   if(CopyRates(sym,PERIOD_M30,0,3,b)!=3 || !SeriesInfoInteger(sym,PERIOD_M30,SERIES_SYNCHRONIZED))return;
   if(TimeCurrent()-b[0].time>=1800)return;
   if(cycles[row].bar!=b[1].time){
      ENUM_TIMEFRAMES frames[]={PERIOD_H4,PERIOD_H2,PERIOD_H1};int d[3];
      for(int k=0;k<3;k++){
         MqlRates h[1];if(CopyRates(sym,frames[k],1,1,h)!=1 || !SeriesInfoInteger(sym,frames[k],SERIES_SYNCHRONIZED) ||
             h[0].time+PeriodSeconds(frames[k])>b[0].time ||
             b[0].time-iTime(sym,frames[k],0)>=PeriodSeconds(frames[k]))return;
         d[k]=(h[0].close>h[0].open?1:(h[0].close<h[0].open?-1:0));
      }
      int side=(d[0]!=0 && (InpStrictTrend?(d[1]==d[0] && d[2]==d[0]):(d[1]==d[0] || d[2]==d[0])) ? d[0]:0);
      if(cycles[row].bar!=b[2].time || b[1].time-b[2].time!=1800 || b[0].time-b[1].time!=1800){cycles[row].bias=0;cycles[row].stage=0;}
      AdvancePull(cycles[row],side,b[1],b[2],b[0].time,(int)SymbolInfoInteger(sym,SYMBOL_DIGITS));
      cycles[row].bar=b[1].time;
   }
   s=cycles[row].reading;
   if(cycles[row].stage==1 || cycles[row].stage==2){
      if(cycles[row].bias*(b[0].close-cycles[row].trigger)>0){
         s.state=SETUP_PREVIEW;s.reason="Live cross | await M30 close "+DoubleToString(cycles[row].trigger,(int)SymbolInfoInteger(sym,SYMBOL_DIGITS));
      }
   }
}

// v2.30: with InpEntryAtM15Close the GoldBug + XU decision is made once per M15 candle,
// a few seconds after it closes (same as the replay tester), and held until the next close.
datetime LatchBar[64];
void EvaluateSetup(const int row,const datetime now)
{
   bool latch=(InpEntryAtM15Close && InpSetupProfile==PROFILE_BREAKOUT_XU && Rows[row].Error()=="");
   datetime b0=(latch ? iTime(Rows[row].Symbol(),FastTF,0):0);
   if(latch && b0>0 && LatchBar[row]!=0)
   {
      if(LatchBar[row]==b0)return;                                   // already decided for this candle
      if(TimeTradeServer()-b0<InpM15CloseDelaySec)return;           // let every timeframe refresh first
   }
   EvaluateSetupNow(row,now);
   if(latch && b0>0 && SetupRows[row].state!=SETUP_DATA)LatchBar[row]=b0;
}
void EvaluateSetupNow(const int row,const datetime now)
{
   SetupReading confirmed,preview;SetupStart(confirmed);SetupStart(preview);
   if(Rows[row].Error()!=""){confirmed.state=SETUP_DATA;confirmed.reason=Rows[row].Error();SetupRows[row]=confirmed;return;}
   if(InpSetupProfile==PROFILE_M30){ReadPull(row,confirmed);SetupRows[row]=confirmed;return;}
   if(!GoldBug.Fresh(row)){confirmed.state=SETUP_DATA;confirmed.reason="Quote stale or disconnected";SetupRows[row]=confirmed;return;}
   if(ScanSample[row]==0 || TimeLocal()-ScanSample[row]>MathMax(10,InpRefreshSeconds*(RowCount/InpRowsPerTimer+3)))
   {confirmed.state=SETUP_DATA;confirmed.reason="Scanner sample pending or stale";SetupRows[row]=confirmed;return;}
   bool ok=false,live=false;
   if(InpSetupProfile==PROFILE_LOCKS)
   {
      if(Config.live)
      {
         ok=TimeLockSetup(ConfirmedRows[row],confirmed);
         if(!ok)live=TimeLockSetup(Rows[row],preview);
      }
      else ok=TimeLockSetup(Rows[row],confirmed);
   }
   else
   {
      BOPacket packet;
      if(!GoldBug.Get(Rows[row].Symbol(),packet))
      {confirmed.state=SETUP_DATA;confirmed.reason="GoldBug exact-symbol data unavailable";SetupRows[row]=confirmed;return;}
      ok=ProfileSetup(row,packet,true,now,confirmed);
      // Live-bar mode is already intrabar, so it has no separate preview.
      if(!ok && confirmed.state!=SETUP_BLOCKED && !SetupAnyLive())
         live=ProfileSetup(row,packet,false,now,preview);
   }
   if(ok){confirmed.state=SETUP_CONFIRMED;SetupRows[row]=confirmed;}
   else if(live){preview.state=SETUP_PREVIEW;preview.reason+=" | provisional";SetupRows[row]=preview;}
   else SetupRows[row]=confirmed;
}


// ---------------------------------------------------------------------------
// Setup column (v2.11 layout, v2.20 rule): gate checklist, trade plan and setup age.
// Gate values: 1 pass, -1 against, 0 no data / no side yet, 2 not used.
// Gates: 0 GoldBug Matrix, 1 XU M15/H1/H4, 2 Time Locks, 3 dots, 4 meter (Pair Strength
// + currency), 5 CFB.
struct SetupView
{
   int gate[6],count;
   string label[6],tip[6];
   bool has_rr;
   double rr;
   string rr_text,rr_tip;
   color rr_color;
};
SetupView Views[64];
datetime SetupSince[64];
int SetupPrevState[64],SetupPrevSide[64];
long RowTickMsc[64];
datetime RowFullAt[64],LastLayoutAt=0,LastUiResetAt=0;
void ViewReset(SetupView &v)
{
   v.count=0;v.has_rr=false;v.rr=0;v.rr_text="";v.rr_tip="";v.rr_color=clrSilver;
   for(int g=0;g<6;g++){v.gate[g]=2;v.label[g]="";v.tip[g]="";}
}
string SideSign(const int d){return(d>0 ? "+":(d<0 ? "-":"?"));}
int GateVerdict(const int dir,const int side){if(dir==0 || side==0)return 0;return(dir==side ? 1:-1);}
// Combines several frame verdicts: any against = against, any missing = no data.
void GateMerge(int &verdict,const int g){if(g==-1)verdict=-1;else if(g==0 && verdict==1)verdict=0;}
void FillView(const int row,const datetime now)
{
   SetupView v;ViewReset(v);
   if(InpSetupProfile!=PROFILE_BREAKOUT_XU || Rows[row].Symbol()==""){Views[row]=v;return;}
   SetupReading s=SetupRows[row];
   string sym=Rows[row].Symbol();
   bool closed=!SetupAnyLive(); // per-frame choices are applied below
   BOPacket p;bool have=GoldBug.GetRow(row,p);
   int up=0,down=0,missing=0,enabled=0;
   if(have)SetupScoresEx(p,closed,InpCountUniqueTF,InpMinBoxATR,up,down,missing,enabled);
   int side=s.side;
   if(side==0 && up!=down)side=(up>down ? 1:-1);
   int count=(side<0 ? down:up);
   v.label[0]="GB "+IntegerToString(count)+"/"+IntegerToString(enabled);
   v.gate[0]=(!have ? 0:(side!=0 && count>=InpMinUniqueTF ? 1:-1));
   v.tip[0]="GoldBug Matrix: "+IntegerToString(up)+" at +99, "+IntegerToString(down)+" at -99, "+IntegerToString(missing)+
            " missing | needs "+IntegerToString(InpMinUniqueTF)+(InpCountUniqueTF ? " timeframes":" slots")+" on one side";
   {
      int verdict=1;string detail="";
      for(int k=2;k>=0;k--)
      {
         bool xc=!XuLiveForSetup(k);
         int dir=(XuRows[row].Valid(XuIndex[k],xc) ? XuRows[row].Get(XuIndex[k],xc):0);
         GateMerge(verdict,(XuRows[row].Valid(XuIndex[k],xc) ? (dir==0 ? (side==0 ? 0:-1):GateVerdict(dir,side)):0));
         detail+=" "+TFName(XuKey[k])+(xc ? "c":"")+":"+(XuRows[row].Valid(XuIndex[k],xc) ? (dir==0 ? "FLAT":Side(dir)):"DATA");
      }
      v.gate[1]=verdict;v.label[1]="XU";v.tip[1]="XU MA gate:"+detail+" | click to open M15";
   }
   if(G_GateTimeLocks)
   {
      int verdict=1;string detail="";
      for(int g=0;g<GateLockCount;g++)
      {
         int slot=-1;for(int k=0;k<SlotCount;k++)if(Config.tf[k]==GateLockTF[g]){slot=k;break;}
         int dir=(slot>=0 ? Rows[row].Direction(slot):0);
         GateMerge(verdict,GateVerdict(dir,side));
         detail+=" "+TFName(GateLockTF[g])+":"+Side(dir);
      }
      v.gate[2]=verdict;v.label[2]="TL";v.tip[2]="Time Locks must agree:"+detail;
   }
   else if(InpProfileRequireTimeLocks)
   {
      int opp=Rows[row].FullOpportunity();
      v.gate[2]=(!Rows[row].Ready() ? 0:(side!=0 && opp==side ? 1:-1));
      v.label[2]="TL";v.tip[2]="Time Lock sequence: "+ShortStage(Rows[row].Stage())+" | "+Rows[row].StatusReason();
   }
   if(G_GateDots)
   {
      int verdict=1;string detail="";bool dc=!DotsLiveForSetup();
      for(int k=0;k<5;k++)
      {
         bool ok=XuRows[row].DotValid(k,dc);int dir=XuRows[row].Dot(k,dc);
         GateMerge(verdict,(!ok ? 0:(dir==0 ? (side==0 ? 0:-1):GateVerdict(dir,side))));
         detail+=" "+TFName(DotTF[k])+":"+(ok ? (dir==0 ? "FLAT":Side(dir)):"DATA");
      }
      v.gate[3]=verdict;v.label[3]="DOT";v.tip[3]=DotMethodName()+" dots must agree:"+detail;
   }
   if(G_GatePairStrength || G_GateCurrency)
   {
      int f=XuPair(sym);
      v.label[4]="FX";
      if(f<0){v.gate[4]=(InpSkipFxGatesNonFx ? 1:0);v.tip[4]="No meter reading for "+sym+(InpSkipFxGatesNonFx ? " | gate skipped (non-FX)":" | blocked");}
      else if(!FMP_pairs[f].FMP_pair_ok){v.gate[4]=0;v.tip[4]="Meter data loading";}
      else
      {
         int verdict=1;string detail="";
         if(G_GatePairStrength)
         {
            double ps=FMP_pairs[f].FMP_score;
            GateMerge(verdict,(side==0 ? 0:(side*ps>InpPairStrengthMin ? 1:-1)));
            detail+=" Pair Strength "+FMP_Signed(ps)+" (need "+(side>=0 ? "above +":"below -")+DoubleToString(InpPairStrengthMin,0)+")";
         }
         if(G_GateCurrency)
         {
            int b=FMP_CurrencyIndex(StringSubstr(FMP_basket[f],0,3)),q=FMP_CurrencyIndex(StringSubstr(FMP_basket[f],3,3));
            if(b<0 || q<0 || !FMP_strength[b].FMP_valid || !FMP_strength[q].FMP_valid){GateMerge(verdict,0);detail+=" | currency data";}
            else
            {
               double hi=4.5+FMP_CurrencyNeutralHalfWidth,lo=4.5-FMP_CurrencyNeutralHalfWidth;
               double bs=FMP_strength[b].FMP_score,qs=FMP_strength[q].FMP_score;
               bool okc=(side==1 ? (bs>hi && !(qs>hi)):(bs<lo && !(qs<lo)));
               GateMerge(verdict,(side==0 ? 0:(okc ? 1:-1)));
               detail+=" | "+FMP_strength[b].FMP_name+" "+DoubleToString(bs,1)+" / "+FMP_strength[q].FMP_name+" "+DoubleToString(qs,1);
            }
         }
         v.gate[4]=verdict;v.tip[4]="Meter:"+detail;
      }
   }
   if(InpRequireCFBAgreement)
   {
      int verdict=1;string detail="";
      for(int k=0;k<3;k++)
      {
         if(GateTF[k]==PERIOD_CURRENT)continue;
         int dir=GateDirection(row,k,CfbClosedFor(k),now);
         detail+=" "+TFName(GateTF[k])+":"+Side(dir);
         GateMerge(verdict,GateVerdict(dir,side));
      }
      v.gate[5]=verdict;v.label[5]="CFB";v.tip[5]="CFB gate:"+detail;
   }
   for(int g=0;g<6;g++)if(v.gate[g]!=2)v.count++;
   // Trade plan cell. When the setup has a plan (Ready or Blocked) it shows that plan.
   // Otherwise it previews the same stop rule. Colour = ROOM check (GUESS): the
   // fastest Matrix box at +/-99 projected one box height past its edge; green if
   // that leaves room for the trail-start R, amber if only for breakeven, red if less.
   if(side!=0 && have)
   {
      int pick=-1,best=INT_MAX;
      for(int k=0;k<5;k++)
      {
         if(!p.enabled[k] || !p.valid[k])continue;
         int sec=PeriodSeconds((ENUM_TIMEFRAMES)p.tf[k]);
         if(p.pct[k]*side>=99.0 && sec<best){best=sec;pick=k;}
      }
      BoxState b;MqlTick t;
      if(pick>=0 && GoldBug.Box(row,pick,false,b) && SymbolInfoTick(sym,t) && t.bid>0 && t.ask>0)
      {
         double entry=(side>0 ? t.ask:t.bid),stop=0;bool stop_ok=true;
         string stop_how;
         if(s.entry>0 && s.side==side){entry=s.entry;stop=s.stop;stop_how="setup plan";}
         else if(InpRRStop==RR_STOP_CANDLES){stop_ok=SwingStop(sym,side,InpRRStopBars,stop);stop_how="last "+IntegerToString(InpRRStopBars)+" "+TFName(InpRRStopTF)+" candles";}
         else if(InpRRStop==RR_STOP_BOX_EDGE){stop=(side>0 ? b.bottom:b.top);stop_how="box edge";}
         else {stop=(b.top+b.bottom)*0.5;stop_how="box middle";}
         double height=b.top-b.bottom,edge=(side>0 ? b.top:b.bottom);
         double target=edge+side*height*InpRRTargetBoxes;
         double risk=side*(entry-stop),reward=side*(target-entry);
         PipSummary pp;Pips.Get(row,pp);
         double unit=(pp.unit>0 ? pp.unit:SymbolInfoDouble(sym,SYMBOL_POINT));if(unit<=0)unit=1.0;
         string u=(StringFind(pp.units,"pip")==0 ? "p":"pt");
         int digits=(int)SymbolInfoInteger(sym,SYMBOL_DIGITS);
         double be=entry+side*InpRRBreakevenR*risk,goal=entry+side*InpRRTargetR*risk,trail=0;
         SwingStop(sym,side,InpTrailBars,trail);
         v.has_rr=true;
         if(!stop_ok || risk<=0){v.rr_text="SL --";v.rr_color=clrGray;}
         else
         {
            v.rr=reward/risk;
            v.rr_text=(reward<=0 ? "LATE":"SL "+DoubleToString(risk/unit,0)+u);
            v.rr_color=(reward<=0 ? clrTomato:(v.rr>=InpRRTargetR ? clrMediumSeaGreen:(v.rr>=InpRRBreakevenR ? clrGold:clrTomato)));
         }
         v.rr_tip="Trade plan (guide only) | entry "+DoubleToString(entry,digits)+" | stop "+DoubleToString(stop,digits)+" ("+stop_how+"), "+
                  DoubleToString(risk/unit,1)+" "+pp.units+" | breakeven at "+DoubleToString(InpRRBreakevenR,1)+"R "+DoubleToString(be,digits)+
                  " | from "+DoubleToString(InpRRTargetR,1)+"R "+DoubleToString(goal,digits)+" trail beyond the current "+TFName(InpRRStopTF)+
                  " candle, now "+DoubleToString(trail,digits)+" | room to measured move ("+TFName((ENUM_TIMEFRAMES)p.tf[pick])+" box) "+
                  DoubleToString(v.rr,1)+"R | spread "+DoubleToString((t.ask-t.bid)/unit,1)+" "+pp.units;
      }
   }
   Views[row]=v;
}
string AgeText(const long seconds)
{
   if(seconds<60)return "now";
   if(seconds<3600)return IntegerToString(seconds/60)+"m";
   if(seconds<86400)return IntegerToString(seconds/3600)+"h";
   return IntegerToString(seconds/86400)+"d";
}
long SetupAge(const int i){if(SetupSince[i]<=0)return 0;long d=(long)(TimeCurrent()-SetupSince[i]);return(d>0 ? d:0);}
bool FreshReady(const int i){return SetupRows[i].state==SETUP_CONFIRMED && SetupAge(i)<(long)InpFreshMinutes*60;}
string BlockCode(const string b)
{
   if(StringFind(b,"Late")==0)return "LATE";
   if(StringFind(b,"Extended")==0)return "EXTENDED";
   if(StringFind(b,"Spread")==0)return "SPREAD";
   if(StringFind(b,"Out of session")==0)return "SESSION";
   if(StringFind(b,"Already in")==0)return "IN TRADE";
   if(StringFind(b,"Day filter")==0)return "DAY";
   if(StringFind(b,"Break too small")==0)return "BREAK";
   if(StringFind(b,"No hold yet")==0)return "HOLD";
   if(StringFind(b,"Weak candle")==0)return "BODY";
   return "BLOCKED";
}
// v2.40 idea 2: what a blocked setup is waiting for, in plain words.
string BlockWords(const SetupReading &s)
{
   string code=BlockCode(s.brief);
   if(code=="HOLD")return "Waiting: 2nd "+TFName(FastTF)+" close outside the box";
   if(code=="BREAK")return "Breakout candle too small (< "+DoubleToString(InpBreakMinATR,1)+" ATR)";
   if(code=="BODY")return "Weak breakout candle (small body)";
   if(code=="EXTENDED")return "Too far from the box, wait for a pullback";
   if(code=="LATE")return "Missed: breakout older than "+IntegerToString(InpMaxSetupAgeBars)+" "+TFName(FastTF)+" bars";
   if(code=="SPREAD")return "Spread too wide right now";
   if(code=="SESSION")return "Outside the session hours";
   if(code=="IN TRADE")return "Already in a trade this direction";
   if(code=="DAY")
   {
      // reason = "Day filter | <why> | plan"
      int a=StringFind(s.reason," | ");if(a<0)return "Outside the trading window";
      string rest=StringSubstr(s.reason,a+3);int b=StringFind(rest," | ");
      return "No trades now: "+(b>=0 ? StringSubstr(rest,0,b):rest);
   }
   return s.brief;
}
string SetupBadge(const int i)
{
   SetupReading setup=SetupRows[i];
   if(InpSetupProfile==PROFILE_M30)
      return(setup.state==SETUP_DATA ? "DATA":(setup.state==SETUP_PREVIEW ? "LIVE CROSS":(setup.state==SETUP_CONFIRMED ?
             (setup.side>0 ? "LONG CONFIRMED":"SHORT CONFIRMED"):(StringFind(setup.reason,"Invalidated")==0 ? "INVALIDATED":
             (cycles[i].stage>0 ? "PULLBACK":"WATCH")))));
   string side=(setup.side==1 ? " BUY":(setup.side==-1 ? " SELL":""));
   if(setup.state==SETUP_CONFIRMED)return "READY"+side+" "+AgeText(SetupAge(i));
   if(setup.state==SETUP_PREVIEW)return "PREVIEW"+side+" "+AgeText(SetupAge(i));
   if(setup.state==SETUP_DATA)return "NO DATA";
   if(setup.state==SETUP_BLOCKED)
   {
      // v2.20: say which filter is stopping the entry.
      string code=BlockCode(setup.brief);
      if(InpUiBlockedWords)return StringSubstr(side,1)+" BLOCKED: "+code;
      return StringSubstr(side,1)+": "+code;
   }
   return "WATCH";
}
// GUESS: a Ready setup older than InpFreshMinutes ranks below a live Preview.
int SetupTier(const int i)
{
   GB_SETUP_STATE st=SetupRows[i].state;
   if(st==SETUP_CONFIRMED)return(FreshReady(i) ? 4:2);
   if(st==SETUP_PREVIEW)return 3;
   return(st==SETUP_WATCH || st==SETUP_BLOCKED ? 1:0);
}
bool RanksAbove(const int a,const int b)
{
   if(InpSortFreshFirst)
   {
      int ta=SetupTier(a),tb=SetupTier(b);
      if(ta!=tb)return ta>tb;
      if(ta>=2 && SetupSince[a]!=SetupSince[b])return SetupSince[a]>SetupSince[b];
      if(InpUiNearFilter && ta<2){int pa=GatesPassed(a),pb=GatesPassed(b);if(pa!=pb)return pa>pb;}
   }
   return InpSortPower && GoldBug.Power(a)>GoldBug.Power(b);
}
color GateFill(const int g)
{
   if(InpUiBoldGates)return(g==1 ? C'0,128,64':(g==-1 ? C'170,32,44':C'45,52,63'));
   return(g==1 ? C'22,78,52':(g==-1 ? C'86,30,36':C'25,32,43'));
}
color GateInk(const int g)
{
   if(InpUiBoldGates)return(g==1 || g==-1 ? clrWhite:clrSilver);
   return(g==1 ? C'170,235,195':(g==-1 ? C'255,170,170':clrGray));
}
string GateText(const int g,const string label)
{
   if(!InpUiBoldGates)return label;
   return (g==1 ? "✓":(g==-1 ? "✗":"?"))+label;
}
// v2.40 idea 5: gates passed / not passed (unused gates ignored).
int GatesPassed(const int i){int n=0;for(int g=0;g<6;g++)if(Views[i].gate[g]==1)n++;return n;}
int GatesMissing(const int i){int n=0;for(int g=0;g<6;g++)if(Views[i].gate[g]==0 || Views[i].gate[g]==-1)n++;return n;}
// True when the symbol has a new tick since the last calculation.
bool RowTicked(const int i)
{
   MqlTick t;string sym=Rows[i].Symbol();
   if(sym=="" || !SymbolInfoTick(sym,t))return false;
   if(t.time_msc==RowTickMsc[i])return false;
   RowTickMsc[i]=t.time_msc;return true;
}

void AddSymbol(string requested,const bool exact=false)
{
   StringTrimLeft(requested);StringTrimRight(requested);if(requested=="")return;
   if(InpExcludeCHF && StringFind(Upper(requested),"CHF")>=0)return;
   if(RowCount>=InpMaxSymbols){Notice="Symbol limit reached; edit list or raise MaxSymbols (64 maximum)";return;}
   string error="",resolved=(exact && Exists(requested) ? requested:Resolve(requested,error));
   for(int i=0;i<RowCount;i++)if((resolved!="" && Rows[i].Symbol()==resolved) || Requested[i]==requested)return;
   if(resolved!="" && !SymbolSelect(resolved,true)){error="Cannot subscribe to symbol";resolved="";}
   Requested[RowCount]=requested;Rows[RowCount].Setup(resolved,error,Config);
   if(Config.live)
   {
      ScanConfig closed=Config;closed.live=false;
      for(int k=0;k<7;k++)closed.slot_live[k]=false;
      ConfirmedRows[RowCount].Setup(resolved,error,closed);
   }
   if(InpSetupProfile==PROFILE_BREAKOUT_XU && InpRequireCFBAgreement)
   {
      CfbConfig gate=Config.cfb;gate.enabled=true;
      for(int k=0;k<3;k++)if(GateTF[k]!=PERIOD_CURRENT)
         GateSeries[RowCount][k].Setup(resolved,GateTF[k],Config.trend,gate,(int)MathMax(Config.seed,1900),Config.cap);
   }
   Pips.AddSymbol(resolved);XuRows[RowCount].Setup();SetupStart(SetupRows[RowCount]);
   SetupRows[RowCount].state=SETUP_DATA;SetupRows[RowCount].reason="Loading histories";
   RowCount++;
}
int SelectedRow(){for(int i=0;i<RowCount;i++)if(Rows[i].Symbol()==_Symbol)return i;return -1;}
// v2.11 redraw cache. Every panel object remembers what was last sent to the
// chart; a call that would change nothing returns before touching the object,
// and ChartRedraw runs only when at least one object really changed.
#define UI_SLOTS 8192
#define UI_RECT 1
#define UI_TEXT 2
#define UI_BUTTON 3
struct UiCell
{
   string key,text,tip;
   int kind,x,y,w,h,font;
   color bg,fg,border;
   bool used,live;
};
UiCell UiCache[UI_SLOTS];
int UiChanges=0;
int UiSlot(const string key)
{
   uint hash=2166136261;int len=StringLen(key);
   for(int j=0;j<len;j++)hash=(hash^StringGetCharacter(key,j))*16777619;
   int at=(int)(hash%UI_SLOTS);
   for(int probe=0;probe<UI_SLOTS;probe++)
   {
      if(!UiCache[at].used || UiCache[at].key==key)return at;
      at=(at+1)%UI_SLOTS;
   }
   return -1;
}
void UiReset(){for(int i=0;i<UI_SLOTS;i++){UiCache[i].used=false;UiCache[i].live=false;UiCache[i].key="";}}
// true when the object already looks exactly like this; otherwise records the new look.
bool UiUnchanged(const string key,const int kind,const string text,const string tip,const int x,const int y,
                 const int w,const int h,const int font,const color bg,const color fg,const color border)
{
   int at=UiSlot(key);
   if(at>=0 && UiCache[at].used && UiCache[at].live && UiCache[at].kind==kind && UiCache[at].text==text &&
      UiCache[at].tip==tip && UiCache[at].x==x && UiCache[at].y==y && UiCache[at].w==w && UiCache[at].h==h &&
      UiCache[at].font==font && UiCache[at].bg==bg && UiCache[at].fg==fg && UiCache[at].border==border)return true;
   if(at>=0)
   {
      UiCache[at].used=true;UiCache[at].live=true;UiCache[at].key=key;UiCache[at].kind=kind;UiCache[at].text=text;
      UiCache[at].tip=tip;UiCache[at].x=x;UiCache[at].y=y;UiCache[at].w=w;UiCache[at].h=h;UiCache[at].font=font;
      UiCache[at].bg=bg;UiCache[at].fg=fg;UiCache[at].border=border;
   }
   UiChanges++;
   return false;
}
void UiDelete(const string key)
{
   int at=UiSlot(key);
   if(at>=0 && UiCache[at].used && !UiCache[at].live)return;
   if(ObjectFind(0,Prefix+key)>=0){ObjectDelete(0,Prefix+key);UiChanges++;}
   if(at>=0){UiCache[at].used=true;UiCache[at].live=false;UiCache[at].key=key;}
}
void Rect(const string key,const int x,const int y,const int width,const int height,const color fill,const color border)
{
   if(UiUnchanged(key,UI_RECT,"","",x,y,width,height,0,fill,border,border))return;
   string name=Prefix+key;if(ObjectFind(0,name)<0)
   {ObjectCreate(0,name,OBJ_RECTANGLE_LABEL,0,0,0);ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
    ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);}
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,InpPanelX+x);ObjectSetInteger(0,name,OBJPROP_YDISTANCE,InpPanelY+y);
   ObjectSetInteger(0,name,OBJPROP_XSIZE,width);ObjectSetInteger(0,name,OBJPROP_YSIZE,height);
   ObjectSetInteger(0,name,OBJPROP_BGCOLOR,fill);ObjectSetInteger(0,name,OBJPROP_COLOR,border);
   ObjectSetInteger(0,name,OBJPROP_BACK,false);ObjectSetInteger(0,name,OBJPROP_ZORDER,0);
}
void Text(const string key,const string text,const int x,const int y,const color shade,const int size=0)
{
   int font=(size>0 ? size:UiFont);
   if(UiUnchanged(key,UI_TEXT,text,"",x,y,0,0,font,shade,shade,shade))return;
   string name=Prefix+key;if(ObjectFind(0,name)<0)
   {ObjectCreate(0,name,OBJ_LABEL,0,0,0);ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
    ObjectSetInteger(0,name,OBJPROP_ANCHOR,ANCHOR_LEFT_UPPER);ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
    ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);ObjectSetString(0,name,OBJPROP_FONT,"Consolas");}
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,InpPanelX+x);ObjectSetInteger(0,name,OBJPROP_YDISTANCE,InpPanelY+y);
   ObjectSetInteger(0,name,OBJPROP_COLOR,shade);ObjectSetInteger(0,name,OBJPROP_FONTSIZE,font);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,1);ObjectSetString(0,name,OBJPROP_TEXT,(text==""?" ":text));
}
// v2.40: symbol font for arrow / check-mark cells, Consolas for the rest.
string UiFontNameFor(const string key)
{
   if(StringFind(key,"_XU_")>=0)return InpDotFont;
   if(InpUiBoldGates && StringFind(key,"_G_")>=0)return InpDotFont;
   if(InpUiSlimLocks && StringFind(key,"_TF_")>=0)return InpDotFont;
   return "Consolas";
}
int UiFontSizeFor(const string key)
{
   if(StringFind(key,"OPT_")==0)return (int)MathMax(7,UiFont-2);
   if(StringFind(key,"_XU_")>=0)return InpDotSize;
   if(InpUiSlimLocks && StringFind(key,"_TF_")>=0)return (int)MathMax(7,UiFont-1);
   return UiFont;
}
void Button(const string key,const string text,const int x,const int y,const int width,const int height,
            const color fill,const color shade,const string tip="",const color border=clrDimGray)
{
   int font=UiFontSizeFor(key);
   if(UiUnchanged(key,UI_BUTTON,text,tip,x,y,width,height,font,fill,shade,border))return;
   string name=Prefix+key;if(ObjectFind(0,name)<0)
   {ObjectCreate(0,name,OBJ_BUTTON,0,0,0);ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
    ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
    ObjectSetString(0,name,OBJPROP_FONT,UiFontNameFor(key));}
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,InpPanelX+x);ObjectSetInteger(0,name,OBJPROP_YDISTANCE,InpPanelY+y);
   ObjectSetInteger(0,name,OBJPROP_XSIZE,width);ObjectSetInteger(0,name,OBJPROP_YSIZE,height);
   ObjectSetInteger(0,name,OBJPROP_BGCOLOR,fill);ObjectSetInteger(0,name,OBJPROP_COLOR,shade);
   ObjectSetInteger(0,name,OBJPROP_BORDER_COLOR,border);ObjectSetInteger(0,name,OBJPROP_FONTSIZE,font);
   ObjectSetInteger(0,name,OBJPROP_STATE,false);ObjectSetInteger(0,name,OBJPROP_ZORDER,2);
   ObjectSetString(0,name,OBJPROP_TEXT,text);ObjectSetString(0,name,OBJPROP_TOOLTIP,tip);
}
string CellTooltip(const int row,const int col)
{
   ENUM_TIMEFRAMES parent=Rows[row].ParentTF(col);
   string text=Rows[row].Symbol()+" "+TFName(Config.tf[col])+" | "+Side(Rows[row].Direction(col))+
      " | changed "+(Rows[row].Changed(col)>0 ? TimeToString(Rows[row].Changed(col),TIME_DATE|TIME_MINUTES):"--")+
      " | parent "+(parent==PERIOD_CURRENT ? "none (trend only)":TFName(parent))+
      " | local "+ShortStage(Rows[row].LocalStage(col));
   if(Rows[row].LocalSignalTime(col)>0)text+=" | last PB "+(Rows[row].LocalSignalSide(col)==1 ? "BUY ":"SELL ")+
      TimeToString(Rows[row].LocalSignalTime(col),TIME_DATE|TIME_MINUTES);
   return text+" | "+(Config.slot_live[col] ? "LIVE provisional":"CLOSED")+" | click to open symbol/timeframe";
}
string SymbolBreakoutTip(const int row)
{
   if(Rows[row].Error()!="")return Rows[row].Error();
   BOPacket p;
   if(!GoldBug.Get(Rows[row].Symbol(),p))return GoldBug.Status()+" | no exact-symbol packet for "+Rows[row].Symbol();
   BO_HIGHLIGHT code=BOClassify(p);string text=Rows[row].Symbol()+" | GoldBug ";
   if(code==BO_FULL_UP)text+="FULL UP: rendered all-enabled Rank 6 row";
   else if(code==BO_FULL_DOWN)text+="FULL DOWN: rendered all-enabled Rank 0 row";
   else if(code==BO_PAIR_UP)text+="two adjacent enabled slots >= +100";
   else if(code==BO_PAIR_DOWN)text+="two adjacent enabled slots <= -100";
   else if(code==BO_CONFLICT)text+="CONFLICT: opposing matches at the same priority";
   else text+="no qualifying symbol-color match";
   text+=" | sampled "+TimeToString(p.updated,TIME_SECONDS)+" | power "+DoubleToString(GoldBug.Power(row),1);
   for(int k=0;k<5;k++)
   {
      if(!p.enabled[k])continue;
      text+=" | S"+IntegerToString(k+1)+" "+TFName((ENUM_TIMEFRAMES)p.tf[k])+"["+IntegerToString(p.lookback[k])+
         "] "+(p.mode[k]==0 ? "LIVE ":"CLOSED ")+(p.valid[k] ? DoubleToString(p.pct[k],16):"unavailable");
   }
   return text;
}
string Signed(const double x)
{return(x>0 ? "+":"")+DoubleToString(x,1);}
string FilterName()
{
   if(ViewFilter==1)return "Ready";
   if(ViewFilter==2)return "Watching";
   if(ViewFilter==3)return "Open trades";
   if(ViewFilter==4)return "Near (1 gate)";
   return "All symbols";
}
void BuildView()
{
   VisibleCount=0;
   for(int pass=0;pass<(InpPinOpenPositions ? 2:1);pass++)
      for(int i=0;i<RowCount;i++)
      {
         PipSummary p;Pips.Get(i,p);
         if(InpPinOpenPositions && ((pass==0)!=(p.count>0)))continue;
         GB_SETUP_STATE state=SetupRows[i].state;
         if(ViewFilter==1 && state!=SETUP_CONFIRMED)continue;
         if(ViewFilter==2 && state!=SETUP_WATCH && state!=SETUP_PREVIEW && state!=SETUP_BLOCKED)continue;
         if(ViewFilter==3 && p.count==0)continue;
         if(ViewFilter==4 && (state==SETUP_CONFIRMED || Views[i].count==0 || GatesPassed(i)==0 || GatesMissing(i)>1))continue;
         int at=VisibleCount++;
         while((InpSortPower || InpSortFreshFirst) && at>0){
            int prev=VisibleRows[at-1];PipSummary prior;Pips.Get(prev,prior);
            if((InpPinOpenPositions && (prior.count>0)!=(p.count>0)) || !RanksAbove(i,prev))break;
            VisibleRows[at]=prev;at--;
         }
         VisibleRows[at]=i;
      }
}
string PositionTip(const PipSummary &p)
{
   return IntegerToString(p.count)+" positions | "+DoubleToString(p.open_lots,2)+" lots | floating "+
          DoubleToString(p.profit,2)+" "+AccountInfoString(ACCOUNT_CURRENCY)+" | No SL "+IntegerToString(p.no_sl)+
          " | "+p.units+" sum "+Signed(p.sum)+(p.valid ? "":" (incomplete: "+IntegerToString(p.count-p.quoted)+" missing quote)");
}
// v2.40 idea 7: per-row trade R, filled by ManageAlerts (volume-weighted, R from the first stop).
double RowRSum[64],RowRLots[64];int RowRStage[64],RowRUnknown[64];
void TradeRReset(){for(int i=0;i<64;i++){RowRSum[i]=0;RowRLots[i]=0;RowRStage[i]=0;RowRUnknown[i]=0;}}
void DrawPipRow(const string key,const int x,const int y,const int w,const int h,const PipSummary &p,const int row=-1)
{
   string a="",b="",tip=PositionTip(p)+" | Row readings are volume-weighted averages.";
   color left=InpPipNeutralColor,right=InpPipNegativeColor;
   if(p.count==0)a="--";
   else if(p.quoted==0)a="No quote";
   else if(InpPipView==PIPS_NET)
   {
      double net=PipNet(p);a=Signed(net)+" "+p.units;
      left=(net>1e-8 ? InpPipPositiveColor:(net<-1e-8 ? InpPipNegativeColor:InpPipNeutralColor));
   }
   else
   {
      a=(p.winners>0 ? Signed(PipPositive(p)):"--");
      b=(p.losers>0 ? Signed(PipNegative(p)):"--");
      left=(p.winners>0 ? InpPipPositiveColor:InpPipNeutralColor);
      if(p.losers==0)right=InpPipNeutralColor;
   }
   if(p.quoted>0 && !p.valid)a+="*";
   if(InpUiTradeR && row>=0 && row<64)
   {
      UiDelete(key+"NOSL");
      color edge=(p.no_sl>0 ? clrRed:clrDimGray);
      int rw=(p.count>0 ? 64:0),room=w-rw;
      int half2=(b=="" ? room:room/2);
      Button(key+"PIPS",a,x,y,half2-2,h,RowBase,left,tip,edge);
      if(b!="")Button(key+"PIPSNEG",b,x+half2,y,half2-2,h,RowBase,right,tip,edge);
      else UiDelete(key+"PIPSNEG");
      if(p.count==0){UiDelete(key+"TR");return;}
      string rt="--";color rc=clrGray;
      string rtip="Current R (volume-weighted, R = distance to the first stop seen) | BE at "+DoubleToString(InpRRBreakevenR,1)+
                  "R, trail from "+DoubleToString(InpRRTargetR,1)+"R";
      if(RowRLots[row]>0)
      {
         double r=RowRSum[row]/RowRLots[row];
         rt=(r>=0 ? "+":"")+DoubleToString(r,1)+"R";
         rc=(r<0 ? clrTomato:(r>=InpRRTargetR ? clrLimeGreen:(r>=InpRRBreakevenR ? clrGold:clrSilver)));
         if(RowRStage[row]==3){rt+=" TRL";rtip+=" | 2R reached: trail beyond the current "+TFName(InpRRStopTF)+" candle";}
         else if(RowRStage[row]==2){rt+=" BE?";rtip+=" | "+DoubleToString(InpRRBreakevenR,1)+"R reached: move the stop to breakeven";}
         else if(RowRStage[row]==1){rt+=" BE";rtip+=" | stop already at or past breakeven";}
      }
      else if(p.no_sl>0){rt="NO SL";rc=clrOrange;}
      if(p.no_sl>0)rtip+=" | "+IntegerToString(p.no_sl)+" position(s) without a stop";
      if(RowRUnknown[row]>0 && RowRLots[row]>0)rtip+=" | "+IntegerToString(RowRUnknown[row])+" position(s) left out (no stop seen)";
      Button(key+"TR",rt,x+w-rw,y,rw-2,h,RowBase,rc,rtip,edge);
      return;
   }
   UiDelete(key+"TR");
   int half=(b=="" ? w-53:(w-53)/2);
   Button(key+"PIPS",a,x,y,half-2,h,RowBase,left,tip);
   if(b!="")Button(key+"PIPSNEG",b,x+half,y,half-2,h,RowBase,right,tip);
   else UiDelete(key+"PIPSNEG");
   if(p.no_sl>0)Button(key+"NOSL","No SL",x+w-51,y,48,h,C'69,38,23',clrOrange,tip);
   else UiDelete(key+"NOSL");
}
string XuDetail(const int i)
{
   string s="XU39";
   double op=0,cl=0,hi=0,lo=0;string sym=Rows[i].Symbol();
   if(sym!="" && DailyData(sym,op,cl,hi,lo))
   {
      double prec=PipPrecision(sym);
      s+=" | Bid "+DoubleToString(cl,DisplayDigits(sym))+" | PFO "+DoubleToString(MathAbs((cl-op)*prec),0)+
         (cl>=op ? " up":" down")+" | HiLo "+DoubleToString((hi-lo)*prec,0);
   }
   int f=XuPair(sym);
   if(f>=0 && FMP_pairs[f].FMP_pair_ok)
   {
      int base=FMP_CurrencyIndex(StringSubstr(FMP_basket[f],0,3)),quote=FMP_CurrencyIndex(StringSubstr(FMP_basket[f],3,3));
      s+=" | FMP "+FMP_Signed(FMP_pairs[f].FMP_score)+" | confirm "+Side(FMP_ConfirmDirection(f));
      if(base>=0 && quote>=0)
         s+=" | strength "+(FMP_strength[base].FMP_valid ? DoubleToString(FMP_strength[base].FMP_score,1):"--")+
            "/"+(FMP_strength[quote].FMP_valid ? DoubleToString(FMP_strength[quote].FMP_score,1):"--");
   }
   else s+=" | FMP unavailable";
   return s;
}
string XuDetailDots(const int i)
{
   string s="XU live dots";
   for(int k=0;k<XuDisplayed;k++)s+=" "+TFName(XuTF[k])+":"+Side(XuRows[i].Get(k,false));
   return s+" | all "+Side(XuRows[i].Alignment());
}
string SetupChecklist(const int i,const datetime now)
{
   string s="Locks "+ShortStage(Rows[i].Stage());
   for(int k=0;k<SlotCount;k++)
      s+=" "+TFName(Config.tf[k])+RoleCode(Config.full_rules.role[k])+":"+Side(Rows[i].Direction(k));
   s+=" | "+Rows[i].StatusReason();
   if(InpSetupProfile==PROFILE_M30)return SymbolBreakoutTip(i);
   if(InpSetupProfile==PROFILE_LOCKS)return s;
   BOPacket p;
   if(!GoldBug.Get(Rows[i].Symbol(),p))return s+" | GoldBug packet unavailable";
   int up,down,missing,enabled;SetupScoresEx(p,true,InpCountUniqueTF,InpMinBoxATR,up,down,missing,enabled);
   s="Closed GB TFs +"+IntegerToString(up)+"/-"+IntegerToString(down)+" of "+IntegerToString(enabled)+
     " | missing "+IntegerToString(missing)+" | XU";
   for(int k=2;k>=0;k--)
   {
      bool xc=!XuLiveForSetup(k);
      s+=" "+TFName(XuKey[k])+(xc ? "C:":"L:")+(XuRows[i].Valid(XuIndex[k],xc) ? Side(XuRows[i].Get(XuIndex[k],xc)):"DATA");
   }
   if(InpRequireCFBAgreement)
   {
      s+=" | CFB";
      for(int k=0;k<3;k++)if(GateTF[k]!=PERIOD_CURRENT)
         s+=" "+TFName(GateTF[k])+":"+Side(GateDirection(i,k,CfbClosedFor(k),now));
   }
   if(InpProfileRequireTimeLocks)s+=" | Locks "+ShortStage(Rows[i].Stage());
   return s;
}

void DrawCurrencyStrength(const int x,const int y,const int columns,const int cellWidth)
{
   int order[8];
   for(int i=0;i<8;i++)
   {
      int pos=i;
      double score=FMP_strength[i].FMP_valid ? FMP_strength[i].FMP_score : -1;
      while(pos>0)
      {
         int previous=order[pos-1];
         double prior=FMP_strength[previous].FMP_valid ? FMP_strength[previous].FMP_score : -1;
         if(prior>=score)break;
         order[pos]=previous;
         pos--;
      }
      order[pos]=i;
   }
   Rect("STR_BG",x,y,columns*cellWidth,26+((8+columns-1)/columns)*23,RowBase,clrDimGray);
   Text("STR_HEAD",columns==1?"Currency Strength 0-9":(G_ShowMap ? "Currency Strength 0-9  |  pairs / 7  |  B = net Matrix breakouts":"Currency Strength 0-9  |  FMP pairs used / 7"),x+5,y+2,clrWhite,9);
   for(int n=0;n<8;n++)
   {
      int i=order[n],left=x+(n%columns)*cellWidth+5,top=y+24+(n/columns)*23;
      FMP_CurrencyReading r=FMP_strength[i];
      string key="STR_"+IntegerToString(n);
      color shade=clrSilver;
      if(r.FMP_valid)
         shade=(r.FMP_score>4.5+FMP_CurrencyNeutralHalfWidth ? clrMediumAquamarine :
               (r.FMP_score<4.5-FMP_CurrencyNeutralHalfWidth ? clrLightCoral : clrKhaki));
      Text(key,FMP_currencies[i]+" "+(r.FMP_valid?DoubleToString(r.FMP_score,1):"--")+" "+IntegerToString(r.FMP_count)+"/7"+
           (G_ShowMap ? " B"+(CurMap[i]>0 ? "+":"")+IntegerToString(CurMap[i]):""),left,top,shade,9);
      int width=cellWidth-12;
      Rect(key+"TRACK",left,top+16,width,4,clrDarkSlateGray,clrDarkSlateGray);
      int filled=(r.FMP_valid?(int)MathRound(width*r.FMP_score/9.0):0);
      if(filled>0)Rect(key+"BAR",left,top+16,filled,4,shade,shade);
      else UiDelete(key+"BAR");
   }
}
// v2.40 idea 4: status line. Reads the same weekly window / pause rule as the setup (DayOkAt),
// display only.
string Span(const long sec)
{
   long m=(sec+59)/60;
   if(m<60)return IntegerToString(m)+"m";
   if(m<1440)return IntegerToString(m/60)+"h"+StringFormat("%02d",(int)(m%60))+"m";
   return IntegerToString(m/1440)+"d"+IntegerToString((m%1440)/60)+"h";
}
// Seconds until DayOkAt changes from its current answer (cached once a minute).
long WindowChangeIn(const datetime ny,const bool now_ok)
{
   static datetime cached_min=0;static long cached=-1;static bool cached_ok=false;
   long into=(long)ny%60;
   datetime minute=(datetime)((long)ny-into);
   if(minute==cached_min && cached_ok==now_ok && cached>=0)return(cached>into ? cached-into:0);
   string why;long found=-1;
   for(long step=900;step<=9*86400;step+=900)
      if(DayOkAt((datetime)((long)minute+step),why)!=now_ok)
      {
         for(long m=step-840;m<=step;m+=60)if(DayOkAt((datetime)((long)minute+m),why)!=now_ok){found=m;break;}
         break;
      }
   cached_min=minute;cached_ok=now_ok;cached=found;
   if(found<0)return -1;
   return(found>into ? found-into:0);
}
string StatusLine(color &shade)
{
   datetime ny=NYTime();
   string s="Chicago "+TimeToString(ny-3600,TIME_MINUTES)+" | ";
   if(!InpDayFilter){s+="Trading window filter OFF";shade=clrSilver;}
   else
   {
      string why;bool ok=DayOkAt(ny,why);long left=WindowChangeIn(ny,ok);
      if(ok){s+="WINDOW OPEN"+(left>=0 ? ", closes in "+Span(left):"");shade=clrMediumSeaGreen;}
      else {s+="CLOSED ("+why+")"+(left>=0 ? ", opens in "+Span(left):"");shade=clrOrange;}
   }
   if(InpSetupProfile==PROFILE_BREAKOUT_XU && InpEntryAtM15Close)
   {
      datetime b0=iTime(_Symbol,FastTF,0),srv=TimeTradeServer();
      if(b0>0)
      {
         datetime next=b0+InpM15CloseDelaySec;if(srv>=next)next=b0+PeriodSeconds(FastTF)+InpM15CloseDelaySec;
         long left=(long)(next-srv);if(left<0)left=0;
         s+=" | next "+TFName(FastTF)+" decision in "+StringFormat("%d:%02d",(int)(left/60),(int)(left%60));
      }
   }
   else s+=" | decisions every refresh";
   int ready=0,blocked=0,near=0;
   for(int i=0;i<RowCount;i++)
   {
      if(SetupRows[i].state==SETUP_CONFIRMED)ready++;
      else if(SetupRows[i].state==SETUP_BLOCKED)blocked++;
      if(SetupRows[i].state!=SETUP_CONFIRMED && Views[i].count>0 && GatesPassed(i)>0 && GatesMissing(i)<=1)near++;
   }
   s+=" | "+IntegerToString(ready)+" ready, "+IntegerToString(blocked)+" blocked, "+IntegerToString(near)+" near";
   return s;
}
// ===================== B% CURRENCY STRENGTH METER (v2.51, from BStrength_Meter.mq5 v1.00) =====================
// 28 pairs; pair B% = Matrix box position, currency = average over its 7 pairs (sign flipped as quote).
// Shown next to the FMP Currency Strength, which is unchanged. Display only: it gates nothing.
enum GB_BSM_PLACE { BSM_PLACE_AUTO=0, BSM_PLACE_RIGHT=1, BSM_PLACE_BELOW=2, BSM_PLACE_OFF=3 };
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
// ---- v2.51 options bar: each v2.50 option, its setting, rows it blocks now; click to switch ----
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
// ---- v2.51 option columns: per row, does this pair meet each switched-on option now? ----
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
void Layout(const bool page_changed=false)
{
   long chartwidth=ChartGetInteger(0,CHART_WIDTH_IN_PIXELS,0);
   int available=(int)chartwidth-InpPanelX-8;
   UiChanges=0;
   BuildView();
   int pipwidth=178,xuwidth=(InpShowXU ? 250:0),statewidth=252,optcols=OptColumnsOn(),optw=optcols*OPT_COL_W;
   int symbolwidth=InpSymbolWidth,cellwidth=InpCellWidth;
   bool compact=available<symbolwidth+14+SlotCount*cellwidth+statewidth+optw+xuwidth+pipwidth;
   if(compact)
   {
      symbolwidth=(int)MathMin(InpSymbolWidth,108);statewidth=210;pipwidth=150;
      xuwidth=(InpShowXU ? 215:0);
      cellwidth=(int)MathMax(43,MathMin(57,(available-symbolwidth-14-statewidth-optw-xuwidth-pipwidth)/SlotCount));
   }
   UiFont=(compact ? (int)MathMin(InpFontSize,9):InpFontSize);
   int rowheight=(int)MathMax(InpRowHeight,UiFont*3+10),header=91,footer=(InpShowDetailFooter?195:4);
   int gridWidth=symbolwidth+14+SlotCount*cellwidth+xuwidth+statewidth+optw+pipwidth+8;
   bool sidebar=(available>=gridWidth+174);
   int strengthColumns=(sidebar?1:(gridWidth>=1000?8:4));
   int strengthHeight=(InpShowCurrencyStrength && !sidebar ? 30+23*((8+strengthColumns-1)/strengthColumns):0);
   int optH=(InpShowOptionsBar ? 30:0);
   header+=strengthHeight+optH;
   long chartheight=ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS,0);
   int fit=(int)MathMax(1,(chartheight-InpPanelY-header-footer)/rowheight);
   int newcapacity=(int)MathMin(InpRowsPerPage,fit);
   int pages=(int)MathMax(1,(VisibleCount+newcapacity-1)/newcapacity);
   Page=(int)MathMax(0,MathMin(Page,pages-1));
   int visible=(int)MathMin(newcapacity,VisibleCount-Page*newcapacity);
   string layout_key=IntegerToString(newcapacity)+"/"+IntegerToString((int)compact);
   layout_key+="/"+IntegerToString(visible);
   for(int k=0;k<OPT_N;k++)layout_key+=(OptOn(k) ? "1":"0"); // switching an option rebuilds the columns
   static string prior_layout="";
   if(page_changed || layout_key!=prior_layout){ObjectsDeleteAll(0,Prefix+"ROW_");UiReset();UiChanges++;}
   prior_layout=layout_key;Capacity=newcapacity;
   int cells=symbolwidth+14,xu=cells+SlotCount*cellwidth,state=xu+xuwidth,optx=state+statewidth,last=optx+optw;
   PanelWidth=last+pipwidth+8;int bottom=header+visible*rowheight;
   Rect("BG",0,0,PanelWidth,bottom+footer,Base,clrDimGray);
   bool bsm_on=(InpBSMPlace!=BSM_PLACE_OFF);
   bool bsm_stack=(bsm_on && InpBSMPlace==BSM_PLACE_AUTO && sidebar && InpShowCurrencyStrength);
   if(InpShowCurrencyStrength)
      DrawCurrencyStrength(sidebar?PanelWidth+6:4,sidebar?(bsm_stack ? BSM_H+6:0):58+optH,strengthColumns,sidebar?164:(PanelWidth-8)/strengthColumns);
   if(bsm_stack)DrawBStrength(PanelWidth+6,0);
   else if(bsm_on)
   {
      int rightx=PanelWidth+6+((InpShowCurrencyStrength && sidebar) ? 170:0);
      bool fits=(rightx+BSM_W<=available+8);
      if(InpBSMPlace==BSM_PLACE_RIGHT || (InpBSMPlace==BSM_PLACE_AUTO && fits))DrawBStrength(rightx,0);
      else DrawBStrength(4,bottom+footer+6);
   }
   string method=(InpMethod==DASH_HILO ? "Gann HiLo":(InpMethod==DASH_CFB ? "CFB HiLo":"Supertrend"));
   Text("TITLE","GOLDBUG ULTIMATE 2.51 | "+method,12,7,clrWhite,UiFont+1);
   Button("FILTER",FilterName(),PanelWidth-276,5,112,24,RowBase,clrWhite,(InpUiNearFilter ? "Click to cycle All, Ready, Watching, Open trades, Near (one gate away)":"Click to cycle All, Ready, Watching, Open trades"));
   Button("PREV","<",PanelWidth-156,5,30,24,RowBase,clrWhite,"Previous page");
   Text("PAGE",IntegerToString(Page+1)+"/"+IntegerToString(pages),PanelWidth-116,9,clrSilver);
   Button("NEXT",">",PanelWidth-48,5,30,24,RowBase,clrWhite,"Next page");
   int textlimit=(int)((PanelWidth-24)/(UiFont*0.84));
   if(InpUiStatusBar){color sc=clrSilver;string st=StatusLine(sc);Text("LEGEND",Cut(st,textlimit),12,35,sc);}
   else Text("LEGEND",Cut(ProfileName()+" | S1–S5: Matrix (* near), top: locks | "+StateLabel()+" | C closed, L live | P parent, PB pullback, T trigger",textlimit),12,35,clrSilver);
   Text("SYMBOLHEAD","SYMBOL",12,68+optH+strengthHeight,clrSilver);
   for(int col=0;col<SlotCount;col++)
      Button("HEAD_"+IntegerToString(col),TFName(Config.tf[col])+(Config.slot_live[col] ? " L":" C"),
         cells+col*cellwidth,61+optH+strengthHeight,cellwidth-3,26,RowBase,clrWhite,
         RoleCode(Config.full_rules.role[col])+" | click to change chart timeframe");
   if(InpShowXU)for(int d=0;d<5;d++)Text("XUH"+IntegerToString(d),TFName(DotTF[d]),xu+d*((xuwidth-53)/5),68+optH+strengthHeight,clrSilver);
   Text("STATEHEAD","SETUP / R:R / GATES",state+6,68+optH+strengthHeight,clrSilver);
   {int col=0;for(int k=0;k<OPT_N;k++)if(OptOn(k)){Text("OPTH_"+IntegerToString(k),OptHead(k),optx+col*OPT_COL_W+2,70+optH+strengthHeight,OptColor(k),7);col++;}
    for(int k=0;k<OPT_N;k++)if(!OptOn(k))UiDelete("OPTH_"+IntegerToString(k));}
   Text("LASTHEAD",(InpPipView==PIPS_SPLIT ? "PIPS/PTS + / -":"NET PIPS/PTS"),last+3,68+optH+strengthHeight,clrSilver);
   if(InpShowOptionsBar)DrawOptionsBar(12,58,PanelWidth-20);
   bool bright=(!InpPulseHighlights || (TimeLocal()%2==0));
   int loaded=0;
   for(int i=0;i<RowCount;i++)if(Rows[i].Loaded())loaded++;
   for(int line=0;line<visible;line++)
   {
      int i=VisibleRows[Page*Capacity+line],y=header+line*rowheight;string key="ROW_"+IntegerToString(line)+"_";
      bool selected=Rows[i].Symbol()==_Symbol || i==DetailRow;
      string symbol=(Rows[i].Symbol()!="" ? Rows[i].Symbol():Requested[i]);
      BO_HIGHLIGHT bo=GoldBug.HighlightRow(i);
      color symbolbg=RowBase,symbolfg=(Rows[i].Error()=="" ? clrWhite:clrOrange);
      if(bo==BO_FULL_UP){symbolbg=InpBreakoutFullUpColor;symbolfg=clrBlack;}
      if(bo==BO_FULL_DOWN){symbolbg=InpBreakoutFullDownColor;symbolfg=clrBlack;}
      if(bo==BO_PAIR_UP){symbolbg=InpBreakoutPairUpColor;symbolfg=clrWhite;}
      if(bo==BO_PAIR_DOWN){symbolbg=InpBreakoutPairDownColor;symbolfg=clrWhite;}
      if(bo==BO_CONFLICT){symbolbg=C'48,48,48';symbolfg=clrSilver;}
      int symx=10,symw=symbolwidth;
      if(InpUiEdgeBar)
      {
         // v2.40 idea 1: plain symbol cell, breakout colour as a thin bar on its left edge.
         color edge=(bo==BO_NONE ? RowBase:(bo==BO_CONFLICT ? clrGray:symbolbg));
         Rect(key+"EDGE",10,y,6,rowheight-2,edge,edge);
         symbolbg=RowBase;symbolfg=(Rows[i].Error()=="" ? clrWhite:clrOrange);symx=18;symw=symbolwidth-8;
      }
      string symtag=(bo==BO_CONFLICT ? " !":(bo==BO_FULL_UP ? " FULL+":(bo==BO_FULL_DOWN ? " FULL-":(bo==BO_PAIR_UP ? " 2+":(bo==BO_PAIR_DOWN ? " 2-":"")))));
      // v2.40 fix: the symbol lights up when every entry rule and gate passes
      // (setup READY, not blocked), whatever the edge-bar option says.
      if(InpLightOnReady && SetupRows[i].state==SETUP_CONFIRMED && SetupRows[i].side!=0)
      {
         symbolbg=(SetupRows[i].side==1 ? InpBuyColor:InpSellColor);symbolfg=clrBlack;
         symtag=(SetupRows[i].side==1 ? " BUY":" SELL");
      }
      Button(key+"SYM",symbol+symtag,symx,y,symw,rowheight-2,symbolbg,
             symbolfg,SymbolBreakoutTip(i),(selected ? InpSelectedSymbolBorder:clrDimGray));
      BOPacket bp;bool fresh=GoldBug.GetRow(i,bp);int up=0,dn=0,missing=0,enabled=0;
      if(fresh)SetupScoresEx(bp,false,InpCountUniqueTF,InpMinBoxATR,up,dn,missing,enabled);
      for(int col=0;col<SlotCount;col++)
      {
         int dir=Rows[i].Direction(col),opportunity=Rows[i].Opportunity(col);
         color bg=(dir==1 ? C'24,43,58':(dir==-1 ? C'49,26,47':RowBase));
         color fg=(dir==1 ? C'129,179,208':(dir==-1 ? C'195,130,193':clrGray));
         string text=Side(dir);
         int lockh=rowheight/2-1,boy=y+rowheight/2,boh=rowheight/2-1;
         if(InpUiSlimLocks)
         {
            // v2.40 idea 6: slim arrow strip for the Time Lock, the Matrix cell gets the rest.
            lockh=(int)MathMax(12,rowheight*2/5)-1;boy=y+lockh+1;boh=rowheight-lockh-3;
            text=(dir==1 ? "⬆":(dir==-1 ? "⬇":"—"));
         }
         if(opportunity!=0){text=(InpUiSlimLocks ? (opportunity==1 ? "⬆ *":"⬇ *"):(opportunity==1 ? "BUY*":"SELL*"));if(bright){bg=(opportunity==1 ? InpBuyColor:InpSellColor);fg=clrBlack;}}
         Button(key+"TF_"+IntegerToString(col),text,cells+col*cellwidth,y,cellwidth-3,lockh,bg,fg,CellTooltip(i,col));
         if(col<5 && !SlotEnabled(col))UiDelete(key+"BO_"+IntegerToString(col)); // v2.11: hide unused Matrix slots
         else if(col<5){
            bool ok=fresh && bp.valid[col];double v=(ok ? bp.pct[col]:0);
            bool sized=ok && (InpMinBoxATR<=0 || bp.size[col]>=InpMinBoxATR);
            bool near=sized && ((up>=InpMinUniqueTF && v>=99)||(dn>=InpMinUniqueTF && v<=-99));
            // v2.11: label Matrix cells by their own timeframe. A trailing "c" marks a closed-candle slot.
            string slot=TFName(SlotTF(col))+(SlotSignalShift(col)==0 ? "":"c");
            string label=slot+(near?"*":" ")+(ok?DoubleToString(v,0):(SlotEnabled(col)?"?":"-"));
            color mfill=near?(v>0?clrDarkBlue:clrPurple):RowBase,mink=clrWhite;
            string mtip=SymbolBreakoutTip(i);
            if(InpUiMatrixBars && ok)
            {
               // v2.40 idea 8: strength bar, 4 blocks in half steps, blue up / magenta down.
               int halves=(int)MathRound(MathMin(100.0,MathAbs(v))/12.5);string bar="";
               for(int c=0;c<4;c++)bar+=(halves>=2*c+2 ? "█":(halves==2*c+1 ? "▌":"░"));
               label=slot+" "+bar;
               if(!near)mink=(v>0 ? clrDodgerBlue:(v<0 ? clrMagenta:clrGray));
               mtip=TFName(SlotTF(col))+" Matrix "+DoubleToString(v,0)+(near ? " (counts toward the setup)":"")+" | "+mtip;
            }
            Button(key+"BO_"+IntegerToString(col),label,cells+col*cellwidth,boy,cellwidth-3,boh,mfill,mink,mtip);
         }
      }
      if(InpShowXU)
      {
         int step=(xuwidth-53)/5;
         for(int k=0;k<5;k++){
            int side=XuRows[i].Dot(k,!DotsLiveForSetup()); // dots no longer depend on the Matrix packet
            string name=key+"XU_"+IntegerToString(k);
            Button(name,side>0?"⬆":(side<0?"⬇":"—"),xu+k*step,y,step-2,rowheight-2,RowBase,side>0?clrDodgerBlue:(side<0?clrMagenta:clrGray),TFName(DotTF[k])+" "+DotMethodName()+(DotsLiveForSetup() ? " live":" closed"));

         }
         int f=XuPair(symbol);
         string value="--";color fc=clrSilver;
         if(f>=0 && FMP_pairs[f].FMP_pair_ok)
         {
            double score=FMP_pairs[f].FMP_score;value=FMP_Signed(score);
            fc=(score>FMP_PairNeutralThreshold ? InpBuyColor:(score<-FMP_PairNeutralThreshold ? InpSellColor:clrSilver));
         }
         Button(key+"FMP",value,xu+5*step,y,xuwidth-5*step-4,rowheight-2,RowBase,fc,XuDetail(i));
      }
      // v2.11 Setup column. Top: state badge with age, plus R:R preview.
      // Bottom: one colored cell per gate (green pass, red against, grey no data).
      SetupReading setup=SetupRows[i];SetupView view=Views[i];
      color fill=RowBase,shade=clrSilver;
      if(setup.state==SETUP_CONFIRMED)
      {
         if(FreshReady(i) || InpSetupProfile==PROFILE_M30){fill=(setup.side==1 ? InpBuyColor:InpSellColor);shade=clrBlack;}
         else {fill=(setup.side==1 ? C'24,43,58':C'49,26,47');shade=(setup.side==1 ? InpBuyColor:InpSellColor);}
      }
      else if(setup.state==SETUP_PREVIEW){fill=C'52,45,16';shade=clrGold;}
      else if(setup.state==SETUP_DATA)shade=clrGray;
      if(InpSetupProfile==PROFILE_M30 && cycles[i].stage>0 && setup.state==SETUP_WATCH)fill=clrDarkSlateBlue;
      if(setup.state==SETUP_BLOCKED){fill=C'69,38,23';shade=clrOrange;}
      int half=rowheight/2-1,inner=statewidth-4;
      int badgew=(view.has_rr ? inner*3/5:inner);
      string tip=setup.reason+(view.rr_tip!="" ? " | "+view.rr_tip:"")+" | click for details";
      Button(key+"SETUP",SetupBadge(i),state,y,badgew-(view.has_rr ? 2:0),half,fill,shade,tip);
      if(view.has_rr)Button(key+"RR",view.rr_text,state+badgew,y,inner-badgew,half,RowBase,view.rr_color,view.rr_tip);
      else UiDelete(key+"RR");
      if(InpUiBlockedWords && setup.state==SETUP_BLOCKED)
      {
         // v2.40 idea 2: one plain-words line instead of the gate chips (gates stay in the tooltip).
         string gates="";
         for(int g=0;g<6;g++){UiDelete(key+"G_"+IntegerToString(g));if(view.gate[g]!=2)gates+=" "+view.label[g]+(view.gate[g]==1 ? " ok":(view.gate[g]==-1 ? " against":" no data"))+";";}
         Button(key+"REASON",Cut(BlockWords(setup),(int)MathMax(12,(statewidth-12)/(UiFont*0.85))),state,y+rowheight/2,
                inner,rowheight/2-2,C'69,38,23',clrOrange,setup.reason+" | gates:"+gates+" click for details");
      }
      else if(view.count>0)
      {
         UiDelete(key+"REASON");
         int gw=inner/view.count,n=0;bool marked=false;
         for(int g=0;g<6;g++)
         {
            string gk=key+"G_"+IntegerToString(g);
            if(view.gate[g]==2){UiDelete(gk);continue;}
            // v2.40 idea 3: gold border on the first gate that is not passing.
            color gb=clrDimGray;
            if(InpUiBoldGates && !marked && view.gate[g]!=1){gb=clrGold;marked=true;}
            Button(gk,GateText(view.gate[g],view.label[g]),state+n*gw,y+rowheight/2,gw-2,rowheight/2-2,GateFill(view.gate[g]),GateInk(view.gate[g]),view.tip[g],gb);
            n++;
         }
      }
      else
      {
         for(int g=0;g<6;g++)UiDelete(key+"G_"+IntegerToString(g));
         string brief=setup.reason;
         if(StringFind(brief,"Waiting for a designated pullback")==0)brief="Waiting for pullback";
         if(StringFind(brief,"Waiting for initial full")==0)brief="Waiting for alignment";
         if(StringFind(brief,"Pullback qualified")==0)brief="Waiting for recovery";
         if(setup.state==SETUP_CONFIRMED && InpSetupProfile==PROFILE_LOCKS)brief="Pullback recovered";
         Button(key+"REASON",Cut(brief,(int)MathMax(12,(statewidth-12)/(UiFont*0.85))),state,y+rowheight/2,
                inner,rowheight/2-2,RowBase,clrSilver,setup.reason+" | click for details");
      }
      if(optcols>0)DrawOptCells(key,i,optx,y,rowheight-2);
      PipSummary position;Pips.Get(i,position);
      DrawPipRow(key,last,y,pipwidth,rowheight-2,position,i);
   }
   LastLayoutAt=TimeLocal();
   if(!InpShowDetailFooter){if(UiChanges>0)ChartRedraw(0);return;}
   double total;int positions,missing;Pips.TotalFx(total,positions,missing);
   string total_text="Total Open FX Pips (sum) "+Signed(total)+(missing>0 ? " | INCOMPLETE, "+IntegerToString(missing)+" missing":"");
   color total_color=(total>0 ? InpPipPositiveColor:(total<0 ? InpPipNegativeColor:InpPipNeutralColor));
   Text("TOTAL",total_text,(int)MathMax(12,PanelWidth-15-StringLen(total_text)*(UiFont+1)),bottom+7,total_color);
   string points="";
   for(int k=0;k<RowCount;k++)
   {
      PipSummary p;Pips.Get(k,p);
      if(!p.fx && p.count>0)
         points+=(points=="" ? "Open point sums | ":" | ")+Rows[k].Symbol()+" "+Signed(p.sum)+(p.valid ? "":"*");
   }
   Text("POINTS",Cut(points,textlimit),12,bottom+25,clrSilver);
   ObjectSetString(0,Prefix+"POINTS",OBJPROP_TOOLTIP,points);
   int selected=(DetailRow>=0 ? DetailRow:SelectedRow());
   string info="Select a symbol or a Setup Status cell";
   string pos="",xuinfo="",dots="",check="";
   if(selected>=0)
   {
      PipSummary position;Pips.Get(selected,position);
      info=(Rows[selected].Symbol()=="" ? Requested[selected]:Rows[selected].Symbol())+" | "+
           SetupLabel(SetupRows[selected].state)+" | "+SetupRows[selected].reason;
      pos=PositionTip(position);check=SetupChecklist(selected,TimeCurrent());
      if(InpShowXU){xuinfo=XuDetail(selected);dots=XuDetailDots(selected);}
   }
   Text("DETAIL",Cut(info,textlimit),12,bottom+48,clrWhite);
   ObjectSetString(0,Prefix+"DETAIL",OBJPROP_TOOLTIP,info);
   Text("CHECK",Cut(check,textlimit),12,bottom+67,clrSilver);
   ObjectSetString(0,Prefix+"CHECK",OBJPROP_TOOLTIP,check);
   Text("POSITION",Cut(pos,textlimit),12,bottom+86,clrSilver);
   ObjectSetString(0,Prefix+"POSITION",OBJPROP_TOOLTIP,pos);
   Text("XUDETAIL",Cut(xuinfo,textlimit),12,bottom+105,clrSilver);
   ObjectSetString(0,Prefix+"XUDETAIL",OBJPROP_TOOLTIP,xuinfo);
   Text("XUDOTS",Cut(dots,textlimit),12,bottom+124,clrSilver);
   ObjectSetString(0,Prefix+"XUDOTS",OBJPROP_TOOLTIP,dots);
   Text("LINK",Cut(GoldBug.Status(),textlimit),12,bottom+143,clrSilver);
   ObjectSetString(0,Prefix+"LINK",OBJPROP_TOOLTIP,GoldBug.Status());
   string summary=IntegerToString(VisibleCount)+" shown / "+IntegerToString(RowCount)+" symbols | "+
      IntegerToString(positions)+" FX positions | "+IntegerToString(loaded)+" histories loaded";
   Text("NOTICE",Cut(Notice!="" ? Notice:summary,textlimit),12,bottom+163,clrSilver);
   ChartRedraw(0);
}
void SendSignal(const string message)
{string tagged=StateLabel()+" | "+message;if(InpPopupAlert)Alert(tagged);if(InpPushAlert)SendNotification(tagged);if(InpEmailAlert)SendMail("GB Ultimate Dashboard",tagged);}
void UpdateRow(const int i,const datetime now)
{
   datetime oldfull=Rows[i].FullSignalTime(),oldlocal[7];for(int k=0;k<SlotCount;k++)oldlocal[k]=Rows[i].LocalSignalTime(k);
   if(Rows[i].Symbol()!="")
   {
      if(Config.live)ConfirmedRows[i].Update(now);
      if(InpSetupProfile==PROFILE_BREAKOUT_XU && InpRequireCFBAgreement)
         for(int k=0;k<3;k++)if(GateTF[k]!=PERIOD_CURRENT)GateSync[i][k]=GateSeries[i][k].Refresh(now);
      ScanSample[i]=TimeLocal();
   }
   bool allow=Rows[i].Update(now);if(!allow || MQLInfoInteger(MQL_TESTER))return;
   datetime stamp=Rows[i].FullSignalTime();
   if(InpAlertFullSixLocks && stamp>oldfull && now>=stamp && now-stamp<=InpMaxAlertAgeSeconds && Rows[i].FullOpportunity()!=0)
      SendSignal(Rows[i].Symbol()+" "+IntegerToString(SlotCount)+"/"+IntegerToString(SlotCount)+" "+(Rows[i].FullSignalSide()==1 ? "BUY":"SELL")+" | "+TimeToString(stamp,TIME_DATE|TIME_SECONDS));
   if(InpAlertTimeframeOpportunities)for(int k=0;k<SlotCount;k++)
   {
      stamp=Rows[i].LocalSignalTime(k);
      if(stamp>oldlocal[k] && now>=stamp && now-stamp<=InpMaxAlertAgeSeconds && Rows[i].Opportunity(k)!=0)
         SendSignal(Rows[i].Symbol()+" "+TFName(Config.tf[k])+" local PB "+(Rows[i].LocalSignalSide(k)==1 ? "BUY":"SELL")+
                    " | parent "+TFName(Rows[i].ParentTF(k))+" | "+TimeToString(stamp,TIME_DATE|TIME_SECONDS));
   }
}
void Snapshot()
{
   if(ArraySize(B0)<1)return;int i=SelectedRow();
   B0[0]=0;B1[0]=0;B2[0]=0;B3[0]=0;B4[0]=0;B5[0]=0;B6[0]=0;B7[0]=0;B8[0]=0;B9[0]=0;B10[0]=0;B11[0]=0;
   B12[0]=0;B13[0]=0;B14[0]=0;B15[0]=0;B16[0]=0;B17[0]=0;B18[0]=0;B19[0]=0;B20[0]=SlotCount;B21[0]=0;B22[0]=0;B23[0]=0;B24[0]=0;
   B25[0]=EMPTY_VALUE;B26[0]=EMPTY_VALUE;B27[0]=EMPTY_VALUE;B28[0]=EMPTY_VALUE;B29[0]=EMPTY_VALUE;B30[0]=0;B31[0]=0;B32[0]=0;B33[0]=0;
   int live_mask=0;for(int k=0;k<SlotCount;k++)if(Config.slot_live[k])live_mask|=1<<k;
   B34[0]=(Config.live ? 1:0);B35[0]=SETUP_DATA;B36[0]=0;B37[0]=0;B38[0]=live_mask;B39[0]=InpSetupProfile;
   B40[0]=EMPTY_VALUE;B41[0]=EMPTY_VALUE;B42[0]=EMPTY_VALUE;
   if(i<0)return;
   B35[0]=SetupRows[i].state;B36[0]=SetupRows[i].side;B37[0]=(double)SetupRows[i].event;
   if(SetupRows[i].entry>0){B40[0]=SetupRows[i].entry;B41[0]=SetupRows[i].stop;B42[0]=SetupRows[i].target;}
   B0[0]=Rows[i].Direction(0);B1[0]=Rows[i].Direction(1);B2[0]=Rows[i].Direction(2);
   B3[0]=Rows[i].Direction(3);B4[0]=Rows[i].Direction(4);B5[0]=Rows[i].Direction(5);
   B6[0]=Rows[i].Opportunity(0);B7[0]=Rows[i].Opportunity(1);B8[0]=Rows[i].Opportunity(2);
   B9[0]=Rows[i].Opportunity(3);B10[0]=Rows[i].Opportunity(4);B11[0]=Rows[i].Opportunity(5);
   if(SlotCount==7){B18[0]=Rows[i].Direction(6);B19[0]=Rows[i].Opportunity(6);}
   BOPacket packet;if(GoldBug.Get(Rows[i].Symbol(),packet))
   {
      B21[0]=BOClassify(packet);B22[0]=(double)packet.updated;B23[0]=1;B33[0]=1;
      int enabled=0,valid=0;for(int k=0;k<5;k++){if(packet.enabled[k])enabled|=(1<<k);if(packet.valid[k])valid|=(1<<k);}
      B24[0]=enabled;B30[0]=valid;B31[0]=(packet.full_up ? 1:0)+(packet.full_down ? 2:0);B32[0]=(BOClassify(packet)==BO_CONFLICT ? 1:0);
      B25[0]=(packet.enabled[0] && packet.valid[0] ? packet.pct[0]:EMPTY_VALUE);
      B26[0]=(packet.enabled[1] && packet.valid[1] ? packet.pct[1]:EMPTY_VALUE);
      B27[0]=(packet.enabled[2] && packet.valid[2] ? packet.pct[2]:EMPTY_VALUE);
      B28[0]=(packet.enabled[3] && packet.valid[3] ? packet.pct[3]:EMPTY_VALUE);
      B29[0]=(packet.enabled[4] && packet.valid[4] ? packet.pct[4]:EMPTY_VALUE);
   }
   B12[0]=Rows[i].FullOpportunity();B13[0]=Rows[i].Stage();B14[0]=Rows[i].Bias();
   B15[0]=(double)Rows[i].AsOf();B16[0]=(double)Rows[i].FullSignalTime();B17[0]=(Rows[i].Ready() ? 1:0);
}
//==== gbsys export (inlined from mql5/Include/GBExport.mqh: no separate file needed) ====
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
   FileWriteString(h, "\"indicator\":\"GoldBug Ultimate 2\",\"version\":\"2.51\",");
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
   string cmap = "";
   for(int c = 0; c < 8; c++) cmap += (c > 0 ? "," : "") + GBJsonStr(FMP_currencies[c]) + ":" + IntegerToString(CurMap[c]);
   FileWriteString(h, "\"currency_breakouts\":{" + cmap + "},");
   string opts = "";
   for(int k = 0; k < OPT_N; k++)
      opts += (k > 0 ? "," : "") + "{\"id\":" + IntegerToString(k) + ",\"name\":" + GBJsonStr(OptName(k)) +
              ",\"on\":" + (OptOn(k) ? "true" : "false") + ",\"count\":" + IntegerToString(OptBlocked(k)) +
              ",\"tip\":" + GBJsonStr(OptTip(k)) + "}";
   if(BSMReady)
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
   FileWriteString(h, "\"options\":{\"preset\":" + GBJsonStr(InpMatrixPreset == PRESET_TESTED ? "best tested" : "v2.40 gates") +
                      ",\"items\":[" + opts + "]},");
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
      row += ",\"matrix\":{\"pct\":" + mpct + ",\"color_code\":" + color_code + ",\"conflict\":" + conflict +
             ",\"side\":" + IntegerToString(MatrixSideNow(sym)) +
             ",\"quality\":" + (RowScore[i] > -1e8 ? DoubleToString(RowScore[i], 3) : "null") + "}";
      row += ",\"error\":" + GBJsonStr(Rows[i].Error()) + "}";
      FileWriteString(h, row);
   }
   FileWriteString(h, "]}");
   FileClose(h);
   // Atomic swap so readers never see a half-written file.
   FileMove(tmp, FILE_COMMON, "gbsys\\snapshot.json", FILE_COMMON | FILE_REWRITE);
}
#endif
//==== end gbsys export ====
// v2.20: entry / stop / target lines for the chart symbol while a setup is live or blocked.
void PlanLine(const string key,const double price,const color shade,const string tip)
{
   string name=Prefix+key;
   if(price<=0){ObjectDelete(0,name);return;}
   if(ObjectFind(0,name)<0)
   {ObjectCreate(0,name,OBJ_HLINE,0,0,price);ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
    ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);ObjectSetInteger(0,name,OBJPROP_BACK,true);}
   ObjectSetDouble(0,name,OBJPROP_PRICE,price);ObjectSetInteger(0,name,OBJPROP_COLOR,shade);
   ObjectSetInteger(0,name,OBJPROP_STYLE,(key=="PLAN_E" ? STYLE_SOLID:STYLE_DASH));
   ObjectSetString(0,name,OBJPROP_TOOLTIP,tip);ObjectSetString(0,name,OBJPROP_TEXT,tip);
}
void DrawPlan()
{
   int i=SelectedRow();
   bool show=InpDrawPlanLines && i>=0 && SetupRows[i].entry>0 &&
             (SetupRows[i].state==SETUP_CONFIRMED || SetupRows[i].state==SETUP_BLOCKED);
   string tag=(show ? (SetupRows[i].state==SETUP_BLOCKED ? "Blocked ":"")+(SetupRows[i].side==1 ? "BUY ":"SELL "):"");
   PlanLine("PLAN_E",show ? SetupRows[i].entry:0,clrWhite,tag+"entry");
   PlanLine("PLAN_SL",show ? SetupRows[i].stop:0,clrTomato,tag+"stop");
   double be=(show ? SetupRows[i].entry+(SetupRows[i].target-SetupRows[i].entry)*InpRRBreakevenR/InpRRTargetR:0);
   PlanLine("PLAN_BE",be,clrGold,tag+DoubleToString(InpRRBreakevenR,1)+"R: move stop to breakeven");
   PlanLine("PLAN_TP",show ? SetupRows[i].target:0,clrLimeGreen,tag+DoubleToString(InpRRTargetR,1)+"R: start trailing");
}
// v2.20 trade management alerts. The indicator cannot move stops; it tells you when.
// R = distance from entry to the FIRST stop seen on the position (remembered per ticket).
struct ManagedTicket { ulong ticket; double risk; bool be_sent,trail_sent; double trail; int opp; };
ManagedTicket Managed[256];
int ManagedCount=0;
void ManageAlerts()
{
   // v2.40: with InpUiTradeR the tickets are tracked for the R display even when alerts are off;
   // alerts themselves are sent exactly as in v2.30.
   bool send=(InpAlertManagement && !MQLInfoInteger(MQL_TESTER));
   TradeRReset();OppNow=0;
   if(!send && !InpUiTradeR && !InpShowOptionsBar)return;
   for(int k=PositionsTotal()-1;k>=0;k--)
   {
      ulong ticket=PositionGetTicket(k);if(ticket==0)continue;
      if(InpPipMagic>=0 && PositionGetInteger(POSITION_MAGIC)!=InpPipMagic)continue;
      string sym=PositionGetString(POSITION_SYMBOL);bool listed=false;int rowat=-1;
      for(int i=0;i<RowCount;i++)if(Rows[i].Symbol()==sym){listed=true;rowat=i;break;}
      if(!listed)continue;
      int at=-1;for(int m=0;m<ManagedCount;m++)if(Managed[m].ticket==ticket){at=m;break;}
      if(at<0)
      {
         if(ManagedCount>=256){for(int m=1;m<256;m++)Managed[m-1]=Managed[m];ManagedCount=255;}
         at=ManagedCount++;Managed[at].ticket=ticket;Managed[at].risk=0;Managed[at].be_sent=false;Managed[at].trail_sent=false;Managed[at].trail=0;Managed[at].opp=0;
      }
      bool buy=(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY);
      // v2.50 add-on: one alert each time the Matrix breaks against the open trade.
      {
         int ms=MatrixSideNow(sym),against=(ms==(buy ? -1:1) ? 1:0);OppNow+=against;
         if(send && G_AlertOpp && against==1 && Managed[at].opp==0)
            SendSignal(sym+" #"+IntegerToString((long)ticket)+" | Matrix broke "+(buy ? "DOWN":"UP")+" against this "+(buy ? "buy":"sell")+
                       " | consider closing (in the 6-year test, closing here helped every entry type)");
         Managed[at].opp=against;
      }
      double open=PositionGetDouble(POSITION_PRICE_OPEN),sl=PositionGetDouble(POSITION_SL);
      if(Managed[at].risk<=0 && sl>0 && (buy ? sl<open:sl>open))Managed[at].risk=MathAbs(open-sl);
      if(Managed[at].risk<=0){if(rowat>=0 && rowat<64)RowRUnknown[rowat]++;continue;}
      MqlTick t;if(!SymbolInfoTick(sym,t))continue;
      double r=(buy ? t.bid-open:open-t.ask)/Managed[at].risk;
      int d=(int)SymbolInfoInteger(sym,SYMBOL_DIGITS);
      if(rowat>=0 && rowat<64)
      {
         double lots=PositionGetDouble(POSITION_VOLUME);
         RowRSum[rowat]+=r*lots;RowRLots[rowat]+=lots;
         bool at_be=(sl>0 && (buy ? sl>=open:sl<=open));
         int stage=(r>=InpRRTargetR ? 3:(at_be ? 1:(r>=InpRRBreakevenR ? 2:0)));
         RowRStage[rowat]=(int)MathMax(RowRStage[rowat],stage);
      }
      if(!send)continue;
      if(r>=InpRRBreakevenR && !Managed[at].be_sent)
      {Managed[at].be_sent=true;SendSignal(sym+" #"+IntegerToString((long)ticket)+" at "+DoubleToString(r,1)+"R | move stop to breakeven "+DoubleToString(open,d));}
      if(r>=InpRRTargetR)
      {
         double trail=0;if(!SwingStop(sym,buy ? 1:-1,InpTrailBars,trail))continue;
         bool better=(Managed[at].trail==0 || (buy ? trail>Managed[at].trail:trail<Managed[at].trail));
         bool beats_sl=(sl==0 || (buy ? trail>sl:trail<sl));
         bool in_profit=(buy ? trail>open:trail<open); // Ismae trails only when the stop locks in profit
         if(better && beats_sl && in_profit)
         {
            SendSignal(sym+" #"+IntegerToString((long)ticket)+" at "+DoubleToString(r,1)+"R | "+(Managed[at].trail_sent ? "trail stop to ":"start trailing, stop to ")+
                       DoubleToString(trail,d)+(InpTrailBars==1 ? " (beyond the current "+TFName(InpRRStopTF)+" candle)":" (last "+IntegerToString(InpTrailBars)+" "+TFName(InpRRStopTF)+" candles)"));
            Managed[at].trail_sent=true;Managed[at].trail=trail;
         }
      }
   }
}
void OnTimer()
{
   if(Busy || RowCount<1)return;Busy=true;datetime now=TimeCurrent();
   ulong started=GetTickCount64();
   // v2.11: GoldBug boxes and XU dots are recalculated only for symbols with a
   // new tick (a new bar always arrives with a tick). Incomplete rows retry every
   // cycle, and every row is recalculated at least every InpForceRefreshSeconds.
   bool dirty=false;
   bool need_xu=(InpShowXU || InpSetupProfile==PROFILE_BREAKOUT_XU);
   for(int i=0;i<RowCount;i++)
   {
      if(Rows[i].Symbol()=="")continue;
      bool ticked=RowTicked(i);
      bool force=(!GoldBug.Complete(i) || (need_xu && !XuRows[i].Complete()) || TimeLocal()-RowFullAt[i]>=InpForceRefreshSeconds);
      if(!ticked && !force){GoldBug.Touch(i);continue;}
      GoldBug.Update(i,Rows[i].Symbol());
      if(need_xu)XuRows[i].Refresh(Rows[i].Symbol());
      RowFullAt[i]=TimeLocal();dirty=true;
   }
   if(InpAlertMatrixAlignment)for(int i=0;i<RowCount;i++){
      BOPacket p;if(!GoldBug.Get(Rows[i].Symbol(),p))continue;
      int side=0,used=0;bool agree=true,complete=true;
      for(int k=0;k<5;k++)if(p.enabled[k]){
         if(!p.valid[k]){complete=false;break;}
         int d=(p.pct[k]>=100?1:(p.pct[k]<=-100?-1:0));
         if(d==0 || (used>0 && side!=d))agree=false;
         side=d;used++;
      }
      if(!complete || used==0)continue;
      if(!agree)side=0;
      if(side!=0 && LastAlignment[i]!=9 && LastAlignment[i]!=side && !MQLInfoInteger(MQL_TESTER))
         SendSignal(Rows[i].Symbol()+" | Matrix full alignment "+Side(side));
      LastAlignment[i]=side;
   }
   int selected=SelectedRow();if(selected>=0)UpdateRow(selected,now);
   int done=0,tries=0;while(done<InpRowsPerTimer && tries<RowCount)
   {int at=Cursor%RowCount;Cursor=(Cursor+1)%RowCount;tries++;if(at==selected)continue;UpdateRow(at,now);done++;}
   Pips.Refresh();ManageAlerts();
   if((InpShowXU || InpShowCurrencyStrength || G_GatePairStrength || G_GateCurrency) && (MeterSample==0 || TimeLocal()-MeterSample>=FMP_RefreshSeconds))
   {FMP_Calculate();MeterSample=TimeLocal();dirty=true;}
   MatrixCurrencyMap();
   for(int i=0;i<RowCount;i++)
   {
      EvaluateSetup(i,now);SetupReading state=SetupRows[i];int transition=SetupTransition(AlertRows[i],state);
      if(state.state!=SetupPrevState[i] || state.side!=SetupPrevSide[i])
      {SetupSince[i]=now;SetupPrevState[i]=state.state;SetupPrevSide[i]=state.side;dirty=true;}
      FillView(i,now);
      bool requested=(transition==2 && InpAlertSetupReady) ||
                     (transition==3 && (InpAlertPreviewConfirmed || InpAlertSetupReady));
      // v2.20 re-arm: after an alert, the same side stays silent until the setup has
      // been off for one full InpRearmTF candle. Stops live-bar flicker re-firing.
      bool on_now=(state.state==SETUP_CONFIRMED && state.side==AlertRows[i].last_alert_side);
      if(AlertRows[i].last_alert_side!=0)
      {
         if(on_now)AlertRows[i].off_since=0;
         else if(AlertRows[i].off_since==0)AlertRows[i].off_since=now;
         else if(now-AlertRows[i].off_since>=PeriodSeconds(InpRearmTF)){AlertRows[i].last_alert_side=0;AlertRows[i].off_since=0;}
      }
      if(requested && state.side==AlertRows[i].last_alert_side)requested=false;
      // Live-bar events are stamped at the bar open, so the age check applies to closed mode only.
      bool live_event=(InpSetupProfile==PROFILE_BREAKOUT_XU && SetupAnyLive());
      if(requested && !MQLInfoInteger(MQL_TESTER) &&
         (live_event || state.event==0 || (now>=state.event && now-state.event<=InpMaxAlertAgeSeconds)))
      {
         AlertRows[i].last_alert_side=state.side;AlertRows[i].off_since=0;
         string message=Rows[i].Symbol()+(state.side==1 ? " BUY":" SELL")+" | "+ProfileName()+" | "+
            state.trigger+(transition==3 ? " | Preview confirmed":" | Ready (Confirmed)")+
            (state.entry>0 ? " | "+PlanText(Rows[i].Symbol(),state):"");
         if(InpPopupAlert)Alert(message);
         if(InpPushAlert)SendNotification(message);
         if(InpEmailAlert)SendMail("GB Ultimate Dashboard",message);
      }
   }
   SlowestScanAge=0;for(int i=0;i<RowCount;i++)if(ScanSample[i]>0)SlowestScanAge=MathMax(SlowestScanAge,TimeLocal()-ScanSample[i]);
   // Full repaint every 30 s in case chart objects were removed by hand.
   if(TimeLocal()-LastUiResetAt>=30){UiReset();LastUiResetAt=TimeLocal();dirty=true;}
   static datetime opt_eval_at=0;
   if(OptColumnsOn()>0 && TimeLocal()-opt_eval_at>=2){OptEvaluateAll();opt_eval_at=TimeLocal();dirty=true;}
   if(BSMUpdate())dirty=true;
   DrawPlan();Snapshot();GBExportAll(); // gbsys export
   if(dirty || InpPulseHighlights || InpUiStatusBar || TimeLocal()-LastLayoutAt>=5)Layout(); // v2.40: status countdown ticks each second
   CycleMs=GetTickCount64()-started;Busy=false;
}
void Navigate(const int row,const ENUM_TIMEFRAMES tf)
{
   if(row<0 || row>=RowCount)return;
   if(Rows[row].Error()!=""){Notice=Rows[row].Error()+": "+Requested[row];Layout();return;}
   if(Rows[row].Symbol()==_Symbol && tf==_Period)return;
   if(!ChartSetSymbolPeriod(0,Rows[row].Symbol(),tf)){Notice="Could not queue chart change; error "+IntegerToString(GetLastError());Layout();}
}
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   if(id==CHARTEVENT_CHART_CHANGE){Layout();return;} // v2.11: no full rebuild on every scroll/zoom
   if(id!=CHARTEVENT_OBJECT_CLICK || StringFind(sparam,Prefix)!=0)return;
   ObjectSetInteger(0,sparam,OBJPROP_STATE,false);string key=StringSubstr(sparam,StringLen(Prefix));
   if(StringFind(key,"OPT_")==0 && key!="OPT_HEAD")
   {int k=(int)StringToInteger(StringSubstr(key,4));if(k>=0 && k<OPT_N){OptToggle(k);Layout();}return;}
   if(key=="FILTER"){ViewFilter=(ViewFilter+1)%(InpUiNearFilter ? 5:4);Page=0;Layout(true);return;}
   if(key=="NEXT"){Page++;Layout(true);return;}
   if(key=="PREV"){Page--;Layout(true);return;}
   if(StringFind(key,"HEAD_")==0)
   {int col=(int)StringToInteger(StringSubstr(key,5));if(col>=0 && col<SlotCount)ChartSetSymbolPeriod(0,_Symbol,Config.tf[col]);return;}
   if(StringFind(key,"ROW_")!=0)return;
   string parts[];StringSplit(key,'_',parts);if(ArraySize(parts)<3)return;
   int line=(int)StringToInteger(parts[1]);int index=Page*Capacity+line;if(line<0 || index>=VisibleCount)return;int row=VisibleRows[index];
   if(parts[2]=="TF" && ArraySize(parts)>=4)
   {int col=(int)StringToInteger(parts[3]);if(col>=0 && col<SlotCount){DetailRow=row;Navigate(row,Config.tf[col]);Layout();}return;}
   DetailRow=row;
   if(parts[2]=="BO" && ArraySize(parts)>=4){int k=(int)StringToInteger(parts[3]);if(k>=0 && k<5)Navigate(row,SlotTF(k));}
   if(parts[2]=="SYM"){Navigate(row,_Period);Layout();return;}
   if(parts[2]=="G" && ArraySize(parts)>=4)
   {int g=(int)StringToInteger(parts[3]);if(g==1)Navigate(row,XuKey[0]);}
   if(parts[2]=="XU" && ArraySize(parts)>=4)
   {int k=(int)StringToInteger(parts[3]);if(k>=0 && k<5)Navigate(row,DotTF[k]);}
   Layout();
}
int OnInit()
{
   ApplyPreset();OptLoad();BSMConfigure();ArrayInitialize(OptAdx,-1);ArrayInitialize(OptAdxBar,0);ArrayInitialize(OptCell,0);ArrayInitialize(RowScore,-1e9);ArrayInitialize(RowScoreBar,0);ArrayInitialize(CurMap,0);
   ArrayInitialize(ScanSample,0);for(int i=0;i<64;i++){cycles[i].bar=0;cycles[i].bias=0;cycles[i].stage=0;}
   ArrayInitialize(SetupSince,0);ArrayInitialize(SetupPrevState,-1);ArrayInitialize(SetupPrevSide,0);
   ArrayInitialize(RowTickMsc,0);ArrayInitialize(RowFullAt,0);UiReset();
   for(int i=0;i<64;i++)ViewReset(Views[i]);
   Config.tf[0]=InpTF1;Config.tf[1]=InpTF2;Config.tf[2]=InpTF3;Config.tf[3]=InpTF4;Config.tf[4]=InpTF5;Config.tf[5]=InpTF6;Config.tf[6]=InpTF7;
   SlotCount=(InpSlot7Enabled ? 7:6);Config.full_rules.slots=SlotCount;
   Config.full_rules.role[0]=InpRole1;Config.full_rules.role[1]=InpRole2;Config.full_rules.role[2]=InpRole3;
   Config.full_rules.role[3]=InpRole4;Config.full_rules.role[4]=InpRole5;Config.full_rules.role[5]=InpRole6;Config.full_rules.role[6]=InpRole7;
   int parents=0,pulls=0,triggers=0;
   for(int i=0;i<SlotCount;i++)
   {if(Config.tf[i]==PERIOD_CURRENT)Config.tf[i]=_Period;
    if(Config.full_rules.role[i]==LOCK_PARENT)parents++;if(Config.full_rules.role[i]==LOCK_PULLBACK)pulls++;if(Config.full_rules.role[i]==LOCK_TRIGGER)triggers++;}
   int need=(int)MathMax(MathMax(InpHiLoPeriod,InpSTATRPeriod),MathMax(14,InpStructureLookback));
   if(parents<1 || pulls<1 || triggers<1 || InpHiLoPeriod<1 || InpSTATRPeriod<2 || InpSTMultiplier<=0 ||
      InpWarmupBars<need+2 || InpHistoryBars<InpWarmupBars+MathMax(InpFullExpiryBars,InpLocalExpiryBars)+10 || InpHistoryBars>2000 ||
      InpMaxSymbols<1 || InpMaxSymbols>64 || InpFullExpiryBars<0 || InpLocalExpiryBars<0 ||
      InpStructureLookback<1 || InpStructureATRBuffer<0 || InpLocalHighlightBars<1 || InpLocalHighlightBars>100 ||
      InpFullHighlightBars<1 || InpFullHighlightBars>100 || InpPanelX<0 || InpPanelY<0 ||
      InpFontSize<8 || InpFontSize>16 || InpRowsPerPage<1 || InpRowsPerPage>40 || InpCellWidth<60 || InpSymbolWidth<100 ||
      InpRefreshSeconds<1 || InpRefreshSeconds>60 || InpRowsPerTimer<1 || InpRowsPerTimer>16 || InpMaxAlertAgeSeconds<0 || InpPullbackDepth<=0 || InpPullbackExpiry<1 || InpMaxQuoteAge<1 ||
      InpDotSize<6 || InpRowHeight<24 || InpDotSize>36 || InpRowHeight>120 || !(SlotEnabled(0)||SlotEnabled(1)||SlotEnabled(2)||SlotEnabled(3)||SlotEnabled(4)))
   {Print("Invalid scanner inputs. Check role counts, history/warmup, periods and display limits.");return INIT_PARAMETERS_INCORRECT;}
   if(InpCFBDepth<1 || InpCFBDepth>10 || InpCFBLength<1 || InpCFBNormalLength<1 || InpCFBNormalLength>2000 ||
      InpCFBSmoothLength<1 || InpCFBSmoothLength>1000 || InpCFBShortLimit<1 || InpCFBLongLimit<1 ||
      InpCFBJurikSmoothLength<1 || InpMAPeriod<1 || FMP_RefreshSeconds<1 || FMP_MaxLiveQuoteAgeSeconds<0 ||
      FMP_PairNeutralThreshold<0 || FMP_PairNeutralThreshold>100 || FMP_CurrencyNeutralHalfWidth<0 ||
      FMP_CurrencyNeutralHalfWidth>4.5 || !XuConfigure())
   {Print("Invalid CFB or XU39 calculation inputs.");return INIT_PARAMETERS_INCORRECT;}
   SessionStartMin=ParseHHMM(InpSessionStart);SessionEndMin=ParseHHMM(InpSessionEnd);
   if(InpMinUniqueTF<1 || InpMinUniqueTF>5 || InpMaxSetupAgeBars<0 || InpMaxSetupAgeBars>FRESH_MAX-3 ||
      InpMinBoxATR<0 || G_MaxExtensionATR<0 || InpXuNeutralATR<0 || InpStopBufferATR<0 || InpSwingBufferATR<0 ||
      InpTrailBars<1 || InpTrailBars>50 || InpMaxSpreadRiskPct<0 || InpMaxSpreadPoints<0 ||
      (InpUseSessionFilter && (SessionStartMin<0 || SessionEndMin<0 || SessionStartMin==SessionEndMin)))
   {Print("Invalid v2.20 setup-quality inputs (timeframe count 1-5, age 0-",FRESH_MAX-3,", session HH:MM)." );return INIT_PARAMETERS_INCORRECT;}
   WeekOpenChicagoMin=ParseHHMM(InpWeekOpenChicago);FridayCloseNYMin=ParseHHMM(InpFridayCloseNY);
   if(InpDayFilter && (WeekOpenChicagoMin<0 || FridayCloseNYMin<0)){Print("InpWeekOpenChicago / InpFridayCloseNY must be HH:MM.");return INIT_PARAMETERS_INCORRECT;}
   PauseStartMin=ParseHHMM(InpPauseStartChicago);PauseEndMin=ParseHHMM(InpPauseEndChicago);
   if(InpDayFilter && InpDailyPauseOn && (PauseStartMin<0 || PauseEndMin<0 || PauseStartMin==PauseEndMin)){Print("Daily pause times must be HH:MM and different.");return INIT_PARAMETERS_INCORRECT;}
   if(InpBreakMinATR<0 || InpBreakBodyPct<0 || InpBreakBodyPct>100 || InpBreakOuterPct<0 || InpBreakOuterPct>100 || InpServerMinusNYHours<-24 || InpServerMinusNYHours>24)
   {Print("Invalid anti-spike / trading-day inputs.");return INIT_PARAMETERS_INCORRECT;}
   GateLockCount=0;
   if(G_GateTimeLocks)
   {
      string gl[];int gn=StringSplit(InpGateLockFrames,';',gl);
      for(int g=0;g<gn && GateLockCount<6;g++)
      {
         ENUM_TIMEFRAMES tf=XuParse(gl[g]);bool found=false;
         for(int k=0;k<SlotCount;k++)if(Config.tf[k]==tf)found=true;
         if(tf==PERIOD_CURRENT || !found){Print("Gate Lock frame ",gl[g]," is not a Time Lock slot timeframe.");return INIT_PARAMETERS_INCORRECT;}
         GateLockTF[GateLockCount++]=tf;
      }
   }
   ArrayInitialize(LatchBar,0);
   if(InpM15CloseDelaySec<0 || InpM15CloseDelaySec>600){Print("InpM15CloseDelaySec must be 0-600.");return INIT_PARAMETERS_INCORRECT;}
   if(InpKalmanQ<=0 || InpKalmanBars<50 || InpKalmanBars>5000 || InpDotNeutralATR<0 || InpPairStrengthMin<0 || InpPairStrengthMin>100)
   {Print("Invalid entry gate inputs.");return INIT_PARAMETERS_INCORRECT;}
   FastTF=PERIOD_CURRENT;
   for(int k=0;k<5;k++)if(SlotEnabled(k) && (FastTF==PERIOD_CURRENT || PeriodSeconds(SlotTF(k))<PeriodSeconds(FastTF)))FastTF=SlotTF(k);
   for(int i=0;i<64;i++){FreshRows[i].bar=0;FreshRows[i].depth=0;}
   // Only calculate the XU frames that are drawn or used: the 5 dots, the 3 rule
   // frames, and the whole list only when the footer shows full alignment.
   for(int i=0;i<21;i++)XuNeeded[i]=(InpShowDetailFooter && i<XuDisplayed);
   if(InpSetupProfile==PROFILE_BREAKOUT_XU)for(int k=0;k<3;k++)XuNeeded[XuIndex[k]]=true;
   if(InpShowXU || G_GateDots)for(int k=0;k<5;k++)XuNeeded[DotIndex[k]]=true;
   if(InpRRStopBars<1 || InpRRStopBars>50 || InpFreshMinutes<1 || InpRRTargetBoxes<=0 || InpRRTargetR<=0 || InpRRBreakevenR<=0 || InpForceRefreshSeconds<1)
   {Print("Invalid Setup column inputs.");return INIT_PARAMETERS_INCORRECT;}
   string pip_error;if(!Pips.Setup(InpPipSizeOverrides,InpPipMagic,pip_error))
   {Print(pip_error);return INIT_PARAMETERS_INCORRECT;}
   GateTF[0]=InpCFBConfirmTF1;GateTF[1]=InpCFBConfirmTF2;GateTF[2]=InpCFBConfirmTF3;
   bool cfb_gate=(InpSetupProfile==PROFILE_BREAKOUT_XU && InpRequireCFBAgreement);
   if(cfb_gate && GateTF[0]==PERIOD_CURRENT && GateTF[1]==PERIOD_CURRENT && GateTF[2]==PERIOD_CURRENT)
   {Print("Select at least one CFB confirmation timeframe.");return INIT_PARAMETERS_INCORRECT;}
   LOCK_MODE modes[7];
   modes[0]=InpMode1;modes[1]=InpMode2;modes[2]=InpMode3;modes[3]=InpMode4;modes[4]=InpMode5;modes[5]=InpMode6;modes[6]=InpMode7;
   Config.live=false;
   for(int k=0;k<SlotCount;k++)
   {
      Config.slot_live[k]=(modes[k]==LOCK_LIVE || (modes[k]==LOCK_INHERIT && InpCandleState==GB_LIVE_CANDLE));
      if(Config.slot_live[k])Config.live=true;
   }
   Config.use_cfb=(InpMethod==DASH_CFB);
   Config.cfb.enabled=Config.use_cfb;
   Config.cfb.normal=InpCFBNormalLength;Config.cfb.depth=InpCFBDepth;Config.cfb.smooth=InpCFBSmoothLength;
   Config.cfb.short_limit=InpCFBShortLimit;Config.cfb.long_limit=InpCFBLongLimit;Config.cfb.jurik_length=InpCFBJurikSmoothLength;
   Config.cfb.phase=InpCFBJurikPhase;Config.cfb.smooth_phase=InpCFBJurikSmoothPhase;Config.cfb.source=InpCFBSource;
   FMP_calc_tf=(FMP_CalculationTimeframe==PERIOD_CURRENT ? _Period:FMP_CalculationTimeframe);
   if(InpShowXU || InpShowCurrencyStrength || G_GatePairStrength || G_GateCurrency){FMP_DetectChartPair();FMP_ResolveAll();}
   Config.supertrend=(InpMethod==DASH_SUPERTREND);Config.seed=(Config.cfb.enabled ? (int)MathMax(InpHistoryBars,1900):InpHistoryBars);Config.cap=2400;
   Config.trend.hilo=InpHiLoPeriod;Config.trend.st_period=InpSTATRPeriod;Config.trend.multiplier=InpSTMultiplier;
   Config.trend.risk_period=14;Config.trend.breakout=10;Config.trend.warmup=InpWarmupBars;
   Config.full_rules.rule=InpFullPullbackRule;Config.full_rules.expiry=InpFullExpiryBars;
   Config.full_rules.structure=InpStructureInvalidation;Config.full_rules.wick_break=InpStructureUseWicks;
   Config.local_expiry=InpLocalExpiryBars;Config.structure_lookback=InpStructureLookback;Config.structure_buffer=InpStructureATRBuffer;
   Config.fresh_local=InpLocalHighlightBars;Config.fresh_full=InpFullHighlightBars;
   ArrayInitialize(LastAlignment,9);GoldBug.Reset();
   Prefix="GBSCAN4_"+IntegerToString((long)GetTickCount64())+"_";InferAffixes();
   if(InpUseMarketWatch){int n=SymbolsTotal(true);for(int i=0;i<n;i++)AddSymbol(SymbolName(i,true),true);}
   else {string names[];StringSplit(InpSymbols,',',names);for(int i=0;i<ArraySize(names);i++)AddSymbol(names[i]);}
   if(RowCount==0){Print("No symbols after filters.");return INIT_PARAMETERS_INCORRECT;}
   Pips.Refresh();BuildView();
   SetIndexBuffer(0,B0,INDICATOR_DATA);ArraySetAsSeries(B0,true);
   SetIndexBuffer(1,B1,INDICATOR_DATA);ArraySetAsSeries(B1,true);
   SetIndexBuffer(2,B2,INDICATOR_DATA);ArraySetAsSeries(B2,true);
   SetIndexBuffer(3,B3,INDICATOR_DATA);ArraySetAsSeries(B3,true);
   SetIndexBuffer(4,B4,INDICATOR_DATA);ArraySetAsSeries(B4,true);
   SetIndexBuffer(5,B5,INDICATOR_DATA);ArraySetAsSeries(B5,true);
   SetIndexBuffer(6,B6,INDICATOR_DATA);ArraySetAsSeries(B6,true);
   SetIndexBuffer(7,B7,INDICATOR_DATA);ArraySetAsSeries(B7,true);
   SetIndexBuffer(8,B8,INDICATOR_DATA);ArraySetAsSeries(B8,true);
   SetIndexBuffer(9,B9,INDICATOR_DATA);ArraySetAsSeries(B9,true);
   SetIndexBuffer(10,B10,INDICATOR_DATA);ArraySetAsSeries(B10,true);
   SetIndexBuffer(11,B11,INDICATOR_DATA);ArraySetAsSeries(B11,true);
   SetIndexBuffer(12,B12,INDICATOR_DATA);ArraySetAsSeries(B12,true);
   SetIndexBuffer(13,B13,INDICATOR_DATA);ArraySetAsSeries(B13,true);
   SetIndexBuffer(14,B14,INDICATOR_DATA);ArraySetAsSeries(B14,true);
   SetIndexBuffer(15,B15,INDICATOR_DATA);ArraySetAsSeries(B15,true);
   SetIndexBuffer(16,B16,INDICATOR_DATA);ArraySetAsSeries(B16,true);
   SetIndexBuffer(17,B17,INDICATOR_DATA);ArraySetAsSeries(B17,true);
   SetIndexBuffer(18,B18,INDICATOR_DATA);ArraySetAsSeries(B18,true);
   SetIndexBuffer(19,B19,INDICATOR_DATA);ArraySetAsSeries(B19,true);
   SetIndexBuffer(20,B20,INDICATOR_DATA);ArraySetAsSeries(B20,true);
   SetIndexBuffer(21,B21,INDICATOR_DATA);ArraySetAsSeries(B21,true);
   SetIndexBuffer(22,B22,INDICATOR_DATA);ArraySetAsSeries(B22,true);
   SetIndexBuffer(23,B23,INDICATOR_DATA);ArraySetAsSeries(B23,true);
   SetIndexBuffer(24,B24,INDICATOR_DATA);ArraySetAsSeries(B24,true);
   SetIndexBuffer(25,B25,INDICATOR_DATA);ArraySetAsSeries(B25,true);
   SetIndexBuffer(26,B26,INDICATOR_DATA);ArraySetAsSeries(B26,true);
   SetIndexBuffer(27,B27,INDICATOR_DATA);ArraySetAsSeries(B27,true);
   SetIndexBuffer(28,B28,INDICATOR_DATA);ArraySetAsSeries(B28,true);
   SetIndexBuffer(29,B29,INDICATOR_DATA);ArraySetAsSeries(B29,true);
   SetIndexBuffer(30,B30,INDICATOR_DATA);ArraySetAsSeries(B30,true);
   SetIndexBuffer(31,B31,INDICATOR_DATA);ArraySetAsSeries(B31,true);
   SetIndexBuffer(32,B32,INDICATOR_DATA);ArraySetAsSeries(B32,true);
   SetIndexBuffer(33,B33,INDICATOR_DATA);ArraySetAsSeries(B33,true);
   SetIndexBuffer(34,B34,INDICATOR_DATA);ArraySetAsSeries(B34,true);
   SetIndexBuffer(35,B35,INDICATOR_DATA);ArraySetAsSeries(B35,true);
   SetIndexBuffer(36,B36,INDICATOR_DATA);ArraySetAsSeries(B36,true);
   SetIndexBuffer(37,B37,INDICATOR_DATA);ArraySetAsSeries(B37,true);
   SetIndexBuffer(38,B38,INDICATOR_DATA);ArraySetAsSeries(B38,true);
   SetIndexBuffer(39,B39,INDICATOR_DATA);ArraySetAsSeries(B39,true);
   SetIndexBuffer(40,B40,INDICATOR_DATA);ArraySetAsSeries(B40,true);
   SetIndexBuffer(41,B41,INDICATOR_DATA);ArraySetAsSeries(B41,true);
   SetIndexBuffer(42,B42,INDICATOR_DATA);ArraySetAsSeries(B42,true);
   for(int p=0;p<43;p++){PlotIndexSetInteger(p,PLOT_DRAW_TYPE,DRAW_NONE);PlotIndexSetDouble(p,PLOT_EMPTY_VALUE,EMPTY_VALUE);}
   PlotIndexSetString(0,PLOT_LABEL,"Slot 1 direction");
   PlotIndexSetString(1,PLOT_LABEL,"Slot 2 direction");
   PlotIndexSetString(2,PLOT_LABEL,"Slot 3 direction");
   PlotIndexSetString(3,PLOT_LABEL,"Slot 4 direction");
   PlotIndexSetString(4,PLOT_LABEL,"Slot 5 direction");
   PlotIndexSetString(5,PLOT_LABEL,"Slot 6 direction");
   PlotIndexSetString(6,PLOT_LABEL,"Slot 1 local opportunity");
   PlotIndexSetString(7,PLOT_LABEL,"Slot 2 local opportunity");
   PlotIndexSetString(8,PLOT_LABEL,"Slot 3 local opportunity");
   PlotIndexSetString(9,PLOT_LABEL,"Slot 4 local opportunity");
   PlotIndexSetString(10,PLOT_LABEL,"Slot 5 local opportunity");
   PlotIndexSetString(11,PLOT_LABEL,"Slot 6 local opportunity");
   PlotIndexSetString(12,PLOT_LABEL,"Full Time Lock fresh opportunity");
   PlotIndexSetString(13,PLOT_LABEL,"Full setup stage");
   PlotIndexSetString(14,PLOT_LABEL,"Full setup bias");
   PlotIndexSetString(15,PLOT_LABEL,"Time Lock decision time");
   PlotIndexSetString(16,PLOT_LABEL,"Last Time Lock signal time");
   PlotIndexSetString(17,PLOT_LABEL,"All active Time Locks ready");
   PlotIndexSetString(18,PLOT_LABEL,"Slot 7 direction");
   PlotIndexSetString(19,PLOT_LABEL,"Slot 7 local opportunity");
   PlotIndexSetString(20,PLOT_LABEL,"Active Time Lock count");
   PlotIndexSetString(21,PLOT_LABEL,"GoldBug symbol color code");
   PlotIndexSetString(22,PLOT_LABEL,"GoldBug snapshot local timestamp");
   PlotIndexSetString(23,PLOT_LABEL,"GoldBug exact-symbol packet available");
   PlotIndexSetString(24,PLOT_LABEL,"GoldBug enabled slot mask");
   PlotIndexSetString(25,PLOT_LABEL,"GoldBug raw slot 1 percent");
   PlotIndexSetString(26,PLOT_LABEL,"GoldBug raw slot 2 percent");
   PlotIndexSetString(27,PLOT_LABEL,"GoldBug raw slot 3 percent");
   PlotIndexSetString(28,PLOT_LABEL,"GoldBug raw slot 4 percent");
   PlotIndexSetString(29,PLOT_LABEL,"GoldBug raw slot 5 percent");
   PlotIndexSetString(30,PLOT_LABEL,"GoldBug valid slot mask");
   PlotIndexSetString(31,PLOT_LABEL,"GoldBug rendered full-match flags");
   PlotIndexSetString(32,PLOT_LABEL,"GoldBug conflict");
   PlotIndexSetString(33,PLOT_LABEL,"GoldBug protocol version");
   PlotIndexSetString(34,PLOT_LABEL,"Candle mode: 0 closed, 1 live");
   PlotIndexSetString(35,PLOT_LABEL,"Setup status (0 data, 1 watching, 2 preview, 3 confirmed, 4 blocked)");
   PlotIndexSetString(36,PLOT_LABEL,"Setup side");
   PlotIndexSetString(37,PLOT_LABEL,"Time Lock event timestamp if required");
   PlotIndexSetString(38,PLOT_LABEL,"Live timeframe slot mask");
   PlotIndexSetString(39,PLOT_LABEL,"Setup profile");
   PlotIndexSetString(40,PLOT_LABEL,"Setup entry price");
   PlotIndexSetString(41,PLOT_LABEL,"Setup stop price");
   PlotIndexSetString(42,PLOT_LABEL,"Setup trail-start price (Target R)");
   IndicatorSetString(INDICATOR_SHORTNAME,"GoldBug Ultimate 2.40 "+ProfileName());
   FolderCreate("gbsys",FILE_COMMON); // gbsys export folder
   Capacity=InpRowsPerPage;int selected=SelectedRow();Page=0;
   for(int i=0;i<VisibleCount;i++)if(VisibleRows[i]==selected){Page=i/Capacity;break;}
   Layout(true);if(!EventSetTimer(InpRefreshSeconds)){Print("Unable to create scanner timer.");return INIT_FAILED;}return INIT_SUCCEEDED;
}
void OnDeinit(const int reason){if(reason==REASON_CHARTCHANGE)OptSave();else OptForget();EventKillTimer();for(int i=0;i<RowCount;i++)XuRows[i].Release();if(Prefix!="")ObjectsDeleteAll(0,Prefix);}
int OnCalculate(const int total,const int prev,const datetime &time[],const double &open[],const double &high[],const double &low[],
                const double &close[],const long &tick_volume[],const long &volume[],const int &spread[])
{
   // Snapshot only. Historical chart bars do not represent a scanner backtest.
   if(prev==0){ArrayInitialize(B0,EMPTY_VALUE);ArrayInitialize(B1,EMPTY_VALUE);ArrayInitialize(B2,EMPTY_VALUE);ArrayInitialize(B3,EMPTY_VALUE);ArrayInitialize(B4,EMPTY_VALUE);ArrayInitialize(B5,EMPTY_VALUE);ArrayInitialize(B6,EMPTY_VALUE);ArrayInitialize(B7,EMPTY_VALUE);ArrayInitialize(B8,EMPTY_VALUE);ArrayInitialize(B9,EMPTY_VALUE);ArrayInitialize(B10,EMPTY_VALUE);ArrayInitialize(B11,EMPTY_VALUE);ArrayInitialize(B12,EMPTY_VALUE);ArrayInitialize(B13,EMPTY_VALUE);ArrayInitialize(B14,EMPTY_VALUE);ArrayInitialize(B15,EMPTY_VALUE);ArrayInitialize(B16,EMPTY_VALUE);ArrayInitialize(B17,EMPTY_VALUE);ArrayInitialize(B18,EMPTY_VALUE);ArrayInitialize(B19,EMPTY_VALUE);ArrayInitialize(B20,EMPTY_VALUE);ArrayInitialize(B21,EMPTY_VALUE);ArrayInitialize(B22,EMPTY_VALUE);ArrayInitialize(B23,EMPTY_VALUE);ArrayInitialize(B24,EMPTY_VALUE);ArrayInitialize(B25,EMPTY_VALUE);ArrayInitialize(B26,EMPTY_VALUE);ArrayInitialize(B27,EMPTY_VALUE);ArrayInitialize(B28,EMPTY_VALUE);ArrayInitialize(B29,EMPTY_VALUE);ArrayInitialize(B30,EMPTY_VALUE);ArrayInitialize(B31,EMPTY_VALUE);ArrayInitialize(B32,EMPTY_VALUE);ArrayInitialize(B33,EMPTY_VALUE);ArrayInitialize(B34,EMPTY_VALUE);ArrayInitialize(B35,EMPTY_VALUE);ArrayInitialize(B36,EMPTY_VALUE);ArrayInitialize(B37,EMPTY_VALUE);ArrayInitialize(B38,EMPTY_VALUE);ArrayInitialize(B39,EMPTY_VALUE);ArrayInitialize(B40,EMPTY_VALUE);ArrayInitialize(B41,EMPTY_VALUE);ArrayInitialize(B42,EMPTY_VALUE);}
   Snapshot();return total;
}
