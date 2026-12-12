//+------------------------------------------------------------------+
//| GB_ExportHistory.mq5                                             |
//| Exports M5 history for the GoldBug scanner symbols and the 28    |
//| meter pairs to Common Files\gbsys\history\ for the Matrix        |
//| backtest. Run it once on any chart (drag it from Navigator >     |
//| Scripts). Read-only: it never trades.                            |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

input string InpSymbols="EURUSD,GBPUSD,USDJPY,USDCAD,AUDUSD,NZDUSD,EURGBP,EURJPY,GBPJPY,AUDJPY,NZDJPY,CADJPY,EURAUD,EURCAD,EURNZD,GBPAUD,GBPCAD,GBPNZD,AUDCAD,AUDNZD,NZDCAD,XAUUSD,NAS100,USDCHF,EURCHF,GBPCHF,CHFJPY,NZDCHF,AUDCHF,CADCHF";
input ENUM_TIMEFRAMES InpTF=PERIOD_M5;   // M5 lets the backtest rebuild M15, M30, H1, H2, H4 and D1
input int    InpYearsBack=3;            // Set Tools > Options > Charts > Max bars in chart to Unlimited for more than ~1 year of M5
input string InpPrefix="";              // Broker prefix, if any
input string InpSuffix="";              // Broker suffix, if any (e.g. .a or m)

string Resolve(const string name)
{
   string s=InpPrefix+name+InpSuffix;
   bool custom=false;
   if(SymbolExist(s,custom))return s;
   if(SymbolExist(name,custom))return name;
   for(int i=0;i<SymbolsTotal(false);i++)
   {
      string c=SymbolName(i,false);
      if(StringFind(c,name)==0 && StringLen(c)<=StringLen(name)+4)return c;
   }
   if(name=="NAS100")
   {
      string alt[]={"US100","USTEC","NDX100","NQ100","NAS100.cash","US100.cash","USTECH"};
      for(int k=0;k<ArraySize(alt);k++)if(SymbolExist(alt[k],custom))return alt[k];
   }
   if(name=="XAUUSD")
   {
      string alt[]={"GOLD","XAUUSD.a","GOLDmicro"};
      for(int k=0;k<ArraySize(alt);k++)if(SymbolExist(alt[k],custom))return alt[k];
   }
   return "";
}

int ExportOne(const string name,const string sym,const datetime from,const datetime to,const int fmeta)
{
   SymbolSelect(sym,true);
   MqlRates r[];
   int got=-1;
   for(int tries=0;tries<60 && !IsStopped();tries++)
   {
      got=CopyRates(sym,InpTF,from,to,r);
      if(got>0 && (bool)SeriesInfoInteger(sym,InpTF,SERIES_SYNCHRONIZED))break;
      Sleep(1000);
   }
   if(got<=0){PrintFormat("%s (%s): no history (%d)",name,sym,GetLastError());return 0;}
   int f=FileOpen("gbsys\\history\\"+name+"_"+StringSubstr(EnumToString(InpTF),7)+".csv",FILE_WRITE|FILE_ANSI|FILE_COMMON|FILE_TXT);
   if(f==INVALID_HANDLE){PrintFormat("%s: cannot write file (%d)",name,GetLastError());return 0;}
   int d=(int)SymbolInfoInteger(sym,SYMBOL_DIGITS);
   FileWriteString(f,"time,open,high,low,close,spread\n");
   for(int i=0;i<got;i++)
      FileWriteString(f,IntegerToString((long)r[i].time)+","+DoubleToString(r[i].open,d)+","+DoubleToString(r[i].high,d)+","+
                        DoubleToString(r[i].low,d)+","+DoubleToString(r[i].close,d)+","+IntegerToString(r[i].spread)+"\n");
   FileClose(f);
   FileWriteString(fmeta,name+","+sym+","+IntegerToString(d)+","+DoubleToString(SymbolInfoDouble(sym,SYMBOL_POINT),10)+","+
                   IntegerToString(got)+","+TimeToString(r[0].time)+","+TimeToString(r[got-1].time)+"\n");
   PrintFormat("%s (%s): %d bars %s to %s",name,sym,got,TimeToString(r[0].time),TimeToString(r[got-1].time));
   return got;
}

void OnStart()
{
   datetime to=TimeCurrent(),from=to-(datetime)InpYearsBack*365*86400;
   string names[];int n=StringSplit(InpSymbols,',',names);
   int fmeta=FileOpen("gbsys\\history\\meta.csv",FILE_WRITE|FILE_ANSI|FILE_COMMON|FILE_TXT);
   if(fmeta==INVALID_HANDLE){Print("Cannot write gbsys\\history\\meta.csv");return;}
   FileWriteString(fmeta,"# server_minus_gmt_sec="+IntegerToString((long)(TimeTradeServer()-TimeGMT()))+
                   " maxbars="+IntegerToString(TerminalInfoInteger(TERMINAL_MAXBARS))+"\n");
   FileWriteString(fmeta,"name,symbol,digits,point,bars,first,last\n");
   int done=0;
   for(int i=0;i<n && !IsStopped();i++)
   {
      string name=names[i];StringTrimLeft(name);StringTrimRight(name);
      if(name=="")continue;
      Comment("GB export: ",name," (",i+1,"/",n,")");
      string sym=Resolve(name);
      if(sym==""){PrintFormat("%s: symbol not found at this broker",name);continue;}
      if(ExportOne(name,sym,from,to,fmeta)>0)done++;
   }
   FileClose(fmeta);
   Comment("");
   PrintFormat("GB export finished: %d of %d symbols written to %s\\gbsys\\history",done,n,TerminalInfoString(TERMINAL_COMMONDATA_PATH)+"\\Files");
   Alert("GB export finished: ",done," of ",n," symbols. Files are in Common\\Files\\gbsys\\history");
}
