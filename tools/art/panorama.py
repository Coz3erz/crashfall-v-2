"""Pixel-art Mars panorama used by the day cards (320x180, drawn 4x on screen).

Run:  python3 tools/art/panorama.py [preview.png]
Writes sprites/ui/day/: sky_day, sky_dawn, sun, far, mid, near, near_glow, lander.
Layers are wider than the screen so the card can drift them for parallax.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(__file__))
from px import Cv, C, T, OUT, mix  # noqa
from PIL import Image

D = os.path.join(os.path.dirname(__file__), '..', '..', 'sprites', 'ui', 'day')
W, H = 320, 180
LW = 384            # layer width (parallax room)
OX = 32             # art x of the visible 320-wide frame inside a layer
HORIZON = 112

BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def bayer(x, y):
    return (BAYER[y % 4][x % 4] + 0.5) / 16.0


# Mars sky: dark violet up high, dusty rose/butterscotch toward the horizon.
SKY = [C(h) for h in ('#170e2b', '#24163a', '#36204a', '#4d2956', '#6a345b', '#8a425e',
                      '#a8535e', '#c2665e', '#d78063', '#e6a06e', '#efbf84')]


def sky(path, dark):
    cv = Cv(LW, H)
    n = len(SKY) - 1
    for y in range(H):
        v = min(1.0, y / HORIZON)
        v = v ** 1.35
        v = v * (1.0 - dark * 0.42) + (0.0 if dark else 0.04)
        for x in range(LW):
            # slight lift toward the sun side (right)
            vv = v + (x / LW) * 0.05
            f = max(0.0, min(n, vv * n))
            i = int(f)
            k = f - i
            c = SKY[min(n, i + 1)] if k > bayer(x, y) else SKY[i]
            cv.p(x, y, c)
    # a couple of thin dust-haze streaks
    rng = random.Random(3 if dark else 4)
    for _ in range(4):
        y = rng.randrange(40, 100)
        x0 = rng.randrange(-40, LW)
        ln = rng.randrange(40, 120)
        for x in range(x0, x0 + ln):
            if (x + y) % 2 == 0 and 0 <= x < LW:
                c = cv.get(x, y)
                cv.p(x, y, mix(c, C('#f4cf98'), 0.18))
    cv.im.save(path)


def sun(path):
    """Small sun (Mars sees it about 2/3 the size of Earth's) with the blue halo."""
    S = 61
    cv = Cv(S, S)
    c = S // 2
    for y in range(S):
        for x in range(S):
            d = math.hypot(x - c, y - c)
            b = bayer(x, y)
            if d <= 4.6:
                col = C('#fffbea') if d < 3.2 else C('#ffe6a8')
                cv.p(x, y, col)
            elif d <= 7.0:
                cv.p(x, y, C('#dff3f4'))
            elif d <= 11:
                if b < 0.62:
                    cv.p(x, y, C('#b4d4e2'))
            elif d <= 17:
                if b < 0.32:
                    cv.p(x, y, C('#8db2cf'))
            elif d <= 28:
                if b < 0.1 * (1 - (d - 17) / 11) + 0.02:
                    cv.p(x, y, C('#7b9cc0'))
    cv.im.save(path)


def silhouette(cv, tops, base_col, rim_col, strata=None, shade=None, seed=0):
    rng = random.Random(seed)
    for x, top in enumerate(tops):
        for y in range(int(top), H):
            cv.p(x, y, base_col)
        # rim light along the top edge, stronger on slopes facing the sun (right)
        cv.p(x, int(top), rim_col)
        nxt = tops[min(len(tops) - 1, x + 1)]
        if nxt > top + 0.5:                         # downslope to the right faces the sun
            for k in range(int(top), int(nxt) + 1):
                cv.p(x, k, rim_col)
    if strata:
        for (sy, col) in strata:
            for x, top in enumerate(tops):
                y = int(top + sy)
                if y < H and (x + y) % 3 != 0:
                    cv.p(x, y, col)
    if shade:
        for x, top in enumerate(tops):
            for y in range(int(top) + 2, H):
                k = (y - top) / 30.0
                if bayer(x, y) < k * 0.6:
                    cv.p(x, y, shade)


def far(path):
    cv = Cv(LW, H)
    rng = random.Random(11)
    tops = [HORIZON - 2.0] * LW
    x = 0
    while x < LW:
        w = rng.randint(30, 70)
        if rng.random() < 0.55:
            h = rng.randint(8, 20)
            slope = rng.randint(3, 7)
            for i in range(w):
                xi = x + i
                if xi >= LW:
                    break
                if i < slope:
                    t = HORIZON - 2 - h * (i / slope)
                elif i > w - slope:
                    t = HORIZON - 2 - h * ((w - i) / slope)
                else:
                    t = HORIZON - 2 - h + (1 if rng.random() < 0.08 else 0)
                tops[xi] = min(tops[xi], t)
        else:
            for i in range(w):
                xi = x + i
                if xi < LW:
                    tops[xi] = min(tops[xi], HORIZON - 2 - 2.5 * math.sin(i / w * math.pi))
        x += w - rng.randint(0, 10)
    silhouette(cv, tops, C('#9a5463'), C('#c97a6c'), strata=[(4, C('#8a4a5a')), (9, C('#8a4a5a'))])
    cv.im.save(path)


def mid(path):
    cv = Cv(LW, H)
    tops = []
    for x in range(LW):
        t = 124 + 4 * math.sin(x / 37.0) + 3 * math.sin(x / 13.0 + 1.3) + 1.5 * math.sin(x / 5.0)
        tops.append(round(t))
    silhouette(cv, tops, C('#6c3248'), C('#a14d55'), shade=C('#5a283d'))
    rng = random.Random(5)
    for _ in range(26):                              # rocks
        x = rng.randrange(LW)
        y = tops[x] + rng.randint(2, 18)
        r = rng.choice((1, 1, 2))
        for i in range(-r, r + 1):
            cv.p(x + i, y, C('#4c2134'))
        cv.p(x + r, y - 1, C('#8e4250'))
        cv.p(x - r, y + 1 if r > 1 else y, C('#3b1a2a'))
    cv.im.save(path)


def near(path):
    cv = Cv(LW, H)
    gl = cv   # glow pixels are written with glow=True
    tops = []
    for x in range(LW):
        t = 147 + 2.2 * math.sin(x / 23.0 + 0.4) + 1.2 * math.sin(x / 7.0)
        tops.append(round(t))
    silhouette(cv, tops, C('#3a1830'), C('#b45a4c'), shade=C('#2d1226'))
    rng = random.Random(21)
    for _ in range(40):
        x = rng.randrange(LW)
        y = tops[x] + rng.randint(3, 30)
        cv.p(x, y, C('#5a2638'))
        cv.p(x + 1, y, C('#2a1022'))
    DK = C('#241a2e'); DK2 = C('#1a1322'); MD = C('#352940'); RIM = C('#e39a6c'); RIM2 = C('#b8735c')
    WIN = C('#ffd27a'); WIN2 = C('#ffb455')

    def ground(x):
        return tops[max(0, min(LW - 1, int(x)))]

    # -- habitat dome
    cx = 70 + OX
    gy = ground(cx)
    rx, ry = 27, 20
    for y in range(gy - ry, gy + 1):
        for x in range(cx - rx, cx + rx + 1):
            if ((x - cx) / rx) ** 2 + ((y - gy) / ry) ** 2 <= 1:
                cv.p(x, y, DK)
    for y in range(gy - ry, gy + 1):                 # rim light on the sun side + top
        for x in range(cx - rx, cx + rx + 1):
            inside = ((x - cx) / rx) ** 2 + ((y - gy) / ry) ** 2 <= 1
            out_r = ((x + 1 - cx) / rx) ** 2 + ((y - gy) / ry) ** 2 > 1
            out_u = ((x - cx) / rx) ** 2 + ((y - 1 - gy) / ry) ** 2 > 1
            if inside and (out_r and x > cx - 6):
                cv.p(x, y, RIM)
            elif inside and out_u:
                cv.p(x, y, RIM2 if x > cx - 10 else MD)
    for k in (-14, 0, 14):                           # panel seams
        for y in range(gy - ry + 3, gy):
            x = cx + k + int((y - gy) * k / 60)
            if cv.get(x, y) == DK:
                cv.p(x, y, DK2)
    for y in (gy - 12, gy - 6):
        for x in range(cx - rx + 2, cx + rx - 1):
            if cv.get(x, y) == DK and (x % 1 == 0):
                cv.p(x, y, DK2)
    for i, wx in enumerate(range(cx - 18, cx + 19, 6)):          # window row (lit)
        cv.r(wx, gy - 9, 3, 2, WIN if i % 3 else WIN2, glow=True, off=C('#6b4a3a'))
    cv.r(cx - 3, gy - 5, 6, 5, DK2)                  # airlock door
    cv.r(cx - 2, gy - 4, 4, 4, MD)
    cv.p(cx + 1, gy - 2, WIN, glow=True, off=MD)
    # -- connecting tube + module
    tx0, tx1 = cx + rx - 2, cx + rx + 24
    for x in range(tx0, tx1):
        g = ground(x)
        cv.r(x, g - 9, 1, 9, DK)
        cv.p(x, g - 9, RIM2)
        if x % 6 == 0:
            cv.vl(x, g - 8, 8, DK2)
    mx = tx1
    g = ground(mx + 9)
    cv.r(mx, g - 15, 18, 15, DK)
    cv.hl(mx, g - 15, 18, RIM2)
    cv.vl(mx + 17, g - 15, 15, RIM)
    cv.r(mx + 3, g - 11, 4, 3, WIN, glow=True, off=C('#6b4a3a'))
    cv.r(mx + 10, g - 11, 4, 3, WIN2, glow=True, off=C('#6b4a3a'))
    cv.hl(mx + 1, g - 5, 16, DK2)
    # -- comms mast
    ax = cx - rx - 8
    ag = ground(ax)
    cv.vl(ax, ag - 34, 34, DK)
    cv.vl(ax + 1, ag - 34, 34, RIM2)
    for k in range(4):
        cv.hl(ax - 2, ag - 8 - k * 7, 5, DK)
    cv.r(ax - 4, ag - 30, 4, 1, DK); cv.r(ax - 5, ag - 31, 2, 2, DK)   # little dish
    cv.p(ax, ag - 35, C('#ff5544'), glow=True, off=C('#5a2028'))
    # -- solar array (three panels on legs)
    for i in range(3):
        px0 = 150 + OX + i * 17
        pg = ground(px0 + 6)
        cv.vl(px0 + 6, pg - 6, 6, DK)
        cv.vl(px0 + 7, pg - 6, 6, RIM2)
        pts = [(px0, pg - 7), (px0 + 14, pg - 12), (px0 + 14, pg - 9), (px0, pg - 4)]
        cv.poly(pts, C('#1d2550'))
        cv.line(px0, pg - 7, px0 + 13, pg - 12, C('#6f9ae6'))
        cv.line(px0 + 4, pg - 6, px0 + 4, pg - 8, C('#2b3a78'))
        cv.line(px0 + 9, pg - 8, px0 + 9, pg - 10, C('#2b3a78'))
    # -- astronaut watching the sunrise (kosmonaut palette)
    sx = 132 + OX
    sg = ground(sx)
    SUIT = C('#e0f8cf'); SUIT2 = C('#86c06c'); VIS = C('#306850')
    cv.r(sx, sg - 7, 3, 3, SUIT)     # helmet
    cv.p(sx + 2, sg - 6, VIS)
    cv.r(sx, sg - 4, 3, 3, SUIT)     # body
    cv.p(sx - 1, sg - 4, SUIT2)      # backpack
    cv.p(sx - 1, sg - 3, SUIT2)
    cv.p(sx, sg - 1, SUIT2); cv.p(sx + 2, sg - 1, SUIT2)
    cv.p(sx + 3, sg - 4, SUIT)       # arm raised to shade eyes
    cv.p(sx + 3, sg - 5, SUIT)
    for k in range(5):               # footprints back to the dome
        cv.p(sx - 6 - k * 5, sg + 1 + (k % 2), C('#2a1022'))
    # -- signboard (tally marks are scratched on at runtime)
    bx, by, bw, bh = 266 + OX, 124, 38, 17
    bg = ground(bx + bw // 2)
    for px_ in (bx + 5, bx + bw - 6):
        cv.r(px_, by + bh, 2, bg - by - bh + 1, C('#2a1d24'))
        cv.vl(px_ + 1, by + bh, bg - by - bh + 1, C('#6a4a48'))
    cv.r(bx - 1, by - 1, bw + 2, bh + 2, OUT)
    cv.r(bx, by, bw, bh, C('#4a3c46'))
    cv.hl(bx, by, bw, C('#7b6670'))
    cv.vl(bx + bw - 1, by, bh, C('#8f6d64'))
    cv.hl(bx, by + bh - 1, bw, C('#33262f'))
    for (rx_, ry_) in ((bx + 1, by + 1), (bx + bw - 2, by + 1), (bx + 1, by + bh - 2), (bx + bw - 2, by + bh - 2)):
        cv.p(rx_, ry_, C('#a58e92'))
    for _ in range(14):              # wear
        x = bx + rng.randrange(2, bw - 2)
        y = by + rng.randrange(2, bh - 2)
        cv.p(x, y, C('#54444f'))
    # a few boulders in front
    for (x, r) in ((22 + OX, 3), (238 + OX, 4), (8, 3), (372, 4)):
        g = ground(x) + 6
        cv.ell(x, g, r + 1, r * 0.7, C('#2a1022'))
        cv.ell(x - 0.5, g - 0.5, r, r * 0.6, C('#4a1f34'))
        cv.p(x + r - 1, g - 1, C('#a14d55'))
    base = cv.im
    base.save(path)
    cv.gl.save(path.replace('.png', '_glow.png'))
    return tops


def lander(path):
    """Rescue lander, 2 frames side by side (flame flicker)."""
    frames = []
    for f in range(2):
        cv = Cv(20, 30)
        HULL = C('#d9dee8'); HULL2 = C('#9aa3b5'); HULL3 = C('#5f677c')
        cv.poly([(6, 2), (14, 2), (17, 14), (3, 14)], HULL2)
        cv.poly([(7, 2), (12, 2), (14, 13), (6, 13)], HULL)
        cv.hl(5, 14, 10, HULL3)
        cv.r(8, 5, 4, 3, C('#2b8e9e')); cv.p(8, 5, C('#d2fcff'))
        cv.r(4, 15, 12, 3, HULL3)
        cv.line(4, 17, 1, 22, HULL2); cv.line(15, 17, 18, 22, HULL2)
        cv.hl(0, 22, 3, HULL3); cv.hl(17, 22, 3, HULL3)
        cv.r(8, 18, 4, 2, C('#2a2d3a'))
        fl = [C('#fff1b2'), C('#f5cf55'), C('#ff8b2e'), C('#c64f1d')]
        L = 6 if f == 0 else 8
        for k in range(L):
            w = 2 if k < L - 2 else 1
            col = fl[min(3, k * 4 // L)]
            cv.r(10 - w, 20 + k, w * 2, 1, col, glow=True)
        cv.outline(OUT)
        frames.append(cv)
    img = Image.new('RGBA', (40, 30), T)
    gl = Image.new('RGBA', (40, 30), T)
    for i, f in enumerate(frames):
        img.paste(f.im, (i * 20, 0))
        gl.paste(f.gl, (i * 20, 0))
    img.save(path)
    gl.save(path.replace('.png', '_glow.png'))


if __name__ == '__main__':
    os.makedirs(D, exist_ok=True)
    sky(os.path.join(D, 'sky_day.png'), 0.0)
    sky(os.path.join(D, 'sky_dawn.png'), 1.0)
    # ordered-dither blends between dawn and day, so the sky changes in pixel steps
    a = Image.open(os.path.join(D, 'sky_dawn.png')).convert('RGBA')
    b = Image.open(os.path.join(D, 'sky_day.png')).convert('RGBA')
    pa, pb = a.load(), b.load()
    for k, lv in ((1, 0.25), (2, 0.5), (3, 0.75)):
        m = Image.new('RGBA', a.size)
        pm = m.load()
        for y in range(a.height):
            for x in range(a.width):
                pm[x, y] = pb[x, y] if bayer(x, y) < lv else pa[x, y]
        m.save(os.path.join(D, 'sky_mix%d.png' % k))
    sun(os.path.join(D, 'sun.png'))
    far(os.path.join(D, 'far.png'))
    mid(os.path.join(D, 'mid.png'))
    near(os.path.join(D, 'near.png'))
    lander(os.path.join(D, 'lander.png'))
    if len(sys.argv) > 1:
        for name, sy, sun_y in (('day', 'sky_day', 70), ('dawn', 'sky_dawn', 106)):
            img = Image.open(os.path.join(D, sy + '.png')).convert('RGBA')
            s = Image.open(os.path.join(D, 'sun.png')).convert('RGBA')
            img = img.crop((OX, 0, OX + W, H))
            img.alpha_composite(s, (205 - 30, sun_y - 30))
            for L in ('far', 'mid', 'near', 'near_glow'):
                l = Image.open(os.path.join(D, L + '.png')).convert('RGBA').crop((OX, 0, OX + W, H))
                img.alpha_composite(l)
            img.resize((1280, 720), Image.NEAREST).save(sys.argv[1].replace('.png', '_' + name + '.png'))
    print('ok')
