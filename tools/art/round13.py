"""Geyser, sinkhole and hull breach. Run from the repo root: python3 tools/art/round13.py  (1 image px = 1 art px = 4 world units)
  sprites/world/geyser.png    16 frames of 40 x 64, vent mouth at (20, 56): 0-3 idle, 4-7 about to blow, 8-15 erupting
  sprites/world/sinkhole.png  1 frame of 52 x 30, no particles
  sprites/hazards/breach.png  6 frames of 32 x 40, the hole's centre at (16, 12): 0-3 air gushing out, 4 half welded, 5 welded shut"""
from PIL import Image
import math, random
def C(h,a=255): return (int(h[0:2],16),int(h[2:4],16),int(h[4:6],16),a)
def R(s): return [C(h) for h in s.split()]
OUT=C('0c0e18')
class Cv:
    def __init__(s,w,h): s.w,s.h=w,h; s.im=Image.new('RGBA',(w,h)); s.a=s.im.load()
    def p(s,x,y,c):
        x,y=int(x),int(y)
        if 0<=x<s.w and 0<=y<s.h: s.a[x,y]=c
    def g(s,x,y): return s.a[x,y] if 0<=x<s.w and 0<=y<s.h else (0,0,0,0)
    def r(s,x,y,w,h,c):
        for j in range(int(h)):
            for i in range(int(w)): s.p(int(x)+i,int(y)+j,c)
    def rows(s,x,y,rs,pal):
        for j,row in enumerate(rs):
            for i,ch in enumerate(row):
                if ch in pal: s.p(x+i,y+j,pal[ch])
def sheet(fr,path):
    im=Image.new('RGBA',(sum(f.w for f in fr),fr[0].h)); x=0
    for f in fr: im.paste(f.im,(x,0)); x+=f.w
    im.save(path)
def blob(c,cx,cy,r,lo,md,hi):
    "round puff: flat body, lit top-left, shaded bottom-right"
    for y in range(int(cy-r)-1,int(cy+r)+2):
        for x in range(int(cx-r)-1,int(cx+r)+2):
            dx,dy=x+.5-cx,y+.5-cy
            if dx*dx+dy*dy>r*r: continue
            k=dx+dy
            c.p(x,y,hi if k<-r*.75 else lo if k>r*.75 else md)
# ------------------------------------------------------------------ geyser
ROCK=R('3a1a18 5e2c1e 86442a b0643a d98a58')
ICE=R('7f9cc0 b4cce4 e2eefa ffffff')
MOUND=["..........kkkkkk..........",
       ".......kkk333333kkk.......",
       ".....kk4433oooo3322kk.....",
       "....k4433oooooooo3322k....",
       "...k44333oooooooo33221k...",
       "..k4433333oooooo3332211k..",
       ".k443332333333333322221k..",
       "k44333222333323332222111k.",
       "k33322222233222222111111k.",
       ".kkkkkkkkkkkkkkkkkkkkkkk.."]
PAL={'k':ROCK[0],'1':ROCK[1],'2':ROCK[2],'3':ROCK[3],'4':ROCK[4],'o':C('160a12')}
def base(c,dx=0):
    c.r(5,62,30,1,C('3a1a18',110)); c.r(8,63,24,1,C('3a1a18',70))
    c.rows(7+dx,53,MOUND,PAL)
    for x,y in((8,58),(29,60),(12,60),(26,57)): c.r(x+dx,y,2,1,ICE[1]); c.p(x+dx,y,ICE[2])     # frost crust round the vent
fr=[]
for f in range(4):                                   # idle: one lazy wisp
    c=Cv(40,64); base(c)
    for i in range(2):
        k=((f+i*2)%4)/4; y=52-k*12; x=19+(1 if (f+i)%2 else -1)
        blob(c,x,y,2.2-k*1.0,ICE[0],ICE[1],ICE[2])
    fr.append(c)
for f in range(4):                                   # about to blow: the mound shakes, steam thickens, stones hop
    c=Cv(40,64); base(c,[0,1,0,-1][f])
    for i in range(5):
        k=((f+i*1.7)%4)/4; blob(c,20+[-3,2,0,4,-1][i],53-k*18,3.6-k*1.8,ICE[0],ICE[1],ICE[2])
    for i,(x,h) in enumerate(((10,3),(28,5),(15,6),(24,2))):
        y=54-h*abs(math.sin(math.pi*(f+i)/4)); c.r(x,y,2,2,ROCK[2]); c.r(x,y,2,1,ROCK[4])
    fr.append(c)
H=[22,40,50,53,51,53,34,16]
HEAD=[(-8,3,4.2),(8,2,4.4),(-5,-2,4.6),(5,-3,4.8),(0,1,5.4),(-10,8,3.0),(10,8,3.2),(0,-5,4.0)]
for f in range(8):                                   # eruption: a solid column under a boiling head, then it falls apart
    c=Cv(40,64); h=H[f]; top=max(9,56-h); late=f>=6
    if not late:
        for y in range(top+2,58):
            k=(58-y)/52; w=3.4+k*3.2+(1 if ((y+f*4)//4)%2 else 0)
            for x in range(int(20-w),int(20+w)+1):
                e=(x+.5-20)/w; lane=(x*5+(y+f*6)//9*3)%7   # long vertical streaks that climb
                c.p(x,y,ICE[1] if e<-.78 else ICE[0] if e>.72 else ICE[3] if -.5<e<.1 else ICE[1] if lane==0 else ICE[2])
        g=min(1,.55+f*.15)
        for i,(x,y,r) in enumerate(HEAD): blob(c,20+x*g+[0,1,0,-1][(f+i)%4],max(r+1,top+y*g),r*g+.3,ICE[0],ICE[2],ICE[3])
    else:
        for i in range(11):
            y=54-i*(h+8)/11; blob(c,20+[-4,3,-1,5,-6,1,6,-3,3,-7,0][i]*(1.0 if f==6 else 1.5),y,(4.2 if f==6 else 2.6)-(i%3)*.7,ICE[0],ICE[1] if i%2 else ICE[2],ICE[3] if f==6 else ICE[2])
    for i in range(6):                                # thrown stones and frost
        s_=-1 if i%2 else 1; k=(f/8+i*.17)%1; x=20+s_*(5+k*13); y=54-math.sin(k*math.pi)*(22+i*4)
        c.r(x,y,2,2,ROCK[2] if i%3 else ICE[1]); c.p(x,y,ROCK[4] if i%3 else ICE[3])
    base(c,[1,-1,0,1,-1,0,0,0][f])
    if not late:
        for y in range(52,58): c.r(16,y,9,1,ICE[2]); c.r(17,y,4,1,ICE[3]); c.p(24,y,ICE[0])
        for i in range(4):                            # ground blast rolling out both ways
            d=8+f*1.8-i*2.4
            if 6<d<18:
                for s_ in(-1,1): blob(c,20+s_*d,60-i%2,2.5-i*.3,ICE[0],ICE[1],ICE[2])
    fr.append(c)
sheet(fr,'sprites/world/geyser.png')
# ------------------------------------------------------------------ sinkhole: a stepped pit, nothing moving in it
c=Cv(52,30); rr=random.Random(6)
HW=[7,12,15,17,18,19,20,20,20,20,19,19,18,16,14,11,6]; HX=[1,1,0,0,-1,0,0,0,0,1,0,0,0,1,0,0,-1]
ins={(26+HX[j]+i,6+j) for j,w in enumerate(HW) for i in range(-w,w)}
top={}; bot={}
for x,y in ins: top[x]=min(top.get(x,99),y); bot[x]=max(bot.get(x,0),y)
LAY=['a85a36','7c3c2a','522420','30141c','160a12']
for x,y in ins:
    d=y-top[x]; wob=((x*5)//4+x//7)%2
    n=0 if d<2 else 1 if d<4+wob else 2 if d<7+wob else 3 if d<9+wob else 4
    c.p(x,y,C(LAY[n]))
for x,y in ins:                                       # near lip catches the light
    if (x,y+1) not in ins: c.p(x,y,C('d98a58')); c.p(x,y+1,C('f0a468')); c.p(x,y+2,C('8a4630'))
    if (x,y-1) not in ins: c.p(x,y-1,C('4e221c'))
    for i in(-1,1):
        if (x+i,y) not in ins and y>9: c.p(x+i,y,C('d98a58') if y>13 else C('7a3a28'))
for pts in([(6,13),(4,12),(3,10),(1,9)],[(46,12),(48,13),(49,15),(51,15)],[(14,6),(12,4),(12,2),(10,1)],[(37,6),(39,4),(42,3)],[(16,24),(14,26),(11,27)],[(36,24),(38,26),(41,26),(42,28)]):
    for (x0,y0),(x1,y1) in zip(pts,pts[1:]):
        n=max(abs(x1-x0),abs(y1-y0))
        for i in range(n+1): c.p(round(x0+(x1-x0)*i/n),round(y0+(y1-y0)*i/n),C('3a1a18'))
for x,y,w in((3,19,3),(44,20,3),(22,26,2),(30,2,3),(18,3,2)): c.r(x,y,w,2,C('8a4630')); c.r(x,y,w,1,C('d98a58')); c.r(x,y+2,w,1,C('3a1a18'))
sheet([c],'sprites/world/sinkhole.png')
# ------------------------------------------------------------------ hull breach: a torn wall plate, seen from the front
PLATE=R('241c34 3c2f54 5a4a78 8474a6 b4a6cc')
HOLE=["......kk........",
      "...kkkoook.kk...",
      "..kooooooookok..",
      ".kooooooooooook.",
      "..koooooooooook.",
      ".kooooooooooook.",
      "kooooooooooook..",
      ".kkooooooooooook",
      "..kooooooookook.",
      "...kkoookkk.kk..",
      ".....kkk........"]
def wall(c):
    c.rows(8,7,HOLE,{'k':PLATE[0],'o':C('07060c')})
    for x,y,rs in((5,6,["34..","234.",".233","..12"]),(22,5,["..43",".432","332.","21.."]),(6,15,["..12",".223","233.","34.."]),(22,15,["21..","332.",".343","..43"]),(15,4,["34","23"]),(14,18,["23","34"])):
        c.rows(x,y,rs,{'1':PLATE[1],'2':PLATE[2],'3':PLATE[3],'4':PLATE[4]})        # bent petals of metal round the hole
    for pts in([(5,5),(3,3),(3,1)],[(27,5),(28,3),(30,2)],[(5,20),(3,21),(2,23)],[(27,19),(29,21),(31,21)]):
        for (x0,y0),(x1,y1) in zip(pts,pts[1:]):
            n=max(abs(x1-x0),abs(y1-y0))
            for i in range(n+1): c.p(round(x0+(x1-x0)*i/n),round(y0+(y1-y0)*i/n),PLATE[0])
    for x,y in((10,9),(20,10),(12,15)): c.p(x,y,C('8fb4ff'))                       # stars through the hole
PUFF=[(0,0,.0),(-5,1,.13),(5,-1,.27),(-2,2,.38),(3,0,.5),(-7,0,.62),(7,1,.74),(0,-1,.86)]
def gust(c,f,power=1.0):
    "air pouring out: every puff is born in the hole, swells, slides down the wall and thins out. Loops over 4 frames."
    ps=sorted(((off+f/4)%1,x,j) for j,(x,_,off) in enumerate(PUFF))
    for k,x,j in reversed(ps):
        if k>power: continue
        y=13+k*24; r=2.0+2.6*math.sin(math.pi*min(1,k*1.25+.12))
        if k>.82: r=1.4
        px=16+x*(.25+k*1.15)
        lo,md,hi=(ICE[1],ICE[2],ICE[3]) if k<.45 else (ICE[0],ICE[1],ICE[2]) if k<.75 else (C('5f7698'),ICE[0],ICE[1])
        blob(c,px,y,r,lo,md,hi)
    for i,x in enumerate((10,14,18,22)):              # short hard streaks right at the hole, where it is fastest
        y=12+((f*2+i*3)%6); c.r(x+(i-1.5)*(y-12)*.25,y,1,4,ICE[3])
fr=[]
for f in range(4): c=Cv(32,40); wall(c); gust(c,f); fr.append(c)
SEAM=R('8a5a2a e0a040 ffe08a')
def patch(c,half):
    x0,w=7,18 if not half else 9
    c.r(x0-1,5,w+2,15,PLATE[0]); c.r(x0,6,w,13,C('4b546c')); c.r(x0,6,w,1,C('8f9bb0')); c.r(x0,6,1,13,C('69748c')); c.r(x0,18,w,1,C('343b50'))
    for x in range(x0,x0+w,3): c.r(x,5,2,1,SEAM[1]); c.r(x+1,19,2,1,SEAM[1]); c.p(x,5,SEAM[2])
    for y in range(6,19,3): c.r(x0-1,y,1,2,SEAM[1])
    if not half:
        for y in range(7,19,3): c.r(x0+w,y,1,2,SEAM[1])
    for x,y in((x0+1,7),(x0+w-2,7),(x0+1,17),(x0+w-2,17)): c.p(x,y,C('c0cad8'))
c=Cv(32,40); wall(c); gust(c,1,.55); patch(c,True); fr.append(c)
c=Cv(32,40); wall(c); patch(c,False); fr.append(c)
sheet(fr,'sprites/hazards/breach.png')
if __name__=='__main__':
    import sys
    if len(sys.argv)>1:
        S=Image.new('RGBA',(16*40,64+34+44),(150,78,52,255))
        for p,y in(('sprites/world/geyser.png',0),('sprites/world/sinkhole.png',66)): i=Image.open(p); S.paste(i,(0,y),i)
        i=Image.open('sprites/hazards/breach.png'); S.paste((70,56,92,255),(0,98,640,142)); S.paste(i,(0,100),i)
        S.resize((S.width*3,S.height*3),0).save(sys.argv[1])
