from PIL import Image, ImageDraw, ImageFont
import random
random.seed(4)
MONO='/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf'
def F(pt): return ImageFont.truetype(MONO, round(pt*96/72*0.92))  # 0.92: Consolas is narrower than DejaVu
def rgb(c): return c
BASE=(18,23,31);CELL=(25,32,43);UP=(24,43,58);DN=(49,26,47);STR=(22,28,38)
HUP=(0,55,110);HDN=(100,0,100);BABY=(137,207,240);MAG=(255,0,255)
RANKC={6:(0,191,255),5:(50,205,50),4:(255,215,0),3:(192,192,192),2:(255,215,0),1:(255,69,0),0:(255,0,0)}
RANKT={6:"BO UP",5:"BREAK UP",4:"TREND UP",3:"RANGE",2:"TREND DN",1:"BREAK DN",0:"BO DN"}
slots=[("D1/6 L"),("H4/12 C"),("H1/16 C"),("H1/8 C"),("M15/16 C")]
def rank(p):
    return 6 if p>=100 else 5 if p>=50 else 4 if p>=20 else 3 if p>-20 else 2 if p>-50 else 1 if p>-100 else 0
rows=[("XAUUSD",[100,100,112,100,104]),("GBPJPY",[-100,-100,-118,-100,-103]),("EURJPY",[100,87,100,100,64]),
("USDJPY",[62,100,100,100,23]),("NAS100",[-55,-71,-100,-100,-12]),("AUDUSD",[30,58,100,41,-8]),
("EURUSD",[12,-26,-74,-100,-44]),("GBPUSD",[44,60,18,-5,-61]),("USDCAD",[-8,-33,-12,20,77]),
("NZDUSD",[-14,6,-22,-9,3]),("SPX500",[71,44,-3,12,-15]),("EURGBP",[2,-4,9,-2,1])]
pad,gap,edge=10,3,4;rankW,symW,cellW,powW,dirW,stgW,assW=26,100,136,66,22,100,104
xRank=pad+edge+gap;xSym=xRank+rankW;xCells=xSym+symW+gap;xPow=xCells+5*cellW;xDir=xPow+powW+10;xStg=xDir+dirW;xAss=xStg+stgW
W=xAss+assW+pad;rh=22;headY,headH=34,20;rowsTop=headY+headH+4;H=rowsTop+len(rows)*rh+22+4
im=Image.new('RGB',(W+40,H+40),(10,12,16));d=ImageDraw.Draw(im);ox,oy=20,20
def R(x,y,w,h,c,b=None): d.rectangle([ox+x,oy+y,ox+x+w-1,oy+y+h-1],fill=c,outline=b or c)
def T(x,y,t,c,pt,anchor='lm'): d.text((ox+x,oy+y),t,fill=c,font=F(pt),anchor=anchor)
R(0,0,W,H,BASE,(45,52,63))
T(pad,8,"GOLDBUG MATRIX",(255,255,255),12,'lt');T(pad+150,11,"v4.38",(110,118,130),9,'lt')
T(W-pad,11,f"{len(rows)} symbols  |  sorted by breakout power",(150,156,168),9,'rt')
R(pad,headY,W-2*pad,headH,CELL);hy=headY+headH//2;hc=(150,156,168)
T(xRank+rankW-8,hy,"#",hc,9,'rm');T(xSym+6,hy,"SYMBOL",hc,9)
for k,s in enumerate(slots): T(xCells+k*cellW+(cellW-gap)//2,hy,s,hc,9,'mm')
T(xPow+powW-8,hy,"POWER",hc,9,'rm');T(xDir+2,hy,"BIAS  STAGE",hc,9);T(xAss+(assW-4)//2,hy,"ASSESS",hc,9,'mm')
for r,(sym,ps) in enumerate(rows):
    y=rowsTop+r*rh;yc=y+rh//2
    allUp=all(p>=99 for p in ps);allDn=all(p<=-99 for p in ps);full=allUp or allDn
    stripe=(UP if allUp else DN) if full else (STR if r%2 else BASE);acc=BABY if allUp else MAG
    R(pad,y,W-2*pad,rh-1,stripe);R(pad,y+1,edge,rh-3,acc if full else stripe);R(xSym+2,y+2,symW-6,rh-5,acc if full else stripe)
    T(xRank+rankW-8,yc,str(r+1),(110,118,130),9,'rm');T(xSym+6,yc,sym,(0,0,0) if full else (255,255,255),10)
    up=sum(p>=99 for p in ps);dn=sum(p<=-99 for p in ps)
    for k,p in enumerate(ps):
        cx=xCells+k*cellW;rk=rank(p);hl=(up>=3 and p>=99) or (dn>=3 and p<=-99)
        fill=(HUP if p>0 else HDN) if hl else UP if rk>=4 else DN if rk<=2 else CELL
        R(cx,y+2,cellW-gap,rh-5,fill)
        T(cx+5,yc,f"{('%+.0f%%'%p):>5} {RANKT[rk]}",(255,255,255) if hl else RANKC[rk],10)
        if k in(1,2) and r in(2,5,7): T(cx+cellW-gap-5,yc,"L"+str(min(6,rk+1)),(150,156,168),9,'rm')
    pw=min(100,sum(abs(p) for p in ps)/5*0.8+ (20 if full else 0))
    pc=(50,205,50) if pw>=80 else (255,215,0) if pw>=55 else (255,165,0) if pw>=30 else (150,156,168)
    T(xPow+powW-8,yc,"STRETCH" if full else f"{pw:.1f}",(255,170,170) if full else pc,10,'rm')
    h4,h1=ps[1],ps[2]
    dirn=1 if full and allUp else -1 if full else (1 if h4>=50 else -1 if h4<=-50 else 0)
    if full: st=4
    elif abs(h1)>=99: st=3 if abs(h4)>=99 and (h4>0)==(h1>0) else 2; dirn=1 if h1>0 else -1
    elif sym in("EURGBP","NZDUSD"): st=1
    else: st=0
    T(xDir+4,yc,"▲" if dirn>0 else "▼" if dirn<0 else "·",(30,144,255) if dirn>0 else (255,0,255) if dirn<0 else (90,96,110),10)
    T(xStg,yc,["RANGE","COMPRESSION","BREAKOUT","EXPANSION","EXHAUSTION"][st],(90,96,110) if st==0 else (176,180,190),9)
    fills={1:(20,45,70),2:(22,78,52),3:(69,38,23),4:(86,30,36)};inks={1:(135,206,250),2:(170,235,195),3:(255,165,0),4:(255,170,170),0:(90,96,110)}
    R(xAss,y+2,assW-4,rh-5,fills.get(st,stripe))
    T(xAss+(assW-4)//2,yc,["skip","WATCH","REVIEW","LATE","DON'T CHASE"][st],inks[st],9,'mm')
T(pad,rowsTop+len(rows)*rh+13,"cells: B% + state  (C closed, L live)   |   bias = S2, stage = S3 box   |   scanner labels, not entries   |   STRETCH = all slots broken: don't chase",(110,118,130),8)
im=im.resize((im.width*2,im.height*2),Image.LANCZOS) if False else im
im.save('/tmp/mock/v438_preview.png');print(W,H)
