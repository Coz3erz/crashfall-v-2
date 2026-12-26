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
        "Flat pixel-art blob: one body tone, a lit edge top-left, a shade edge bottom-right."
        n=len(ramp); lo,md,hi=ramp[max(0,n//2-1)],ramp[n//2],ramp[min(n-1,n//2+1)]
        for y in range(int(cy-ry)-1,int(cy+ry)+2):
            for x in range(int(cx-rx)-1,int(cx+rx)+2):
                dx,dy=(x+.5-cx)/rx,(y+.5-cy)/ry
                if dx*dx+dy*dy>1: continue
                a,b=dx-1.6/rx,dy-1.6/ry; e,f=dx+1.3/rx,dy+1.3/ry
                s.p(x,y,lo if a*a+b*b<=1 and (dx+1.8/rx)**2+(dy+1.8/ry)**2>1 else hi if e*e+f*f<=1 and a*a+b*b>1 else md)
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
    mid=lambda u: 68+math.sin(T*(min(u,1)*.9-ph))*(2+6*min(u,1))+math.sin(T*(min(u,1)*.45+.1))*5*min(u,1)
    wid=lambda u: 5+31*u**1.45+1.2*math.sin(T*(u*6-ph)) if u<=1 else 36+1.2*math.sin(-T*ph)+(u-1)*70
    def swoosh(cx,cy,rx,ry,a0,ln,th,ramp,front):         # one tapered brush stroke of dust around the funnel
        n=int(rx*ln)+2
        for i in range(n):
            t=i/n; a=a0+ln*t
            if (math.sin(a)>=0)!=front: continue
            h=max(1,round(th*math.sin(math.pi*min(1,t*1.15+.02))**.6)) if t<.87 else 1
            x=cx+math.cos(a)*rx*(1+.10*t); y=cy+math.sin(a)*ry-t*2
            c.r(x,y-h//2,1,h,ramp[1]); c.p(x,y-h//2,ramp[2])
            if h>2: c.p(x,y-h//2+h-1,ramp[0])
    def rocks(front):
        rr=random.Random(5)
        for j in range(20):
            u,a0,s=rr.random()*.95,rr.random(),rr.choice([1,1,2,2,3]); a=T*(a0+ph*rr.choice([1,1,2]))
            if (math.sin(a)>0)!=front: continue
            x,y=mid(u)+math.cos(a)*(wid(u)+7+4*a0),base-u*(base-top)+math.sin(a)*3
            c.r(x,y,s+1,s,OUT if s>1 else DUST[0]); c.r(x,y,s,max(1,s-1),STEEL[4] if front else DUST[1])
    def rings(front):
        dk,lt=(DUST[2:5],DUST[3:6]) if front else (DUST[:3],DUST[1:4])
        for q,(rx,ry,y,ln,th) in enumerate(((58,9,20,1.5,4),(50,8,30,1.2,3))):
            for j in range(4): swoosh(mid(1),y,rx,ry,T*(j+ph)/4+q*.7,ln,th,lt if q else dk,front)
        for q,(rx,ry,y,ln,th) in enumerate(((50,8,164,1.3,3),(36,6,162,1.4,5),(22,4,159,1.5,5))):
            for j in range(4): swoosh(68,y,rx,ry,T*(j+ph)/4+q*.9,ln,th,(DUST[1:4],DUST[2:5],DUST[3:6])[q] if front else DUST[q//2:3+q//2],front)
    rings(False); rocks(False)
    ry0=16; m,w=mid(1.2),wid(1.2)
    for y in range(ry0-9,ry0+9):                                 # looking into the mouth of the funnel
        for x in range(int(m-w),int(m+w)+1):
            dx,dy=(x+.5-m)/w,(y+.5-ry0)/8
            d=dx*dx+dy*dy
            if d<1: q=(math.atan2(dy,dx)/T*2+d*1.6-2*ph)%1; c.p(x,y,DUST[2] if q<.2 else DUST[1] if q<.55 else DUST[0])
    for y in range(8,base+3):
        u=max(0,min(1.2,(base-y)/(base-top))); m,w=mid(u),wid(u)
        for x in range(int(m-w)-1,int(m+w)+2):
            s=(x+.5-m)/w
            if abs(s)>1 or (y<ry0+8 and y<ry0+8*math.sqrt(1-s*s)+(1 if (x//3+k)%3 else -1)): continue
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
    rocks(True); rings(True)
    rr=random.Random(3)
    for j in range(16):                                          # grit thrown up from the ground
        a=rr.random(); h=(a+ph)%1; x=68+(rr.choice([-1,1]))*(20+rr.random()*30+h*10); c.r(x,166-h*26*rr.random()-2,2,1 if h>.5 else 2,DUST[3 if j%2 else 4])
    c.outline(DUST[0]); return c
sheet([devil(k) for k in range(8)],'sprites/fx/devil.png')
sh=Cv(120,34)
for y in range(34):
    for x in range(120):
        d=((x-59.5)/60)**2+((y-16.5)/17)**2
        if d<1: sh.p(x,y,(40,14,18,120 if d<.5 else 60))
sh.im.save('sprites/fx/devil_shadow.png')
# ------------------------------------------------------------------ haze banks (3) and ion arcs (3 x 6 frames)
# Haze: three seamless noise fields (one per colour channel). The haze shader cuts flat cloud shapes out of them.
import numpy as np
def field(nx,ny,seed,N=512):
    g=np.random.default_rng(seed); out=np.zeros((N,N)); amp=1.0
    for o in range(4):
        a,b=ny<<o,nx<<o; G=g.random((a,b)); y=np.arange(N)*a/N; x=np.arange(N)*b/N; yi,xi=y.astype(int),x.astype(int)
        fy,fx=(y-yi)[:,None],(x-xi)[None,:]; fy,fx=fy*fy*(3-2*fy),fx*fx*(3-2*fx); q=lambda j,i:G[(yi+j)%a][:,(xi+i)%b]
        out+=amp*((q(0,0)*(1-fx)+q(0,1)*fx)*(1-fy)+(q(1,0)*(1-fx)+q(1,1)*fx)*fy); amp*=.5
    return (out.ravel().argsort().argsort().reshape(N,N)*255/(N*N-1)).astype('uint8')
Image.fromarray(np.dstack([field(5,9,3),field(7,13,8),field(4,8,21)])).save('sprites/fx/haze_noise.png')
# ------------------------------------------------------------------ sinkhole: 4 frames, 52 x 30
HW=[5,10,14,16,17,18,18,19,19,18,19,18,17,16,14,12,8,4]; HX=[2,1,0,-1,0,0,1,0,0,1,0,-1,0,0,1,0,-1,-1]; fr=[]
for f in range(4):
    c=Cv(52,30); inside={(26+HX[j]+i,6+j) for j,w in enumerate(HW) for i in range(-w,w)}
    for x0,y0,pts in((8,12,((-3,-1),(-2,1),(-2,0))),(44,11,((3,-2),(3,1),(1,1))),(20,24,((-2,2),(-3,1))),(35,23,((2,2),(3,0),(1,1))),(24,5,((-1,-2),(-2,-2))),(36,7,((3,-2),(1,-2)))):
        x,y=x0,y0
        for dx,dy in pts: c.line(x,y,x+dx,y+dy,C('3a1a18')); x+=dx; y+=dy
    top={}
    for x,y in inside: top[x]=min(top.get(x,99),y)
    for x,y in inside:
        d=y-top[x]+(x*7//3)%2; c.p(x,y,C('8e4830' if d<2 else '64302a' if d<4 else '401c20' if d<7 else '1c0c16'))
    for x,y in inside:
        if (x,y-1) not in inside: c.p(x,y-1,C('4e221c'))
        if (x,y+1) not in inside: c.p(x,y+1,C('f0a468')); c.p(x,y+2,C('b8643e'))
        for i in(-1,1):
            if (x+i,y) not in inside: c.p(x+i,y,C('d98a58') if y>12 else C('7a3a28'))
    for x,y,w in((5,18,3),(11,25,2),(41,22,3),(46,16,2),(17,3,2),(33,2,3)): c.r(x,y,w,2,C('8a4630')); c.r(x,y,w,1,C('d98a58')); c.r(x,y+2,w,1,C('3a1a18'))
    for x,o,n in((17,0,5),(27,2,7),(36,1,5)):                       # sand trickling over the far edge
        for q in range(2): y=top[x]+(f*2+o*2+q*4)%8; c.p(x+(q and y%2),y,C('e09a62'))
    fr.append(c)
sheet(fr,'sprites/world/sinkhole.png')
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
        if x>9 and (x*31+y*17)%97==0: l=3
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
c.r(80,0,6,132,OUT); c.r(81,0,4,132,C('2c2a34')); c.r(81,0,1,132,C('4a4856'))   # strap + clasp
c.r(77,60,12,14,OUT); c.r(78,61,10,12,BR[2]); c.r(78,61,10,1,BR[3]); c.r(78,72,10,1,BR[0]); c.r(81,64,4,6,BR[0]); c.r(82,65,2,4,OUT)
for _ in range(60): x,y=rr.randint(12,78),rr.choice([rr.randint(114,125),rr.randint(6,14)]); c.p(x,y,L[rr.choice([1,3])])
c.im.save('sprites/ui/kit/journal_cover.png')
# ------------------------------------------------------------------ the facility from outside, 544 x 412: tank farm, main block
# with a control room on top, garage, and an airlock on the end of a corridor. facility_glow.png = only the parts that are lit.
S=STEEL; c=Cv(544,412); G=Cv(544,412); ORG=R('7a3414 c8601c f09038'); AMB=R('a8541c f0a040 ffd488'); SAND=R('8a4630 c8693f e08a54')
def lit(x,y,w,h,col): c.r(x,y,w,h,col); G.r(x,y,w,h,col)
def block(x,y,w,rh,wh,seam=14,pan=28):                               # roof you look down on, front wall you look at
    c.r(x-1,y-1,w+2,rh+wh+2,OUT); c.r(x,y,w,rh,S[4])
    for i in range(x+seam,x+w-6,seam): c.r(i,y+5,1,rh-12,S[3]); c.r(i+1,y+5,1,rh-12,S[5])
    c.r(x,y,w,4,S[5]); c.r(x,y,w,1,S[6]); c.r(x,y+4,w,1,S[2]); c.r(x,y,4,rh,S[5]); c.r(x+4,y+4,1,rh-8,S[2]); c.r(x+w-4,y,4,rh,S[3]); c.r(x+w-5,y+4,1,rh-8,S[5])
    c.r(x,y+rh-6,w,6,S[5]); c.r(x,y+rh-6,w,1,S[6]); c.r(x,y+rh-1,w,1,S[3])
    f=y+rh; c.r(x,f,w,wh,S[3]); c.r(x,f,w,1,OUT); c.r(x,f+1,w,4,S[1]); c.r(x,f+5,1,wh-5,S[4]); c.r(x+w-3,f+5,3,wh-5,S[2])
    for i in range(x+pan,x+w-8,pan): c.r(i,f+5,1,wh-5,S[1]); c.r(i+1,f+5,1,wh-5,S[4])
    c.r(x,f+wh-10,w,10,S[2]); c.r(x,f+wh-10,w,1,S[4]); c.r(x,f+wh-2,w,2,S[1])
    for i in range(x+5,x+w-4,pan//2): c.p(i,f+wh-6,S[4])
def window(x,y,w,h,on=True):
    c.r(x-2,y-2,w+4,h+4,OUT); c.r(x-1,y-1,w+2,h+2,S[1]); c.r(x-2,y+h+2,w+4,1,S[5])
    if on: lit(x,y,w,h,AMB[1]); lit(x,y,w,3,AMB[2]); lit(x,y+h-2,w,2,AMB[0])
    else: c.r(x,y,w,h,C('1c2338')); c.line(x+2,y+h-3,x+h-3,y+2,C('3a4766'))
    for i in range(x+w//3,x+w-2,w//3+1): c.r(i,y,1,h,OUT); G.r(i,y,1,h,(0,0,0,0)); G.a[i,y]=(0,0,0,0); [G.im.putpixel((i,y+j),(0,0,0,0)) for j in range(h)]
def lamp(x,y,ramp): c.r(x-1,y-1,6,5,OUT); lit(x,y,4,3,ramp[1]); lit(x,y,2,1,ramp[2])
def pipe(pts,t=4):
    for (x0,y0),(x1,y1) in zip(pts,pts[1:]):
        x,y,w,h=min(x0,x1),min(y0,y1),abs(x1-x0)+t,abs(y1-y0)+t; c.r(x-1,y-1,w+2,h+2,OUT)
    for (x0,y0),(x1,y1) in zip(pts,pts[1:]):
        x,y,w,h=min(x0,x1),min(y0,y1),abs(x1-x0)+t,abs(y1-y0)+t; c.r(x,y,w,h,S[4]); c.r(x,y,w if w>h else 1,1 if w>h else h,S[6]); c.r(x if w>h else x+t-1,y+t-1 if w>h else y,w if w>h else 1,1 if w>h else h,S[2])
def hazard(x,y,w,h):
    for j in range(h):
        for i in range(w): c.p(x+i,y+j,C('f0b83c') if ((i+j)//4)%2 else C('1c1824'))
F3=dict(A='010101111101101',I='111010010010111',R='110101110101101',L='100100100100111',O='111101101101111',C='111100100100111',K='101101110101101')
def word(x,y,s,col):
    for ch in s:
        for i,b in enumerate(F3[ch]):
            if b=='1': c.p(x+i%3,y+i//3,col)
        x+=4
# --- tank farm
c.r(6,238,126,20,OUT); c.r(7,239,124,17,S[2]); c.r(7,239,124,1,S[4])
def tank(x,t,b,w=34):
    c.r(x-1,t+5,w+2,b-t-4,OUT)
    for i in range(w): c.r(x+i,t+5,1,b-t-5,S[5] if i<3 else S[6] if i<7 else S[5] if i<13 else S[4] if i<22 else S[3] if i<30 else S[2])
    prof=[9,13,15,16,17,17,17,17,16,15,13,9]
    for j,e in enumerate(prof): c.r(x+w//2-e-1,t-1+j,2*e+2,1,OUT); c.r(x+w//2-e,t-1+j,2*e,1,S[5] if j>1 else S[6])
    c.r(x+w//2-9,t+2,18,5,S[4]); c.r(x+w//2-9,t+2,18,1,S[2]); c.r(x+w//2-3,t,6,5,OUT); c.r(x+w//2-2,t,4,3,S[6])
    for y in(t+30,t+66,b-16): c.r(x,y,w,1,S[2]); c.r(x,y+1,w,1,S[5])
    c.r(x,t+42,w,9,ORG[1]); c.r(x,t+42,w-12,1,ORG[2]); c.r(x+22,t+42,12,9,ORG[0]); c.r(x+11,t+44,2,5,S[6]); c.r(x+16,t+44,2,5,S[6])
    c.r(x,b-6,w,6,S[2]); c.r(x,b-6,w,1,S[3])
for x,t in((92,112),(52,122),(12,132)): tank(x,t,250)
for x in(70,71): pass
c.r(66,152,1,96,OUT); c.r(73,152,1,96,OUT)                         # ladder on the middle tank
for y in range(155,247,5): c.r(67,y,6,1,S[6]); c.r(67,y+1,6,1,OUT)
pipe([(28,228),(28,234),(126,234)]); pipe([(106,220),(136,220)])
# --- main block
block(132,80,280,104,72)
def unit(x,y,w,rh,wh):                                              # roof machinery
    c.r(x+3,y+rh+wh,w,4,S[2]); c.r(x-1,y-1,w+2,rh+wh+2,OUT); c.r(x,y,w,rh,S[5]); c.r(x,y,w,1,S[6]); c.r(x,y+rh,w,wh,S[3]); c.r(x,y+rh,w,1,S[1]); c.r(x+w-2,y+rh,2,wh,S[2])
    for j in range(y+rh+3,y+rh+wh-2,3): c.r(x+4,j,w-9,1,OUT); c.r(x+4,j+1,w-9,1,S[4])
unit(146,96,42,10,16); unit(356,98,38,10,16); unit(150,136,20,8,12)
for x in(180,192,204): c.r(x-1,139,10,18,OUT); c.r(x,140,8,5,S[6]); c.r(x+1,141,6,3,OUT); c.r(x,145,8,11,S[4]); c.r(x,145,2,11,S[5]); c.r(x+6,145,2,11,S[2]); c.r(x+2,157,9,3,S[2])
c.r(338,136,60,22,OUT); c.r(339,137,58,20,S[5]); c.r(339,137,58,1,S[6])   # skylight, lights on below
for i in range(4): lit(342+i*14,140,11,14,AMB[1]); lit(342+i*14,140,11,3,AMB[2]); c.r(342+i*14,147,11,1,OUT); [G.im.putpixel((342+i*14+q,147),(0,0,0,0)) for q in range(11)]
pipe([(188,110),(204,110)]); pipe([(340,108),(354,108)])
# --- control room
c.r(204,120,140,6,S[2]); block(206,36,132,36,48,16,33)
c.r(214,86,116,22,OUT); c.r(215,87,114,20,S[1])                     # one long window with people-height consoles in it
for i in range(6):
    x=217+i*19; lit(x,89,16,15,AMB[1]); lit(x,89,16,4,AMB[2])
    for q,(a,b,w,h) in enumerate(((3,10,9,5),(2,11,6,4),(5,7,4,8),(4,11,10,4),(1,10,8,5),(6,9,7,6))):
        if q==i: c.r(x+a,89+b,w,h,C('4a2a30')); [G.im.putpixel((x+a+m,89+b+n),(0,0,0,0)) for m in range(w) for n in range(h)]
c.r(212,109,120,1,S[5])
unit(218,44,30,6,8)
for y in range(0,52): c.r(311,y,1,1,OUT); c.r(312,y,2,1,S[6] if y%6<3 else S[4]); c.r(314,y,1,1,OUT)      # mast
for y,w in((8,17),(16,11),(24,7)): c.r(313-w//2-1,y-1,w+2,4,OUT); c.r(313-w//2,y,w,2,S[5]); c.r(313-w//2,y,w,1,S[6])
c.r(309,50,8,4,OUT); c.r(310,50,6,3,S[3]); c.r(310,0,6,4,OUT); lit(311,0,4,3,C('ff4a3c'))
c.r(272,42,28,12,OUT); c.art(276,30,["......kkkk....","....kkwwwwkk..","...kwwwllllwk.","..kwwllllllwk.","..kwllkkllldk.",".kwlllkkklldk.",".kwllllkkkddk.",".kwlllllkkkk..",".kwllllddk.k..","..kdddddk.....","...kkkkk......"],dict(k=OUT,w=S[6],l=S[5],d=S[3])); c.r(273,43,26,10,S[4]); c.r(273,43,26,1,S[6]); c.r(281,40,6,4,S[2])
# --- main wall
for x,on in((146,1),(174,1),(202,0),(320,1),(348,0),(376,1)): window(x,202,20,18,on)
for x0,x1 in((133,196),(203,232),(312,371),(378,408)): c.r(x0,230,x1-x0,4,ORG[1]); c.r(x0,230,x1-x0,1,ORG[2]); c.r(x0,234,x1-x0,1,S[1])
c.r(238,192,68,52,S[2]); c.r(238,192,68,1,S[1]); c.r(238,243,68,1,S[4])  # painted number
def seg(x,y,rs):
    for a,b,w,h in rs: c.r(x+a,y+b,w,h,C('e8dcc8'))
seg(248,200,((0,0,20,6),(0,6,6,24),(14,6,6,24),(0,30,20,6))); seg(276,200,((0,0,20,6),(14,6,6,8),(10,14,7,8),(6,22,7,14)))
for x,y,w,h in((248,208,2,3),(262,226,3,2),(280,203,4,2),(284,230,2,3),(254,232,4,2)): c.r(x,y,w,h,S[2])   # flaked paint
# --- garage
block(414,128,120,62,66,13,30)
unit(426,140,34,8,12); unit(470,142,22,8,12)
c.r(505,60,20,102,OUT)                                              # exhaust stack
for i in range(18): c.r(506+i,62,1,99,S[5] if i<3 else S[6] if i<5 else S[4] if i<11 else S[3] if i<15 else S[2])
c.r(506,61,18,4,S[6]); c.r(508,62,14,2,OUT)
for y in(74,94): c.r(506,y,18,9,C('b8402e')); c.r(506,y,5,9,C('e05a40')); c.r(519,y,5,9,C('7a2420'))
c.r(502,158,26,6,OUT); c.r(503,159,24,4,S[4]); c.r(503,159,24,1,S[6])
hazard(428,200,68,56); c.r(433,205,58,51,OUT); c.r(434,206,56,50,S[4])
for y in range(206,256,6): c.r(434,y,56,1,S[5]); c.r(434,y+5,56,1,S[1])
c.r(454,247,16,4,OUT); c.r(456,248,12,1,S[6]); lamp(459,195,AMB)
c.r(503,208,24,24,OUT); c.r(504,209,22,22,S[4])
for y in range(212,229,4): c.r(506,y,18,2,OUT); c.r(506,y+2,18,1,S[5])
# --- corridor and airlock
for y in range(257,332,12):
    c.r(239,y,66,12,OUT); c.r(241,y,62,11,S[4]); c.r(241,y,62,2,S[5]); c.r(241,y,4,11,S[5]); c.r(297,y,6,11,S[3]); c.r(241,y+9,62,2,S[3])
block(226,332,92,24,48,99,99)
hazard(248,362,48,42); c.r(253,367,38,37,OUT); c.r(256,368,32,36,C('150f28'))
for y,h,q in((377,8,'281a48'),(385,8,'452c70'),(393,6,'6c4898'),(399,5,'a078c0')): lit(256,y,32,h,C(q))
c.r(253,364,38,3,S[2]); word(258,350,'AIRLOCK',S[1])
lamp(235,366,R('1e6a2c 5ce070 d0ffc0')); lamp(305,366,R('1e6a2c 5ce070 d0ffc0'))
c.r(231,378,12,12,OUT); c.r(232,379,10,10,S[4]); c.r(234,381,6,3,OUT); lit(234,385,2,2,C('f0a040')); c.r(238,385,2,2,S[2])
c.r(301,385,9,10,OUT); c.r(302,386,7,8,S[4]); c.r(304,388,3,4,OUT)
# --- sand blown up against the walls
for x,y,w,h in((132,257,34,5),(176,257,22,3),(210,257,26,6),(306,257,30,6),(352,257,44,4),(398,257,26,6),(498,257,38,6),(6,259,28,4),(60,259,40,4),(226,405,22,6),(298,405,22,5)):
    for j in range(h):
        e=[0,1,3,6,10,15][j]; 
        if w-2*e>0: c.r(x+e+(j%2),y-j,w-2*e,1,SAND[1]); c.r(x+e+(j%2),y-j,max(1,(w-2*e)//3),1,SAND[2])
c.im.save('sprites/mars/facility.png'); G.im.save('sprites/mars/facility_glow.png')
# ------------------------------------------------------------------ soil: a raked bed, three flat ridges, dry then wet
fr=[]
for P in(R('4a2118 7a3a24 a85a34 d08048'),R('2a1216 47201c 653024 8a4830')):
    c=Cv(34,20); rr=random.Random(8)
    for y in range(4,18): e=[4,2,1,0,0,0,0,0,0,0,0,1,2,4][y-4]; c.r(e,y,34-2*e,1,P[0])
    for y,e in((5,4),(9,2),(13,3)):
        c.r(e,y,34-2*e,3,P[1]); c.r(e+1,y,32-2*e,2,P[2])
        x=e+2
        while x<30-e: w=rr.randint(2,5); c.r(x,y,w,1,P[3]); x+=w+rr.randint(2,4)
    for x,y in((1,3),(31,18),(6,18),(24,2)): c.r(x,y,2,1,P[2])
    fr.append(c)
sheet(fr,'sprites/garden/soil.png')
# ------------------------------------------------------------------ gauges: frame (92 x 62) + liquids (4 x 10 x 26)
c=Cv(57,62); c.r(2,3,55,59,(0,0,0,110)); c.r(0,0,55,59,OUT); c.r(1,1,53,57,STEEL[2]); c.r(1,1,53,1,STEEL[4]); c.r(1,1,1,57,STEEL[3]); c.r(1,57,53,1,STEEL[1]); c.r(53,1,1,57,STEEL[1])
for x,y in((3,3),(50,3),(3,53),(50,53)): c.r(x,y,2,2,STEEL[0]); c.p(x,y,STEEL[5])
IC=[["..www..",".w...w.","w.ww..w","w.w.w.w","w..w..w",".w...w.","..www.."],["...o...","..oo...","..oyo.o",".oyyooo","ooywyoo","oywwyo.",".oooo.."],[".rr.rr.","rprrrrr","rprrrrr","rrrrrrr",".rrrrr.","..rrr..","...r..."],["...ggg.","..ggg..",".ggg...",".gggggg","...ggg.","..gg...",".g....."]]
PI=dict(w=C('8fdcff'),o=C('f07028'),y=C('ffc850'),r=C('e0404a'),p=C('ffb4b4'),g=C('8cf07a')); PI2=dict(PI,w=C('8fdcff'))
for i in range(3):
    x=7+i*15; c.r(x,5,11,30,OUT); c.r(x+1,6,9,28,STEEL[0]); c.r(x,4,11,1,STEEL[4]); c.r(x,35,11,1,STEEL[4]); c.r(x,36,11,1,STEEL[1])
    q=dict(PI); 
    if i==1: q['w']=C('fff2b0')
    c.art(x+2,39,IC[i],dict(k=OUT,**q))
c.im.save('sprites/ui/kit/gauges.png')
im=Image.new('RGBA',(28,26))
for i,P in enumerate([R('155a86 2492c4 5cd0f4'),R('8a3010 d8601c ff9a3c'),R('6e1222 b82434 ee4c50'),R('1e6a2c 3caa3c 84ea5c')]):
    c=Cv(7,26); c.r(0,0,7,26,P[1]); c.r(1,0,1,26,P[2]); c.r(6,0,1,26,P[0]); im.paste(c.im,(i*7,0))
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
# ------------------------------------------------------------------ the supply terminal: an old beige CRT, 320 x 180, see-through screens
P=R('4a2c4a 8a5f74 b58b92 d6b3a8 ecd3bd fdeacf'); c=Cv(320,180); rr=random.Random(2); CLR=(0,0,0,0)
c.r(0,0,320,180,C('1c1230'))
def soft(x,y,w,h,col,k=2):
    for j in range(h):
        e=max(0,k-min(j,h-1-j)); c.r(x+e,y+j,w-2*e,1,col)
def hole(x,y,w,h):
    soft(x-4,y-4,w+8,h+8,P[2],3); c.r(x-1,y+h+3,w+2,1,P[5]); c.r(x+w+3,y,1,h,P[4]); soft(x-2,y-2,w+4,h+4,P[0],3)
    for j in range(h):
        e=[5,3,2,1,1][min(j,h-1-j)] if min(j,h-1-j)<5 else 0
        for i in range(x+e,x+w-e): c.a[i,y+j]=CLR
soft(2,1,316,161,OUT,4); soft(3,2,314,159,P[3],4); c.r(7,3,306,2,P[5]); c.r(4,7,1,148,P[4]); c.r(315,7,1,148,P[2]); c.r(7,157,306,3,P[1])
hole(14,12,216,140); hole(242,14,66,40)
c.r(235,8,1,146,P[2]); c.r(236,8,1,146,P[5])
for y in range(64,84,4): c.r(243,y,64,2,P[0]); c.r(243,y+2,64,1,P[5])          # speaker
c.r(242,90,66,17,P[2]); c.r(243,91,64,15,P[4]); c.r(247,96,44,4,OUT); c.r(262,94,14,8,P[2]); c.r(263,97,12,2,OUT); c.r(296,96,6,4,P[1]); c.r(296,96,6,1,P[5]); c.r(247,102,4,2,C('78f0a0'))   # floppy drive
KN=["..kkkk..",".khhhmk.","khmmmmdk","khmkkmdk","khmkkmdk","kmmkkddk",".kmddDk.","..kkkk.."]
for x in(246,260): c.art(x,114,KN,dict(k=OUT,h=P[2],m=P[1],d=P[0],D=P[0]))
c.r(274,113,32,34,P[1]); c.r(273,112,32,34,C('f6dc8c')); c.r(273,140,32,6,C('e0be68')); c.r(283,110,12,4,C('fff4d8'))         # taped note
for y in(120,126,132): c.r(277,y+4,24,1,C('d8b460'))
for y in(130,134,138,142): c.r(244,y,24,2,P[1]); c.r(244,y+2,24,1,P[5])
for x,y,w in((60,4,9),(150,155,14),(300,58,5),(9,90,1)): c.r(x,y,w,1,P[2])
c.r(0,162,320,18,OUT); c.r(12,164,296,16,P[2]); c.r(12,164,296,1,P[5])        # keyboard
for j,y in enumerate((167,176)):
    x=16+j*5
    while x<300: w=rr.choice([10,10,10,10,14]); q=P[1] if x<30 or x>280 else P[4]; c.r(x,y,w,7,P[0]); c.r(x,y,w,5,q); c.r(x+1,y,w-2,1,P[5] if q==P[4] else P[2]); x+=w+2
c.im.save('sprites/ui/kit/terminal.png')
# ------------------------------------------------------------------ soil_dig: the same bed being dug, 9 swings, one row at a time
src=Image.open('sprites/garden/soil.png').convert('RGBA').crop((0,0,34,20)); im=Image.new('RGBA',(34*9,20)); rr=random.Random(4)
BANDS=[(0,8),(8,12),(12,20)]
for n in range(9):
    f=Cv(34,20)
    for b,(y0,y1) in enumerate(BANDS):
        done=max(0,min(3,n+1-b*3)); edge=[0,12,23,34][done]
        for y in range(y0,y1):
            e=edge if done in(0,3) else edge+[0,1,2,1,0,-1,0,1][y%8]
            for x in range(min(34,e)):
                c=src.getpixel((x,y))
                if c[3]: f.p(x,y,c)
        if done in(1,2):                                  # loose clods where the blade just bit
            for q in range(5): x=edge+rr.randint(0,3); y=rr.randint(max(2,y0),min(17,y1)-1); f.r(x,y,2,1,C('d08048')); f.r(x,y+1,2,1,C('5e2c1e'))
    im.paste(f.im,(n*34,0))
im.save('sprites/garden/soil_dig.png')
