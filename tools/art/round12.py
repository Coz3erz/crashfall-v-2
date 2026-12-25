"""Dust devil, haze, ion sparks, crops, soil, facility roof, journal cover, status icons, gauges, menu kit.
Run from the repo root: python3 tools/art/round12.py   (1 image px = 1 art px, except sprites/ui/kit which is saved at 3x)"""
from PIL import Image
import math, random
def C(h, a=255): return (int(h[0:2],16), int(h[2:4],16), int(h[4:6],16), a)
def R(s): return [C(h) for h in s.split()]
OUT = C('0c0e18')
DUST = R('3a1a14 5e2c1e 86442a b0643a d28a52 ecb67c fbdcae')
ACID = R('4a4a18 74701e a39a2a cdc244 ece67c')
STEEL = R('151824 232838 343b50 4b546c 69748c 8f9bb0 c0cad8')
VIO = R('1c1630 2c2348 40336a 57478a 7463a8')
class Cv:
    def __init__(s,w,h): s.w,s.h=w,h; s.im=Image.new('RGBA',(w,h)); s.a=s.im.load()
    def p(s,x,y,c):
        x,y=int(x),int(y)
        if c and 0<=x<s.w and 0<=y<s.h: s.a[x,y]=c
    def g(s,x,y): return s.a[x,y] if 0<=x<s.w and 0<=y<s.h else (0,0,0,0)
    def r(s,x,y,w,h,c):
        for j in range(int(h)):
            for i in range(int(w)): s.p(x+i,y+j,c)
    def line(s,x0,y0,x1,y1,c,t=1):
        n=int(max(abs(x1-x0),abs(y1-y0),1))
        for i in range(n+1): s.r(round(x0+(x1-x0)*i/n),round(y0+(y1-y0)*i/n),t,t,c)
    def ball(s,cx,cy,rx,ry,ramp,bias=0.0):
        n=len(ramp)
        for y in range(int(cy-ry)-1,int(cy+ry)+2):
            for x in range(int(cx-rx)-1,int(cx+rx)+2):
                dx,dy=(x+.5-cx)/rx,(y+.5-cy)/ry
                d=dx*dx+dy*dy
                if d<=1:
                    l=.5-.38*dx-.5*dy-.18*d+bias
                    s.p(x,y,ramp[max(0,min(n-1,int(l*n)))])
    def outline(s,c=OUT):
        q=[(x,y) for y in range(s.h) for x in range(s.w) if s.a[x,y][3]==0 and any(s.g(x+i,y+j)[3]>200 and s.g(x+i,y+j)!=c for i,j in((1,0),(-1,0),(0,1),(0,-1)))]
        for x,y in q: s.a[x,y]=c
    def art(s,x,y,rows,pal):
        for j,row in enumerate(rows):
            for i,ch in enumerate(row):
                if ch in pal: s.p(x+i,y+j,pal[ch])
def sheet(fr,path):
    im=Image.new('RGBA',(sum(f.w for f in fr),fr[0].h)); x=0
    for f in fr: im.paste(f.im,(x,0)); x+=f.w
    im.save(path)
# ------------------------------------------------------------------ dust devil: 8 looping frames, 136 x 176
def devil(k,N=8):
    c=Cv(136,176); T=2*math.pi; ph=k/N; base=164; top=38
    mid=lambda u: 68+math.sin(T*(u*.9-ph))*(2+7*u)+math.sin(T*(u*.45+.1))*5*u
    wid=lambda u: 5+31*u**1.45+1.2*math.sin(T*(u*6-ph))
    def crown(front):
        for j in range(16):
            a=T*(j+2*ph)/16
            if (math.sin(a)>0)!=front: continue
            r=9+(3 if j%2 else 0)+2*math.sin(a)
            c.ball(mid(1)+math.cos(a)*42,30+math.sin(a)*10,r*1.25,r,DUST[1:] if front else DUST[:5],.05 if front else -.08)
    def rocks(front):
        rr=random.Random(5)
        for j in range(20):
            u,a0,s=rr.random()*.95,rr.random(),rr.choice([1,1,2,2,3]); a=T*(a0+ph*rr.choice([1,1,2]))
            if (math.sin(a)>0)!=front: continue
            x,y=mid(u)+math.cos(a)*(wid(u)+7+4*a0),base-u*(base-top)+math.sin(a)*3
            c.r(x,y,s+1,s,OUT if s>1 else DUST[0]); c.r(x,y,s,max(1,s-1),STEEL[4] if front else DUST[1])
    crown(False); rocks(False)
    for y in range(top-8,base+3):
        u=max(0,min(1,(base-y)/(base-top))); m,w=mid(u),wid(u)
        for x in range(int(m-w)-1,int(m+w)+2):
            s=(x+.5-m)/w
            if abs(s)>1: continue
            th=math.asin(s)/math.pi
            b=(th*1.0+u*5.5+.35*math.sin(u*9)-ph)%1; b2=(th*2+u*13-2*ph)%1
            l=.60-.42*s-.25*s*s
            if b<.16: l+=.24
            elif b<.24: l+=.1
            elif b>.80: l-=.24
            if b2<.14: l+=.10
            elif b2>.88: l-=.10
            if abs(s)>.86 and b>.55 and (x+y)%2: continue
            c.p(x,y,DUST[max(0,min(6,int(l*7)))])
    rocks(True); crown(True)
    for lay in range(2):                                     # boiling skirt at the foot
        for j in range(14):
            a=T*(j+2*ph)/14
            if (math.sin(a)>0)!=bool(lay): continue
            r=5+(2 if j%2 else 0)+1.5*math.sin(a)
            c.ball(68+math.cos(a)*30,162+math.sin(a)*6,r*1.4,r,DUST[1:6] if lay else DUST[:4])
    c.outline(DUST[0]); return c
sheet([devil(k) for k in range(8)],'sprites/fx/devil.png')
sh=Cv(120,34)
for y in range(34):
    for x in range(120):
        d=((x-59.5)/60)**2+((y-16.5)/17)**2
        if d<.45 or (d<.72 and (x+y)%2==0) or (d<1 and x%2==0 and y%2==0): sh.p(x,y,(20,8,10,130))
sh.im.save('sprites/fx/devil_shadow.png')
# ------------------------------------------------------------------ haze banks (3) and ion arcs (3 x 6 frames)
fr=[]
for v in range(3):
    c=Cv(112,56); rr=random.Random(40+v)
    pts=sorted([(56+rr.uniform(-38,38),30+rr.uniform(-9,9)) for _ in range(17)],key=lambda p:p[1])
    for x,y in pts:
        r=(13-abs(x-56)*.17)*rr.uniform(.85,1.2); c.ball(x,y,r*1.35,r,ACID)
    for y in range(56):
        for x in range(112):
            if c.g(x,y)[3] and y>40 and (x+y)%2==0: c.a[x,y]=(0,0,0,0)
    c.outline(ACID[0]); fr.append(c)
sheet(fr,'sprites/fx/haze.png')
ION=R('1b2a86 3a62e0 6fb4ff c8ecff ffffff'); im=Image.new('RGBA',(40*6,40*3))
for v in range(3):
    rr=random.Random(70+v); segs=[]
    def grow(x,y,a,n,main):
        for _ in range(n):
            a2=a+rr.uniform(-.9,.9); l=rr.uniform(3,6); X,Y=x+math.cos(a2)*l,y+math.sin(a2)*l
            segs.append((x,y,X,Y,main)); x,y=X,Y
            if main and rr.random()<.45: grow(x,y,a+rr.choice([-1.1,1.1]),2,False)
    a=rr.random()*6.28; grow(20,20,a,4,True); grow(20,20,a+math.pi,4,True)
    for f in range(6):
        c=Cv(40,40); keep=[.25,.6,1,1,.55,.2][f]
        S=[s for i,s in enumerate(segs) if (math.hypot(s[0]-20,s[1]-20)<20*keep if f<4 else (i*7+f)%10<keep*10)]
        for x,y,X,Y,m in S: c.line(x-1,y-1,X-1,Y-1,ION[0 if f>3 else 1],3 if m and f in(2,3) else 2)
        for x,y,X,Y,m in S: c.line(x,y,X,Y,ION[[3,4,4,3,2,2][f]] if m else ION[3 if f<4 else 2])
        if f in(1,2): c.ball(20,20,3,3,ION[3:])
        im.paste(c.im,(f*40,v*40))
im.save('sprites/fx/ion.png')
# ------------------------------------------------------------------ soil (dry, wet) and crops (7 kinds x 4 stages, 28 x 36, feet at 14,35)
fr=[]
for wet in(0,1):
    P=R('1f0f0c 3a1c14 55291b 733a24 95502f') if wet else R('2c1510 55291b 7a3f26 a45c36 cc8250')
    c=Cv(34,20)
    for y in range(20):
        for x in range(34):
            dx,dy=(x-16.5)/15.5,(y-11)/7.5
            if dx*dx+dy*dy>1: continue
            f=(y+int(1.6*math.sin(x*.45)))%5               # furrows
            l=[4,3,2,1,0][f] if abs(dx)<.82 else (3 if dx<0 else 1)
            if dy>.62: l=min(l,1)
            c.p(x,y,P[max(0,min(4,l-(1 if dx>.55 else 0)))])
    rr=random.Random(3)
    for _ in range(16): x,y=rr.randint(5,28),rr.randint(6,16); c.p(x,y,P[4]); c.p(x+1,y+1,P[0])
    if wet:
        for x,y in((9,8),(10,8),(20,11),(21,11),(14,14)): c.p(x,y,C('8fb4d8'))
    c.outline(); 
    for x,y in((1,17),(3,18),(30,18),(32,16)): c.p(x,y,P[3])
    fr.append(c)
sheet(fr,'sprites/garden/soil.png')
G=R('16351f 24592c 3b8439 62b04a a3da6c'); KEYS=['SWIFT','WARM','BREATH','MEND','STEADY','SPARK','SIGHT']
FR={'SWIFT':R('114a6a 1f86ae 48c4e6 b8f4ff'),'WARM':R('7a1f12 c4431a f58a2c ffd67a'),'BREATH':R('2c6e52 58ac82 9ce0b4 e6ffee'),'MEND':R('7c1c46 c43c70 f27ca2 ffd0de'),
 'STEADY':R('2c3654 4c5c84 8292b8 ccd8ee'),'SPARK':R('8a5a10 cc941c f6d038 fff6ae'),'SIGHT':R('3a1f70 6a3fb4 a476ec e6ccff')}
def leaf(c,x,y,dx,dy,w,ramp=G):
    n=int(max(abs(dx),abs(dy)))
    for i in range(n+1):
        t=i/n; hw=w*math.sin(math.pi*min(1,t*.9+.08)); px,py=x+dx*t,y+dy*t+(abs(dx)>abs(dy))*t*t*2
        for j in range(-int(hw+.5),int(hw+.5)+1):
            q=ramp[3] if j<0 else (ramp[4] if j==0 and 0<t<.8 else ramp[2])
            if abs(dx)>=abs(dy): c.p(px,py+j,q)
            else: c.p(px+j,py,q)
def crop(k,st):
    c=Cv(28,36); F=FR[k]
    if st==0:
        c.line(14,33,14,30,G[2]); leaf(c,14,30,-4,-2,1); leaf(c,14,30,4,-2,1)
    elif st==1:
        c.line(14,34,14,24,G[2],2)
        for y,d in((31,6),(27,5)): leaf(c,13,y,-d,-3,1.5); leaf(c,15,y-1,d,-3,1.5)
        leaf(c,14,25,0,-5,1.5)
    else:
        ripe=st==3; rr=1 if ripe else .6; Q=F if ripe else [G[1],G[2],G[3],G[4]]
        if k=='SWIFT':
            for s in(-1,1): c.line(14,34,14+s*3,20,G[2]); c.line(14+s*3,20,14+s*8,14,G[2]); leaf(c,14+s*2,26,s*8,-4,2)
            c.line(14,34,14,12,G[2],2)
            for x,y in((5,17),(8,20),(22,17),(20,21),(14,10),(11,14),(18,14)): c.ball(x+.5,y+.5,2.9*rr,2.9*rr,Q,.1)
        elif k=='WARM':
            for s in(-1,1): leaf(c,14,27,s*10,-5,2); leaf(c,14,20,s*7,-6,2)
            c.line(14,34,14,12,G[2],2)
            for x,y in((8,20),(19,22),(14,10)):
                for i in range(int(9*rr)): w=max(0,2.6*rr-i*.32); c.r(x-w+.5,y+i,2*w+1,1,Q[3 if i<1 else 2]); c.p(x+w,y+i,Q[1]); c.p(x-w+1,y+i,Q[3])
                c.r(x,y-1,2,1,G[1])
        elif k=='BREATH':
            for dx,dy,w in((-11,-8,3),(11,-8,3),(-8,-16,3),(8,-16,3),(0,-21,3)): leaf(c,14,32,dx,dy,w)
            for x,y in((7,14),(21,15),(14,9),(12,20)): c.ball(x+.5,y+.5,3.3*rr,3.3*rr,Q,.12)
        elif k=='MEND':
            c.line(14,34,14,14,G[2],2); leaf(c,14,30,-10,-5,2.5); leaf(c,15,27,10,-5,2.5)
            if ripe:
                for i in range(7): a=i*math.tau/7-1.57; c.ball(14.5+math.cos(a)*6,11.5+math.sin(a)*5.5,3.7,3.4,F)
                c.ball(14.5,11.5,3.2,3,R('a8641c e8a83c ffe48c'))
            else: c.ball(14.5,12,3.5,4.5,Q); c.r(13,8,3,2,F[2])
        elif k=='STEADY':
            for x,y,r in((14,14,9),(6,24,5),(22,25,4.5)):
                r*=.65+.35*ripe; c.r(x-1,y,3,34-y,C('b8b09c')); c.r(x+1,y,1,34-y,C('7e766a'))
                for yy in range(int(-r*.8),2):
                    w=r*math.sqrt(max(0,1-(yy/(r*.85))**2))
                    for i in range(int(-w),int(w)+1): c.p(x+i,y+yy,Q[max(0,min(3,int(2.2-i/r*1.2-yy/r*1.2-(yy>=0)*1.5)))])
                for i in(-.45,.1,.5): c.r(x+r*i,y-r*.4-abs(i)*-2,2,1,Q[3])
        elif k=='SPARK':
            for dx,dy in((-10,-10),(10,-10),(-7,-3),(8,-4)): leaf(c,14,30,dx,dy,2)
            c.line(14,34,14,22,G[2],2)
            h=18 if ripe else 10
            for i in range(h):
                w=3.4*math.sin(math.pi*min(1,(i+2)/(h+2))**.7)
                for x in range(int(-w),int(w)+1): c.p(14+x,24-h+i+1,Q[3 if (x+i)%3==0 and x<1 else (1 if x>1 or (i%3==2) else 2)])
            leaf(c,11,25,-1,-9,1.5); leaf(c,18,25,1,-9,1.5)
        else:
            c.line(14,34,12,22,G[2],2); c.line(12,22,15,12,G[2],2); leaf(c,13,29,-9,-5,2.5); leaf(c,13,27,10,-6,2.5)
            r=6.8 if ripe else 4; c.ball(15,11,r,r,Q)
            if ripe:
                for x,y in((15,8),(15,9),(15,10),(15,11),(15,12),(15,13),(13,10),(14,10),(16,10),(17,10),(12,10),(18,10)): c.p(x,y,C('fff6ff'))
                for s in(-1,1): leaf(c,15,17,s*6,-3,1.5)
    c.outline(); return c
im=Image.new('RGBA',(112,36*7))
for j,k in enumerate(KEYS):
    for s in range(4): im.paste(crop(k,s).im,(s*28,j*36))
im.save('sprites/garden/crops.png')
c=Cv(32,40)
for y in range(40):
    for x in range(32):
        dx,dy=(x-15.5)/14,(y-15)/14
        if (dx*dx+dy*dy<=1 and y<16) or (y>=16 and 2<=x<=29 and y<38):
            e=c.p(x,y,(190,226,255,46)); 
            if x in(2,29) or (y<16 and dx*dx+dy*dy>.86): c.p(x,y,(214,240,255,190))
for i in range(12): c.p(7-(i<3),12+i,(255,255,255,210))
c.r(1,37,30,2,STEEL[4]); c.r(1,39,30,1,OUT); c.r(14,0,4,2,STEEL[5]); c.im.save('sprites/garden/cover.png')
# ------------------------------------------------------------------ status icons: warning (2) + no power (2), 15 x 15
W=["......kkk......",".....kkrkk.....",".....krrrk.....","....krrwrrk....","....krrwrrk....","...krrrwrrrk...","...krrrwrrrk...","..krrrrwrrrrk..","..krrrrwrrrrk..",".krrrrrrrrrrrk.",".krrrrrwrrrrrk.","krrrrrrwrrrrrrk","krrrrrrrrrrrrrk","kkkkkkkkkkkkkkk"]
B=["......kkkkkkk..",".....kyyyyyyk..",".....kyhyyyk...","....kyhyyyk....","....kyhyyk.....","...kyhyyykkkk..","...kyyyyyyyyk..","...kkkkyyyyk...","......kyyyk....",".....kyyyk.....",".....kyyk......","....kyyk.......","....kyk........","....kkk........"]
im=Image.new('RGBA',(60,15))
for i,(g,p) in enumerate([(W,dict(k=OUT,r=C('ff5a48'),w=C('fff1e4'))),(W,dict(k=OUT,r=C('a82c34'),w=C('fff1e4'))),(B,dict(k=OUT,y=C('f8cc44'),h=C('fff4b8'))),(B,dict(k=OUT,y=C('b07c1e'),h=C('dcb050')))]):
    c=Cv(15,15); c.art(0,0,g,p); im.paste(c.im,(i*15,0))
im.save('sprites/modules/pixel/status.png')
# ------------------------------------------------------------------ journal cover, 100 x 132
L=R('2a0f12 45181a 642524 85362e a64e3c'); BR=R('4a3010 86601e c8983a f4d888'); c=Cv(100,132); rr=random.Random(9)
for y in range(132):
    for x in range(100):
        l=2
        if x<9: l=1 if x not in(2,3) else 2
        n=math.sin(x*.21+math.sin(y*.13)*2)+math.sin(y*.17+x*.05)
        if x>9 and n>1.55: l=3
        if x>9 and n<-1.6: l=1
        c.p(x,y,L[l])
c.r(9,0,1,132,L[0]); c.r(10,0,1,132,L[3]); c.r(0,0,100,1,L[3]); c.r(99,0,1,132,L[0]); c.r(0,131,100,1,L[0])
for i in range(13,96,4): c.r(i,4,2,1,C('d8b48a')); c.r(i,127,2,1,C('d8b48a'))
for i in range(6,126,4): c.r(95,i,1,2,C('d8b48a'))
for i in range(4): c.r(1,14+i*32,8,4,BR[1]); c.r(1,14+i*32,8,1,BR[3]); c.r(1,17+i*32,8,1,BR[0])
for ox,oy in((99,0),(99,131)):                                  # brass corners
    for i in range(14):
        for j in range(14-i): c.p(ox-i,oy+(j if oy==0 else -j),BR[2 if i+j<11 else 0] if (i+j)%7 else BR[3])
    c.r(ox-4,oy+(3 if oy==0 else -4),2,2,BR[0])
for y in range(28):                                             # paper label
    for x in range(55):
        if (x in(0,54) and y%3==0): continue
        c.p(20+x,16+y,C('e8d9b4') if (x*7+y*13)%29 else C('d4c294'))
c.r(20,44,55,1,L[0]); c.r(75,17,1,28,L[0]); c.r(23,19,49,1,C('a8402e')); c.r(23,40,49,1,C('a8402e'))
cx,cy=53,84                                                      # stamped emblem: Mars, its moon, a lander coming down
for y in range(-29,30):
    for x in range(-29,30):
        d=math.hypot(x+.5,y+.5)
        if 26<=d<28: c.p(cx+x,cy+y,BR[2 if x+y<0 else 1])
        elif 25<=d<26: c.p(cx+x,cy+y,L[0])
        elif d<25: c.p(cx+x,cy+y,C('1b1626') if (x*13+y*7)%61 else C('d8d0e8'))
MARS=R('4e1a16 8a3420 c0562c e88a4a ffc484'); c.ball(cx-3,cy+7,16,16,MARS)
for x,y,w in((-12,3,7),(-7,9,12),(-14,13,9),(2,14,8),(-3,1,6)): c.r(cx+x,cy+y,w,1,MARS[1]); c.r(cx+x+1,cy+y+1,w-3,1,MARS[1])
c.r(cx-7,cy-8,8,2,C('fff0e4')); c.ball(cx-15,cy-14,3,3,STEEL[3:])
c.art(cx+8,cy-19,["...k...","..kwk..",".kwbwk.",".kwwwk.","kwrwrwk","kk.y.kk","...o..."],dict(k=OUT,w=STEEL[6],b=C('58c4e8'),r=C('d8483a'),y=C('ffe07a'),o=C('ff8a2e')))
for i in range(5): c.p(cx+11+(i%2),cy-11+i*2,C('c8b8a8'))
c.r(80,0,6,132,OUT); c.r(81,0,4,132,C('2c2a34')); c.r(81,0,1,132,C('4a4856'))   # strap + clasp
c.r(77,60,12,14,OUT); c.r(78,61,10,12,BR[2]); c.r(78,61,10,1,BR[3]); c.r(78,72,10,1,BR[0]); c.r(81,64,4,6,BR[0]); c.r(82,65,2,4,OUT)
for _ in range(60): x,y=rr.randint(12,78),rr.choice([rr.randint(114,125),rr.randint(6,14)]); c.p(x,y,L[rr.choice([1,3])])
c.im.save('sprites/ui/kit/journal_cover.png')
# ------------------------------------------------------------------ facility roof seen from outside, 544 x 330 (airlock tunnel at 238..303)
c=Cv(544,330); H=210; rr=random.Random(12)
def slab(x,y,w,h,ramp,hi=5):
    c.r(x,y,w,h,ramp[2]); c.r(x,y,w,2,ramp[hi-1]); c.r(x,y,2,h,ramp[3]); c.r(x+w-2,y,2,h,ramp[1]); c.r(x,y+h-3,w,3,ramp[1]); c.r(x,y+h-1,w,1,OUT)
def roof(x0,y0,w,h):
    slab(x0,y0,w,h,VIO)
    for y in range(y0+6,y0+h-6,32):
        for x in range(x0+6,x0+w-6,32):
            ww,hh=min(31,x0+w-6-x),min(31,y0+h-6-y); t=VIO[2] if rr.random()<.72 else C('372c5c')
            c.r(x,y,ww,hh,t); c.r(x,y,ww,1,VIO[3]); c.r(x,y,1,hh,VIO[3]); c.r(x,y+hh,ww,1,VIO[0]); c.r(x+ww,y,1,hh+1,VIO[0])
            for a,b in((2,2),(ww-3,2),(2,hh-3),(ww-3,hh-3)): c.p(x+a,y+b,VIO[4])
            if rr.random()<.2: c.line(x+5,y+9,x+16,y+20,VIO[1]); c.p(x+17,y+20,VIO[1])
roof(0,0,544,H)
c.r(0,H,544,14,VIO[1]); c.r(0,H,544,1,VIO[3])                     # front wall face
for x in range(6,544,24): c.r(x,H+3,14,7,VIO[0]); c.r(x+1,H+4,12,5,C('e8a848') if rr.random()<.6 else C('2a2038')); c.r(x+1,H+4,12,1,C('ffdc8c') if c.g(x+3,H+6)==C('e8a848') else VIO[0])
c.r(0,H+13,544,1,OUT)
roof(236,H,70,104)                                                 # airlock tunnel
c.r(236,310,70,9,VIO[1]); 
for x in range(238,304): c.r(x,311,1,6,C('e8b43c') if ((x)//5)%2 else C('1c1824'))
c.r(236,318,70,1,OUT); c.r(236,310,70,1,VIO[3])
def panel(x,y,w,h):
    c.r(x+3,y+4,w,h,VIO[0]); c.r(x-1,y-1,w+2,h+2,OUT); c.r(x,y,w,h,STEEL[4])
    for j in range(y+2,y+h-3,9):
        for i in range(x+2,x+w-5,11): c.r(i,j,10,8,C('1d3a7e')); c.r(i,j,10,1,C('4a7ad0')); c.r(i,j,1,8,C('2f58ac')); c.line(i+3,j+6,i+7,j+2,C('5c90e4'))
for i in range(3): panel(24+i*62,22,57,39); panel(24+i*62,76,57,39)
def dome(x,y,r):
    c.ball(x+4,y+5,r+2,r+1,[VIO[0]]); c.ball(x,y,r+3,r+3,[OUT]); c.ball(x,y,r+2,r+2,STEEL[2:6]); c.ball(x,y,r-1,r-1,R('14304a 1e567a 3a8cb4 7cd0e8 d4faff'))
    for a in range(0,180,45): t=math.radians(a); c.line(x-math.cos(t)*(r-2),y-math.sin(t)*(r-2),x+math.cos(t)*(r-2),y+math.sin(t)*(r-2),STEEL[2])
dome(270,86,38); dome(214,166,15); dome(330,166,15)
def fan(x,y):
    c.r(x+2,y+3,34,34,VIO[0]); c.r(x-1,y-1,36,36,OUT); c.r(x,y,34,34,STEEL[3]); c.r(x,y,34,2,STEEL[5]); c.r(x,y+32,34,2,STEEL[1]); c.ball(x+17,y+17,14,14,[STEEL[0]])
    for i in range(6): a=i*math.tau/6; leaf(c,x+17,y+17,math.cos(a)*12,math.sin(a)*12,2.2,STEEL)
    c.ball(x+17,y+17,3.5,3.5,STEEL[3:])
fan(352,24); fan(396,24); fan(352,70)
c.ball(478,62,33,31,[VIO[0]]); c.ball(474,56,33,31,[OUT]); c.ball(474,56,32,30,STEEL[3:]); c.ball(478,60,24,22,STEEL[2:6]); c.line(474,56,494,34,OUT,4); c.line(475,57,494,35,STEEL[5],2); c.ball(496,34,4,4,R('8a2020 e84438 ffb0a0'))   # dish
for y0,x0,x1 in((150,24,190),(158,24,190),(140,392,520),(148,392,520)): c.r(x0,y0,x1-x0,6,OUT); c.r(x0,y0+1,x1-x0,4,STEEL[4]); c.r(x0,y0+1,x1-x0,1,STEEL[6]); c.r(x0,y0+4,x1-x0,1,STEEL[2]); [c.r(x,y0-1,4,8,STEEL[2]) for x in range(x0+8,x1-6,40)]
for x,y,w,h in((40,172,52,24),(108,174,34,22),(400,164,60,32),(474,166,34,28)):
    c.r(x+3,y+4,w,h,VIO[0]); c.r(x-1,y-1,w+2,h+2,OUT); slab(x,y,w,h,STEEL)
    for i in range(x+5,x+w-6,5): c.r(i,y+6,2,h-13,STEEL[0])
    c.r(x+w-7,y+3,3,2,C('6cf08c'))
for x,y in((8,8),(530,8),(8,198),(530,198)): c.r(x-1,y-1,8,8,OUT); c.ball(x+3,y+3,3,3,R('8a2020 e84438 ffb0a0'))
for i in range(900):                                               # red dust drifted against the edges
    e=rr.random()**2.4; x=rr.randint(0,543); y=int(e*26) if rr.random()<.5 else H-1-int(e*20)
    if c.g(x,y)[3] and c.g(x,y)!=OUT: c.r(x,y,rr.choice([1,2,3]),1,C(rr.choice(['6e3424','854230','5a2a22'])))
c.im.save('sprites/mars/facility.png')
# ------------------------------------------------------------------ gauges: frame (92 x 62) + liquids (4 x 10 x 26)
c=Cv(92,62); c.r(2,3,90,59,(0,0,0,110)); c.r(0,0,90,59,OUT); c.r(1,1,88,57,STEEL[2]); c.r(1,1,88,1,STEEL[4]); c.r(1,1,1,57,STEEL[3]); c.r(1,57,88,1,STEEL[1]); c.r(88,1,1,57,STEEL[1])
for x,y in((3,3),(84,3),(3,53),(84,53)): c.r(x,y,3,3,STEEL[0]); c.p(x,y,STEEL[5]); c.p(x+1,y+1,STEEL[4])
for x,y,w in((20,1,9),(60,57,14),(1,20,1)): c.r(x,y,w,1,STEEL[5])
for x,y in((31,48),(32,49),(33,49),(70,47),(71,48)): c.p(x,y,STEEL[1])
IC=[["..www..",".w...w.","w.ww..w","w.w.w.w","w..w..w",".w...w.","..www.."],["...o...","..oo...","..oyo.o",".oyyooo","ooywyoo","oywwyo.",".oooo.."],[".rr.rr.","rprrrrr","rprrrrr","rrrrrrr",".rrrrr.","..rrr..","...r..."],["...ggg.","..ggg..",".ggg...",".gggggg","...ggg.","..gg...",".g....."]]
PI=dict(w=C('8fdcff'),o=C('f07028'),y=C('ffc850'),r=C('e0404a'),p=C('ffb4b4'),g=C('8cf07a')); PI2=dict(PI,w=C('8fdcff'))
for i in range(4):
    x=8+i*20; c.r(x,5,14,30,OUT); c.r(x+1,6,12,28,STEEL[0]); c.r(x-1,4,16,2,STEEL[4]); c.r(x-1,33,16,3,STEEL[4]); c.r(x-1,35,16,1,STEEL[1]); c.r(x-1,4,16,1,STEEL[5])
    for j in range(4): c.r(x+14,10+j*6,2 if j%2 else 3,1,STEEL[5])
    q=dict(PI); 
    if i==1: q['w']=C('fff2b0')
    c.art(x+4,38,IC[i],dict(k=OUT,**q))
c.im.save('sprites/ui/kit/gauges.png')
im=Image.new('RGBA',(40,26))
for i,P in enumerate([R('155a86 2492c4 5cd0f4 d0f8ff'),R('8a3010 d8601c ff9a3c ffe0a0'),R('6e1222 b82434 ee4c50 ffb8b0'),R('1e6a2c 3caa3c 84ea5c e0ffb8')]):
    c=Cv(10,26); c.r(0,0,10,26,P[1]); c.r(1,0,3,26,P[2]); c.r(2,0,1,26,P[3]); c.r(8,0,2,26,P[0])
    for y in range(3,26,7): c.p(6,y,P[2]); c.p(5,y+3,P[2])
    im.paste(c.im,(i*10,0))
im.save('sprites/ui/kit/gauge_fill.png')
# ------------------------------------------------------------------ menu kit, nine-patch, saved at 3x
def kit(n,w,h,f): c=Cv(w,h); f(c); c.im.resize((w*3,h*3),0).save('sprites/ui/kit/%s.png'%n)
def box(fill,hi,lo,riv=False,inset=False):
    def f(c):
        w,h=c.w,c.h; c.r(1,0,w-2,h,OUT); c.r(0,1,w,h-2,OUT); c.r(1,1,w-2,h-2,fill)
        a,b=(lo,hi) if inset else (hi,lo); c.r(1,1,w-2,1,a); c.r(1,1,1,h-2,a); c.r(1,h-2,w-2,1,b); c.r(w-2,1,1,h-2,b)
        if riv:
            for x,y in((3,3),(w-5,3),(3,h-5),(w-5,h-5)): c.r(x,y,2,2,STEEL[0]); c.p(x,y,STEEL[5])
    return f
kit('panel',24,24,box(STEEL[1],STEEL[3],C('10131d'),True)); kit('card',16,16,box(STEEL[2],STEEL[3],STEEL[1])); kit('card_on',16,16,box(C('4a4a5e'),C('f4c454'),C('a87824')))
kit('slot',16,16,box(C('191d2b'),STEEL[3],C('0e111b'),inset=True)); kit('slot_on',16,16,box(C('39405a'),C('f4c454'),C('f4c454')))
kit('btn',16,16,box(C('3e7a48'),C('74c070'),C('24502e'))); kit('btn_on',16,16,box(C('58a45c'),C('b4f09c'),C('2e6a3a'))); kit('btn_off',16,16,box(C('2c3144'),STEEL[3],C('1c202e'))); kit('tab',16,16,box(STEEL[3],STEEL[5],STEEL[2]))
