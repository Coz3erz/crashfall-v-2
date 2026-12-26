"""Hand-placed pixel art for every base module.

Run:  python3 tools/art/modules.py
Writes sprites/modules/pixel/<name>.png (+ _glow / _tint / _dmg) as horizontal frame strips.
One art pixel = 4 world units (same grid as the astronaut sprite), light comes from the top-left.
"""
import os
import random
import sys

sys.path.insert(0, os.path.dirname(__file__))
from px import *  # noqa

OUTDIR = os.path.join(os.path.dirname(__file__), '..', '..', 'sprites', 'modules', 'pixel')
FRAMES = 8
DUST = [C('#70322c'), C('#a04c36'), C('#cc6c46')]


# ------------------------------------------------------------------ shared bits
def rivet(cv, x, y):
    cv.p(x, y, K8)
    cv.p(x + 1, y + 1, K2)


def vents(cv, x, y, w, n, gap=2, dark=K1, lip=K6):
    for i in range(n):
        cv.hl(x, y + i * gap, w, dark)
        cv.hl(x, y + i * gap + 1, w, lip)


def hazard(cv, x, y, w, h, a=None, b=OUT):
    a = a or YE[2]
    for j in range(h):
        for i in range(w):
            cv.p(x + i, y + j, a if ((i + j) // 2) % 2 == 0 else b)


def led(cv, x, y, ramp, size=1, lit=True):
    if size == 1:
        cv.p(x, y, ramp[3] if lit else ramp[1], glow=lit, off=ramp[1])
    else:
        cv.r(x, y, 2, 2, ramp[3] if lit else ramp[1], glow=lit, off=ramp[1])
        cv.p(x, y, ramp[4] if lit else ramp[2], glow=lit, off=ramp[2])


def dust(cv, x, y, w, h, density, seed):
    rng = random.Random(seed)
    for j in range(h):
        for i in range(w):
            k = density * (1.0 - (i / max(1, w)) * 0.6) * (j / max(1, h) * 0.8 + 0.4)
            if rng.random() < k and cv.get(x + i, y + j)[3] > 0:
                cv.p(x + i, y + j, rng.choice(DUST))


def scuffs(cv, x, y, w, h, n, seed, col=K7):
    rng = random.Random(seed)
    for _ in range(n):
        sx, sy = x + rng.randrange(w), y + rng.randrange(h)
        ln = rng.randint(1, 3)
        for k in range(ln):
            if cv.get(sx + k, sy + (k if rng.random() < 0.4 else 0))[3] > 0:
                cv.p(sx + k, sy, col)


# ------------------------------------------------------------------ SOLAR PANEL 64x48
def solar(t):
    cv = Cv(64, 48)
    slab(cv, 0, 0, 64, 48, 4, top=K5, top_hi=K6, face=K3, lip=K4, face_lo=K2, cut=2)
    # recessed panel bed
    cv.r(2, 2, 50, 40, OUT)
    cv.r(3, 3, 48, 38, K2)
    cols, rows = 4, 3
    cw, ch = 11, 11
    sweep = (t / FRAMES) * 110 - 30         # sun glint travelling across the array
    for j in range(rows):
        for i in range(cols):
            x0, y0 = 4 + i * (cw + 1), 4 + j * (ch + 1)
            cv.r(x0, y0, cw, ch, SB[1])
            for k in (3, 7):                  # busbars
                cv.vl(x0 + k, y0, ch, SB[2])
            for k in (3, 7):
                cv.hl(x0, y0 + k, cw, C('#22357e'))
            cv.hl(x0, y0, cw, SB[2])         # bevel: lit top / left, dark bottom
            cv.vl(x0, y0, ch, SB[2])
            cv.hl(x0, y0 + ch - 1, cw, SB[0])
            for yy in range(ch):
                for xx in range(cw):
                    d = (x0 + xx) + (y0 + yy) * 0.6 - sweep
                    if 0 <= d < 2:
                        cv.p(x0 + xx, y0 + yy, SB[4] if d < 1 else SB[3])
                    elif 2 <= d < 4 and (xx + yy) % 2 == 0:
                        cv.p(x0 + xx, y0 + yy, SB[3])
    dust(cv, 4, 28, 20, 13, 0.16, 7)        # Mars dust creeping onto the bottom-left cells
    # junction box
    cv.r(53, 9, 9, 26, OUT)
    cv.r(54, 10, 7, 23, K4)
    cv.hl(54, 10, 7, K6)
    cv.r(55, 12, 5, 19, K1)
    blink = t % 4 < 2
    led(cv, 56, 14, YE, 2)
    led(cv, 56, 19, GR, 2, lit=blink)
    led(cv, 56, 24, YE, 2)
    cv.r(54, 33, 7, 1, K2)
    # front face details
    hazard(cv, 3, 44, 12, 3)
    vents(cv, 20, 44, 18, 1, dark=K1)
    cv.hl(20, 46, 18, K1)
    cv.r(44, 44, 6, 3, K5)
    cv.p(45, 45, OUT); cv.p(47, 45, OUT)
    for (x, y) in ((3, 2), (59, 2), (3, 40), (59, 40)):
        rivet(cv, x, y) if x > 52 else None
    rivet(cv, 1 + 1, 42)
    rivet(cv, 60, 42)
    scuffs(cv, 52, 2, 10, 6, 3, 11)
    return cv


# ------------------------------------------------------------------ REACTOR 28x64 (upright)
def reactor(t):
    cv = Cv(28, 64)
    W = 28
    slab(cv, 0, 0, W, 64, 5, top=K4, top_hi=K5, face=K3, lip=K4, face_lo=K2, cut=2)
    # --- heat exchanger cap
    cv.r(2, 2, 24, 11, OUT)
    cv.r(3, 3, 22, 9, K2)
    for k in range(4):
        cv.hl(4, 4 + k * 2, 20, K5)
        cv.hl(4, 5 + k * 2, 20, K1)
    for sx in (5, 22):                      # exhaust stacks
        cv.disc(sx, 3.5, 2.6, OUT)
        cv.disc(sx, 3.5, 1.8, K6)
        cv.p(sx - 1, 3, K1); cv.p(sx, 3, K1); cv.p(sx - 1, 4, K1); cv.p(sx, 4, K1)
    heat = [OR[2], OR[3], OR[2], OR[1]]
    cv.p(5, 1, None)
    # --- chevron band
    hazard(cv, 2, 14, 24, 2)
    # --- containment vessel
    cv.r(2, 17, 24, 29, OUT)
    cv.r(3, 18, 22, 27, K3)
    cv.hl(3, 18, 22, K5)
    cv.vl(3, 18, 27, K4)
    # energy gauge slots (filled at runtime)
    cv.r(4, 20, 3, 23, OUT); cv.r(5, 21, 1, 21, K1)
    cv.r(21, 20, 3, 23, OUT); cv.r(22, 21, 1, 21, K1)
    # glass capsule
    cx, top, bot = 14, 19, 44
    for y in range(top, bot):
        half = 6
        if y - top < 3:
            half = [3, 5, 6][y - top]
        if bot - 1 - y < 3:
            half = [3, 5, 6][bot - 1 - y]
        cv.hl(cx - half - 1, y, 1, OUT)
        cv.hl(cx + half, y, 1, OUT)
        for x in range(cx - half, cx + half):
            # plasma: banded, scrolling, brighter in the middle (tinted at runtime)
            d = abs(x + 0.5 - cx) / max(half, 1)
            band = ((y + t) % 8) / 8.0
            lv = 1.0 - d * 0.75
            if band < 0.25:
                lv += 0.18
            if (x + y + t) % 5 == 0:
                lv += 0.1
            lv = max(0.15, min(1.0, lv))
            g = int(70 + 185 * lv)
            cv.p(x, y, (g, g, g, 255), tint=True, off=mix(C('#16202c'), C('#28485a'), lv * 0.6))
    cv.hl(cx - 2, top - 1, 4, OUT)
    cv.hl(cx - 2, bot, 4, OUT)
    # core ball, pulses
    pr = 2.6 + (0.6 if t % 4 in (1, 2) else 0)
    cv.disc(cx, 31.5, pr, (255, 255, 255, 255), tint=True, off=C('#3b6c7a'))
    cv.p(cx - 1, 30, (255, 255, 255, 255), glow=True, off=C('#9bc7d0'))
    # glass glint (not tinted)
    for y in range(top + 3, bot - 4):
        if y not in (24, 32, 40) and (y % 7) != 0:
            cv.p(cx - 4, y, C('#cfefff', 170))
    # magnetic coils over the glass
    for cy_ in (24, 32, 40):
        cv.r(7, cy_, 14, 2, OUT)
        cv.hl(8, cy_, 12, K7)
        cv.hl(8, cy_ + 1, 12, K4)
        cv.p(8, cy_, K8)
        lit = (cy_ // 8 + t // 2) % 3 != 0
        led(cv, 19, cy_, CY, lit=lit)
    # --- control deck
    cv.r(2, 47, 24, 11, OUT)
    cv.r(3, 48, 22, 9, K4)
    cv.hl(3, 48, 22, K6)
    cv.r(4, 49, 11, 6, K1)                  # little status screen
    for k in range(5):
        hh = [2, 3, 1, 4, 2, 3, 4, 1][(k + t) % 8]
        cv.r(5 + k * 2, 54 - hh, 1, hh, CY[3], glow=True, off=CY[1])
    cv.r(17, 49, 3, 3, OUT); cv.r(17, 49, 2, 2, RD[2]); cv.p(17, 49, RD[4], glow=True, off=RD[3])
    cv.r(21, 49, 3, 3, OUT); cv.r(21, 49, 2, 2, YE[2]); cv.p(21, 49, YE[4], glow=True, off=YE[3])
    cv.hl(17, 53, 7, K2)
    led(cv, 17, 55, GR, lit=t % 2 == 0)
    led(cv, 19, 55, GR)
    led(cv, 21, 55, YE, lit=t % 3 != 0)
    # front face
    vents(cv, 4, 59, 20, 2, gap=2, dark=K1, lip=K3)
    for (x, y) in ((2, 1), (24, 1)):
        pass
    rivet(cv, 1, 46); rivet(cv, 25, 46)
    scuffs(cv, 2, 47, 24, 10, 4, 3, col=K6)
    return cv


# ------------------------------------------------------------------ LIFE SUPPORT 64x64
def tank(cv, x, y, w, h, t, phase):
    """A standing O2 cylinder in 3/4 view with a bubbling level window."""
    cv.r(x, y + 2, w, h - 2, OUT)
    cv.ell(x + w / 2, y + 3, w / 2, 3, OUT)
    for j in range(y + 3, y + h - 1):
        for i in range(x + 1, x + w - 1):
            u = (i - x) / (w - 1)
            col = K7 if u < 0.22 else (K6 if u < 0.5 else (K5 if u < 0.8 else K4))
            cv.p(i, j, col)
    cv.ell(x + w / 2, y + 3, w / 2 - 1, 2, K8)
    cv.ell(x + w / 2, y + 3, w / 2 - 3, 1.2, K6)
    cv.vl(x + 2, y + 5, h - 8, K9)
    # teal band + stencil
    cv.r(x + 1, y + 9, w - 2, 5, TE[1])
    cv.hl(x + 1, y + 9, w - 2, TE[2])
    cv.text(x + w // 2 - 3, y + 10, 'O2', K9)
    # level window
    wx, wy, wh = x + w - 6, y + 15, h - 20
    cv.r(wx - 1, wy - 1, 4, wh + 2, OUT)
    for j in range(wh):
        lvl = j > wh * 0.25
        cv.r(wx, wy + j, 2, 1, TE[3] if lvl else TE[1], glow=lvl, off=TE[1])
    for b in range(3):
        by = wy + wh - 1 - ((t * 2 + b * 5 + phase) % (wh - 2))
        if by > wy + wh * 0.3:
            cv.p(wx + (b + t) % 2, by, TE[4], glow=True, off=TE[2])
    # valve wheel on top
    cv.p(x + w // 2, y + 1, OUT)
    cv.r(x + w // 2 - 2, y, 5, 1, RD[2])
    cv.p(x + w // 2 - 2, y, RD[3])


def life(t):
    cv = Cv(64, 64)
    slab(cv, 0, 4, 64, 60, 5, top=K4, top_hi=K5, face=K3, lip=K4, face_lo=K2, cut=2)
    cv.r(3, 8, 58, 3, K3)
    # manifold pipe between tanks
    cv.r(18, 16, 28, 5, OUT)
    cv.hl(19, 17, 26, K7)
    cv.hl(19, 18, 26, K6)
    cv.hl(19, 19, 26, K4)
    cv.r(30, 20, 4, 12, OUT)
    cv.vl(31, 20, 12, K7)
    cv.vl(32, 20, 12, K5)
    for fx in (24, 39):                     # pipe flanges
        cv.r(fx, 15, 2, 7, K8)
        cv.vl(fx + 1, 15, 7, K5)
    # flow pulse along the pipe
    fp = 19 + (t * 4) % 26
    cv.p(fp, 18, TE[3], glow=True, off=K6)
    tank(cv, 3, 1, 16, 30, t, 0)
    tank(cv, 45, 1, 16, 30, t, 3)
    # fan housing
    fcx, fcy = 32, 44
    cv.disc(fcx, fcy, 14.5, OUT)
    cv.disc(fcx, fcy, 13.5, K5)
    cv.disc(fcx - 0.5, fcy - 0.5, 12.5, K6)
    cv.disc(fcx, fcy, 12, K3)
    cv.disc(fcx, fcy, 11, K1)
    import math
    for b in range(5):
        a0 = (t / FRAMES) * (2 * math.pi / 5) + b * 2 * math.pi / 5
        for rr in range(3, 11):
            for w in (-0.18, 0.0, 0.18, 0.32):
                aa = a0 + w * (11 - rr) / 8 + rr * 0.05
                px_, py_ = fcx + math.cos(aa) * rr, fcy + math.sin(aa) * rr
                col = K6 if w < 0.1 else K5
                if rr > 8:
                    col = K7 if w <= 0 else K5
                cv.p(px_, py_, col)
    cv.disc(fcx, fcy, 3, K8)
    cv.disc(fcx + 0.5, fcy + 0.5, 2, K5)
    cv.p(fcx - 1, fcy - 1, K9)
    for k in range(8):                      # status ring LEDs round the housing
        a = k * math.pi / 4
        lit = (k + t) % 8 < 6
        cv.p(fcx + math.cos(a) * 13.2, fcy + math.sin(a) * 13.2, TE[3] if lit else TE[1], glow=lit, off=TE[1])
    # grille bars over the fan
    for gy in (38, 44, 50):
        for gx in range(20, 45):
            if (gx - fcx) ** 2 + (gy - fcy) ** 2 < 11.5 ** 2 and gx % 2 == 0:
                cv.p(gx, gy, K4)
    # side vents
    vents(cv, 4, 36, 9, 5, gap=3, dark=K1, lip=K5)
    vents(cv, 51, 36, 9, 5, gap=3, dark=K1, lip=K5)
    # front face
    cv.r(5, 59, 18, 3, K2)
    for k in range(4):
        led(cv, 6 + k * 4, 60, TE if k < 3 else YE, lit=(k + t // 2) % 4 != 0)
    hazard(cv, 44, 59, 16, 3)
    rivet(cv, 2, 34); rivet(cv, 60, 34); rivet(cv, 2, 56); rivet(cv, 60, 56)
    scuffs(cv, 3, 33, 58, 22, 5, 21, col=K5)
    dust(cv, 2, 52, 14, 8, 0.12, 4)
    return cv


# ------------------------------------------------------------------ THERMAL 48x48
def thermal(t):
    cv = Cv(48, 48)
    slab(cv, 0, 0, 48, 48, 5, top=K4, top_hi=K5, face=K3, lip=K4, face_lo=K2, cut=2)
    # radiator fins left + right
    for fx in (2, 39):
        cv.r(fx, 3, 7, 36, OUT)
        for k in range(17):
            cv.hl(fx + 1, 4 + k * 2, 5, K6 if k % 2 == 0 else K3)
            cv.p(fx + 1, 4 + k * 2, K7)
    # coil window
    cv.r(10, 3, 28, 30, OUT)
    cv.r(11, 4, 26, 28, C('#140d10'))
    path = []
    rows = 6
    for i in range(rows):
        y = 7 + i * 4
        xs = range(14, 34) if i % 2 == 0 else range(33, 13, -1)
        for x in xs:
            path.append((x, y))
        if i < rows - 1:
            ex = 33 if i % 2 == 0 else 14
            for k in range(1, 4):
                path.append((ex, y + k))
    n = len(path)
    for k, (x, y) in enumerate(path):
        cv.p(x, y + 1, C('#2a1410'))
        hot = ((k - t * (n // FRAMES)) % n) / n
        col = OR[3] if hot > 0.12 else OR[4]
        if (k + t) % 11 == 0:
            col = OR[4]
        cv.p(x, y, col, glow=True, off=OR[1])
    # heat shimmer pixels in the window
    for k in range(6):
        sx = 12 + (k * 7 + t * 3) % 24
        sy = 5 + (k * 5 + t) % 26
        if cv.get(sx, sy)[:3] == C('#140d10')[:3]:
            cv.p(sx, sy, OR[1], glow=True, off=C('#140d10'))
    cv.hl(11, 4, 26, C('#3b2620'))
    # temperature bar slot (filled at runtime)
    cv.r(11, 35, 26, 4, OUT)
    cv.r(12, 36, 24, 2, K1)
    # front face: glowing vent slots
    for k in range(5):
        cv.r(6 + k * 8, 43, 5, 2, OR[2], glow=True, off=K1)
        cv.hl(6 + k * 8, 43, 5, OR[3], glow=True, off=K1)
    rivet(cv, 2, 40); rivet(cv, 44, 40)
    hazard(cv, 40, 40, 6, 2, a=OR[2])
    scuffs(cv, 2, 2, 44, 36, 3, 31, col=K6)
    return cv


# ------------------------------------------------------------------ SHIELD 48x48
def shield(t):
    import math
    cv = Cv(48, 48)
    slab(cv, 0, 0, 48, 48, 5, top=K3, top_hi=K4, face=K2, lip=K3, face_lo=K1, cut=3)
    # hex deck plating
    for j in range(2, 40):
        for i in range(2, 46):
            q = (i + (j // 4) * 3) % 6
            if j % 4 == 0 and q < 4 or (j % 4 != 0 and q == 0):
                cv.p(i, j, K2)
    cv.r(2, 40, 44, 1, K4)
    # emitter ring base
    cx, cy = 24, 21
    cv.ell(cx, cy + 2, 15, 12, OUT)
    cv.ell(cx, cy + 2, 14, 11, K4)
    cv.ell(cx - 0.5, cy + 1, 13.5, 10, K5)
    cv.ell(cx, cy + 2, 11, 8.5, K2)
    for k in range(12):
        a = k * math.pi / 6 + (t / FRAMES) * math.pi / 6
        lit = k % 3 != (t // 2) % 3
        cv.p(cx + math.cos(a) * 12.4, cy + 2 + math.sin(a) * 9.6, VI[3] if lit else VI[1], glow=lit, off=VI[1])
    # crystal dome
    pulse = [0, 1, 2, 1, 0, 0, 1, 1][t]
    cv.ell(cx, cy, 7, 7, OUT)
    for j in range(-7, 8):
        for i in range(-7, 8):
            d = (i / 6.5) ** 2 + (j / 6.5) ** 2
            if d <= 1:
                lv = 1.0 - d
                c = VI[1] if lv < 0.25 else (VI[2] if lv < 0.55 else (VI[3] if lv < 0.85 - pulse * 0.1 else VI[4]))
                cv.p(cx + i, cy + j, c, glow=True, off=mix(VI[0], VI[1], lv))
    cv.p(cx - 3, cy - 3, VI[4], glow=True, off=C('#bfb3ff'))
    cv.p(cx - 2, cy - 4, VI[4], glow=True, off=C('#bfb3ff'))
    # three pylons
    for (px_, py_) in ((7, 7), (40, 7), (24, 37)):
        cv.r(px_ - 2, py_ - 1, 5, 6, OUT)
        cv.r(px_ - 1, py_, 3, 4, K6)
        cv.vl(px_ - 1, py_, 4, K8)
        cv.r(px_ - 1, py_ + 4, 3, 1, K3)
        lit = (px_ + t) % 4 < 3
        cv.p(px_, py_ - 1, VI[4] if lit else VI[1], glow=lit, off=VI[1])
        cv.p(px_, py_, VI[3] if lit else VI[1], glow=lit, off=VI[1])
    # front face
    for k in range(6):
        led(cv, 5 + k * 3, 44, VI, lit=(k + t) % 6 != 0)
    vents(cv, 26, 43, 18, 1, dark=K1)
    cv.hl(26, 45, 18, K1)
    rivet(cv, 3, 3); rivet(cv, 43, 3)
    return cv


# ------------------------------------------------------------------ COMMS 48x32
def comms(t):
    import math
    cv = Cv(48, 32)
    slab(cv, 0, 0, 48, 32, 4, top=K4, top_hi=K5, face=K3, lip=K4, face_lo=K2, cut=2)
    # server rack
    cv.r(2, 2, 15, 24, OUT)
    cv.r(3, 3, 13, 22, K2)
    rng = random.Random(t * 13 + 5)
    for k in range(5):
        y = 4 + k * 4
        cv.r(4, y, 11, 3, K4)
        cv.hl(4, y, 11, K5)
        cv.hl(4, y + 2, 11, K3)
        for i in range(3):
            lit = rng.random() < 0.6
            r_ = PK if i == 0 else GR
            cv.p(5 + i * 2, y + 1, r_[3] if lit else r_[1], glow=lit, off=r_[1])
        cv.hl(11, y + 1, 3, K1)
    # dish mount
    cv.r(30, 18, 6, 6, OUT)
    cv.r(31, 19, 4, 4, K5)
    cv.hl(31, 19, 4, K7)
    # dish (gently scanning left/right)
    sway = [0, 1, 1, 2, 2, 1, 1, 0][t] - 1
    dx, dy = 33 + sway, 12
    cv.ell(dx, dy, 12, 9, OUT)
    cv.ell(dx, dy, 11, 8, K7)
    cv.ell(dx + 0.5, dy + 0.5, 9.5, 6.8, K5)
    cv.ell(dx + 1, dy + 1, 7.5, 5.2, K4)
    cv.ell(dx + 1, dy + 1, 4, 2.8, K3)
    for a in range(-6, 7):
        cv.p(dx + a, dy - 7 + abs(a) * 0.15, K9) if abs(a) < 7 else None
    # feed arm + horn
    hx, hy = dx + 1 - sway, dy - 1
    cv.line(dx - 7, dy + 5, hx, hy, K3)
    cv.line(dx + 8, dy + 5, hx, hy, K3)
    cv.r(hx - 1, hy - 1, 3, 3, OUT)
    lit = t % 4 != 3
    cv.p(hx, hy, PK[4] if lit else PK[2], glow=lit, off=PK[2])
    # antenna mast with beacon
    cv.vl(20, 4, 18, OUT)
    cv.vl(21, 4, 18, K6)
    cv.vl(22, 5, 17, OUT)
    cv.r(19, 22, 5, 2, OUT)
    beacon = t % 4 == 0
    cv.r(20, 2, 2, 2, RD[3] if beacon else RD[1], glow=beacon, off=RD[1])
    cv.p(20, 2, RD[4] if beacon else RD[2], glow=beacon, off=RD[2])
    # front face
    vents(cv, 4, 28, 12, 1, dark=K1)
    cv.hl(4, 30, 12, K1)
    hazard(cv, 26, 28, 18, 2, a=PK[2])
    rivet(cv, 44, 2); rivet(cv, 18, 24)
    scuffs(cv, 23, 22, 22, 4, 3, 41, col=K6)
    return cv



# ------------------------------------------------------------------ WORKSHOP 48x30
def workshop(t):
    cv = Cv(48, 30)
    slab(cv, 0, 0, 48, 30, 5, top=K4, top_hi=K5, face=K3, lip=K4, face_lo=K2, cut=2)
    # pegboard with tools along the back wall
    cv.r(2, 2, 22, 9, OUT)
    cv.r(3, 3, 20, 7, K2)
    for i in range(0, 20, 3):
        for j in range(0, 7, 3):
            cv.p(4 + i, 4 + j, K1)
    cv.vl(5, 4, 5, K7); cv.r(4, 4, 3, 1, K8)            # hammer
    cv.vl(9, 4, 5, K6); cv.p(9, 3, K8)                   # screwdriver
    cv.r(9, 8, 1, 2, OR[2])
    cv.line(12, 4, 15, 8, K7); cv.line(15, 4, 12, 8, K7)  # pliers
    cv.r(18, 4, 4, 2, YE[2]); cv.hl(18, 4, 4, YE[3])     # tape
    cv.vl(20, 6, 3, K6)
    # long bench top
    cv.r(2, 12, 30, 9, OUT)
    cv.r(3, 13, 28, 5, C('#8a5a3a'))
    cv.hl(3, 13, 28, C('#b07a4c'))
    cv.hl(3, 17, 28, C('#5e3b28'))
    for k in (7, 15, 24):
        cv.p(k, 15, C('#6e4630'))
    cv.r(3, 18, 28, 2, K2)
    # vise on the bench
    cv.r(5, 10, 6, 4, OUT); cv.r(6, 11, 4, 2, K6); cv.hl(6, 11, 4, K8)
    cv.hl(4, 12, 1, K7)
    # half-built gadget on the bench
    cv.r(15, 14, 6, 3, OUT); cv.r(16, 14, 4, 2, K5); cv.p(17, 14, CY[3], glow=True, off=CY[1])
    cv.line(20, 16, 23, 15, RD[2]); cv.line(20, 16, 23, 16, YE[2])
    # bench grinder: spinning wheel + sparks when running
    cv.r(34, 9, 12, 12, OUT)
    cv.r(35, 10, 10, 10, K4); cv.hl(35, 10, 10, K6)
    cv.disc(40, 14, 4, OUT)
    cv.disc(40, 14, 3, K6)
    import math
    a = t / FRAMES * math.pi * 2
    for k in range(3):
        aa = a + k * 2.094
        cv.p(40 + round(math.cos(aa) * 2), 14 + round(math.sin(aa) * 2), K9)
    cv.p(40, 14, K2)
    rng = random.Random(t * 7 + 3)
    for k in range(3):
        sx = 36 - rng.randint(0, 4)
        sy = 16 + rng.randint(-2, 2)
        cv.p(sx, sy, YE[4] if k == 0 else OR[3], glow=True, off=T)
    # status lamp
    led(cv, 44, 4, OR, size=2, lit=t % 4 != 3)
    # front face
    vents(cv, 4, 25, 14, 1, dark=K1)
    hazard(cv, 28, 25, 16, 2, a=OR[2])
    rivet(cv, 2, 25); rivet(cv, 45, 25)
    scuffs(cv, 3, 13, 28, 4, 3, 17, col=C('#c08a58'))
    dust(cv, 0, 22, 48, 8, 0.12, 9)
    return cv


# ------------------------------------------------------------------ CHEM LAB 48x30
def lab(t):
    import math
    cv = Cv(48, 30)
    slab(cv, 0, 0, 48, 30, 5, top=K4, top_hi=K5, face=K3, lip=K4, face_lo=K2, cut=2)
    # fume hood on the left
    cv.r(2, 2, 16, 19, OUT)
    cv.r(3, 3, 14, 17, K2)
    cv.r(4, 4, 12, 10, C('#24404a'))
    cv.hl(4, 4, 12, C('#3c6a76'))
    cv.line(5, 13, 9, 5, C('#4e8c98'))
    cv.r(3, 15, 14, 1, K5)
    vents(cv, 4, 17, 12, 2, dark=K1, lip=K4)
    # flask inside the hood, bubbling
    cv.r(9, 7, 2, 2, K7)
    cv.disc(9.5, 11, 2.6, OUT)
    cv.disc(9.5, 11, 2, TE[3], glow=True, off=TE[1])
    b = (t * 2) % 6
    cv.p(9, 9 - b // 2, TE[4], glow=True, off=T) if b < 4 else None
    # counter with glassware
    cv.r(20, 12, 25, 9, OUT)
    cv.r(21, 13, 23, 5, K6); cv.hl(21, 13, 23, K8)
    cv.r(21, 18, 23, 2, K2)
    # tall cylinder (level pulses)
    cv.r(22, 4, 4, 10, OUT); cv.r(23, 5, 2, 8, C('#3a5560'))
    lv = 3 + [0, 1, 2, 3, 3, 2, 1, 0][t]
    cv.r(23, 13 - lv, 2, lv, GR[3], glow=True, off=GR[1])
    # round-bottom flask on a burner
    cv.r(29, 5, 2, 3, K7)
    cv.disc(30, 10, 3.4, OUT)
    cv.disc(30, 10, 2.6, PK[3], glow=True, off=PK[1])
    cv.p(29, 9, PK[4], glow=True, off=PK[2])
    fl = t % 2
    cv.p(30, 14, OR[3 + fl], glow=True, off=OR[1])
    cv.p(29 + fl, 15, YE[3], glow=True, off=YE[1])
    # coil condenser running to a beaker
    for k in range(6):
        cv.p(33 + k, 6 + (k % 2), C('#6fb6c4'))
    cv.line(39, 7, 41, 11, C('#6fb6c4'))
    cv.r(39, 11, 5, 4, OUT); cv.r(40, 12, 3, 2, YE[2], glow=False)
    drip = t % 4
    if drip < 3:
        cv.p(41, 8 + drip, YE[4], glow=True, off=T)
    # rack of test tubes
    for k, r_ in enumerate((CY, GR, VI)):
        cv.r(34 + k * 3, 14, 2, 4, OUT); cv.p(34 + k * 3, 16, r_[3], glow=True, off=r_[1]); cv.p(34 + k * 3, 17, r_[2])
    cv.hl(33, 18, 9, K4)
    led(cv, 44, 4, TE, size=2, lit=t % 4 != 2)
    vents(cv, 4, 25, 12, 1, dark=K1)
    hazard(cv, 26, 25, 18, 2, a=TE[2])
    rivet(cv, 2, 25); rivet(cv, 45, 25)
    dust(cv, 0, 22, 48, 8, 0.12, 11)
    return cv


# ------------------------------------------------------------------ SOLAR SPLITTER 32x32
def splitter(t):
    cv = Cv(32, 32)
    slab(cv, 2, 2, 28, 28, 5, top=K4, top_hi=K6, face=K3, lip=K4, face_lo=K2, cut=2)
    # input port (left, yellow) and two outputs (right, green)
    cv.r(0, 13, 4, 5, OUT); cv.r(1, 14, 3, 3, K6); cv.p(1, 15, YE[3], glow=True, off=YE[1])
    for y in (7, 19):
        cv.r(28, y, 4, 5, OUT); cv.r(28, y + 1, 3, 3, K6); cv.p(30, y + 2, GR[3], glow=True, off=GR[1])
    # copper bus bars on the lid
    cv.hl(4, 15, 9, OR[2]); cv.hl(4, 16, 9, OR[1])
    cv.line(19, 15, 27, 9, OR[2]); cv.line(19, 16, 27, 10, OR[1])
    cv.line(19, 15, 27, 21, OR[2]); cv.line(19, 16, 27, 22, OR[1])
    # central core with a sweeping light
    cv.disc(16, 15.5, 5.5, OUT)
    cv.disc(16, 15.5, 4.5, K2)
    cv.disc(16, 15.5, 3, YE[2], glow=True, off=K3)
    import math
    a = t / FRAMES * math.pi * 2
    cv.p(16 + round(math.cos(a) * 4), 15 + round(math.sin(a) * 4), YE[4], glow=True, off=K2)
    cv.p(16, 15, YE[4], glow=True, off=K4)
    # power travelling along the bus bars
    k = t % 4
    cv.p(5 + k * 2, 15, YE[4], glow=True, off=OR[2])
    cv.p(20 + k * 2, 14 - k * 1.5 + 1, YE[4], glow=True, off=OR[2])
    cv.p(20 + k * 2, 16 + k * 1.5, YE[4], glow=True, off=OR[2])
    rivet(cv, 4, 4); rivet(cv, 26, 4); rivet(cv, 4, 22); rivet(cv, 26, 22)
    vents(cv, 7, 26, 18, 1, dark=K1)
    return cv


def chest(t):
    cv = Cv(32, 24)
    slab(cv, 0, 1, 32, 23, 9, top=K4, top_hi=K6, face=K3, lip=K5, face_lo=K2, cut=2)
    # lid: two pressed panels and a hinge line
    for x in (3, 17):
        cv.r(x, 3, 12, 8, K3); cv.hl(x, 3, 12, K2); cv.vl(x, 3, 8, K2); cv.hl(x, 10, 12, K5)
        cv.hl(x + 2, 6, 8, K4)
    # orange straps run over the lid and down the front
    for x in (6, 23):
        cv.r(x, 1, 3, 22, OR[1]); cv.vl(x, 2, 20, OR[2]); cv.p(x + 1, 4, K8); cv.p(x + 1, 20, K8)
    # latch with a small light that blinks
    cv.r(13, 12, 6, 7, OUT); cv.r(14, 13, 4, 5, K6); cv.hl(14, 13, 4, K8)
    cv.r(15, 15, 2, 2, GR[3] if t % 8 < 5 else GR[2], glow=True, off=GR[1])
    rivet(cv, 2, 20); rivet(cv, 29, 20)
    return cv


# ------------------------------------------------------------------ overlays
def damage(w, h, seed):
    """Scorch marks, cracks and a bent panel; drawn over the sprite while broken."""
    cv = Cv(w, h)
    rng = random.Random(seed)
    for _ in range(max(2, w * h // 500)):
        cx, cy = rng.randrange(4, w - 4), rng.randrange(4, h - 6)
        rad = rng.uniform(3, 6)
        for j in range(int(cy - rad), int(cy + rad) + 1):
            for i in range(int(cx - rad), int(cx + rad) + 1):
                d = ((i - cx) ** 2 + (j - cy) ** 2) ** 0.5 / rad
                if d < 1 and rng.random() < (1.1 - d):
                    cv.p(i, j, C('#0a0607', 200) if d < 0.5 else C('#2a1712', 150))
    for _ in range(max(2, w // 14)):
        x, y = rng.randrange(2, w - 2), rng.randrange(2, h - 4)
        for k in range(rng.randint(5, 12)):
            cv.p(x, y, C('#06070b', 230))
            if rng.random() < 0.3:
                cv.p(x + 1, y, C('#5a5e70', 200))
            x += rng.choice((-1, 0, 1))
            y += rng.choice((0, 1, 1))
    for _ in range(2):
        x, y = rng.randrange(3, w - 6), rng.randrange(3, h - 6)
        cv.p(x, y, OR[3]); cv.p(x + 1, y, OR[2])
    return cv


def icons():
    """warning triangle + 'no power' plug, 2 frames each (blink)."""
    out = []
    for f in range(2):
        cv = Cv(11, 10)
        tri = [(5, 0), (10, 9), (0, 9)]
        cv.poly([(5.5, -0.5), (11, 10), (0, 10)], OUT)
        cv.poly([(5.5, 1.2), (9.6, 9), (1.4, 9)], RD[3] if f == 0 else RD[2])
        cv.vl(5, 3, 3, C('#fff4ea')); cv.p(5, 7, C('#fff4ea'))
        out.append(cv)
    for f in range(2):
        cv = Cv(11, 10)
        bolt = [(6, 0), (2, 5), (5, 5), (4, 9), (9, 3), (6, 3), (7, 0)]
        cv.poly([(p[0], p[1]) for p in bolt], YE[3] if f == 0 else YE[2])
        cv.outline(OUT)
        cv.line(0, 0, 10, 9, RD[3])
        out.append(cv)
    return out


def preview(sheets):
    """contact sheet for eyeballing, 4x."""
    pad = 6
    W = sum(s.width for s in sheets) // FRAMES * 1 + pad * len(sheets) + 400
    rows = []
    from PIL import Image
    tot_w = max(s.width for s in sheets) + pad * 2
    tot_h = sum(s.height + pad for s in sheets) + pad
    img = Image.new('RGBA', (tot_w, tot_h), (205, 122, 135, 255))
    y = pad
    for s in sheets:
        img.paste(s, (pad, y), s)
        y += s.height + pad
    return img


if __name__ == '__main__':
    os.makedirs(OUTDIR, exist_ok=True)
    made = []
    for name, fn, seed in (('solar', solar, 1), ('reactor', reactor, 2), ('life', life, 3),
                           ('thermal', thermal, 4), ('shield', shield, 5), ('comms', comms, 6),
                           ('workshop', workshop, 7), ('lab', lab, 8), ('splitter', splitter, 9), ('chest', chest, 10)):
        frames = [fn(t) for t in range(FRAMES)]
        base = sheet([frames], os.path.join(OUTDIR, name))
        dmg = damage(frames[0].w, frames[0].h, seed)
        dmg.im.save(os.path.join(OUTDIR, name + '_dmg.png'))
        made.append(base)
    ic = icons()
    sheet([ic], os.path.join(OUTDIR, 'icons'))
    if len(sys.argv) > 1:
        p = preview(made)
        p = p.resize((p.width * 3, p.height * 3), 0)
        p.save(sys.argv[1])
    print('ok')
