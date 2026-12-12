"""Hand-placed pixel art for the late-game hazards and the field journal.

Run:  python3 tools/art/hazards.py [preview.png]
Writes sprites/hazards/*.png. Same rules as modules.py: one art pixel = 4 world units,
light from the top-left, 1px dark outline, a separate _glow layer for anything that burns
or lights up (the game draws it again with an HDR modulate so it blooms in the dark base).

  meteor.png / meteor_glow.png    4 tumble frames, 16x16, molten leading edge (bottom-left)
  fire.png                         6 frames, 10x14 flame tongue (all glow)
  crater.png / crater_glow.png     28x16 scorched impact crater on the station floor
  breaker.png / breaker_glow.png   2 frames (FAULT / OK), 22x30 outdoor breaker cabinet
  journal.png                      14x11 field notebook + pencil resting on the bench
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(__file__))
from px import *  # noqa

OUTDIR = os.path.join(os.path.dirname(__file__), '..', '..', 'sprites', 'hazards')

# floor-matched scorch tones (the station floor is a dusty mauve plate)
SC = ramp('#120a14', '#1f121f', '#2e1b29', '#4a2c3c', '#6e4458')
PLATE = ramp('#5b3b4d', '#8a5a6a', '#b37d86', '#d6a3a6')
CANVAS = ramp('#24221a', '#35322a', '#45402f', '#5b5540')
PAPER = ramp('#b9ab8f', '#e8dcc4', '#fff4dc')


def strip(frames, name, layer='im'):
    from PIL import Image
    w, h = frames[0].w, frames[0].h
    img = Image.new('RGBA', (w * len(frames), h), T)
    for i, f in enumerate(frames):
        img.paste(getattr(f, layer), (i * w, 0))
    img.save(os.path.join(OUTDIR, name + '.png'))
    return img


# ------------------------------------------------------------------ meteor
def meteor(frame):
    cv = Cv(16, 16)
    rng = random.Random(7)
    radii = [5.6 + rng.uniform(-1.2, 0.9) for _ in range(9)]
    rot = frame * math.pi / 8.0
    cx, cy = 7.5, 7.5

    def radius(a):
        a = (a - rot) % (2 * math.pi)
        k = a / (2 * math.pi) * 9
        i = int(k)
        f = k - i
        return radii[i % 9] * (1 - f) + radii[(i + 1) % 9] * f

    body = []
    for j in range(16):
        for i in range(16):
            dx, dy = i + 0.5 - cx, j + 0.5 - cy
            if math.hypot(dx, dy) <= radius(math.atan2(dy, dx)):
                body.append((i, j))
    lead = (-0.7071, 0.7071)  # it falls toward the bottom-left
    for i, j in body:
        dx, dy = i + 0.5 - cx, j + 0.5 - cy
        d = math.hypot(dx, dy) or 1.0
        light = -(dx + dy) / d          # top-left lit
        c = K3
        if light > 0.55:
            c = K5
        elif light > 0.1:
            c = K4
        elif light < -0.6:
            c = K2
        cv.p(i, j, c)
    # pits / craters on the rock
    for k in range(3):
        a = rot * 1.0 + k * 2.1
        px_, py_ = cx + math.cos(a) * 2.6, cy + math.sin(a) * 2.6
        if (int(px_), int(py_)) in body:
            cv.p(px_, py_, K1)
            cv.p(px_ + 1, py_, K2)
    # molten cracks (glow)
    for k in range(2):
        a = rot + 0.9 + k * 2.6
        for s in range(4):
            x = cx + math.cos(a) * s * 1.1 + math.sin(s + k) * 0.6
            y = cy + math.sin(a) * s * 1.1
            if (int(x), int(y)) in body:
                cv.p(x, y, OR[3] if s < 3 else OR[2], glow=True, off=RD[1])
    # heated leading rim
    bset = set(body)
    for i, j in body:
        edge = any((i + dx, j + dy) not in bset for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
        dx, dy = i + 0.5 - cx, j + 0.5 - cy
        d = math.hypot(dx, dy) or 1.0
        lk = (dx * lead[0] + dy * lead[1]) / d
        if edge and lk > 0.25:
            cv.p(i, j, YE[3] if lk > 0.75 else OR[3], glow=True, off=OR[1])
        elif lk > 0.55 and d > radius(math.atan2(dy, dx)) - 2.2:
            cv.p(i, j, OR[2], glow=True, off=RD[1])
    cv.outline(OUT)
    return cv


# ------------------------------------------------------------------ fire
def fire(frame):
    cv = Cv(10, 14)
    t = frame / 6.0 * 2 * math.pi
    for x in range(10):
        u = (x + 0.5 - 5.0) / 5.0
        h = (1 - u * u) * 11.5 + math.sin(t + x * 1.3) * 1.6 + math.sin(t * 2 + x * 0.7) * 0.9
        if abs(u) > 0.92:
            h *= 0.35
        top = 14 - max(0.0, h)
        for y in range(14):
            if y + 0.5 >= top:
                k = (y + 0.5 - top) / max(1.0, 14 - top)   # 0 at the tip, 1 at the base
                inner = (1 - abs(u)) * k
                if inner > 0.62:
                    c = YE[4]
                elif inner > 0.42:
                    c = YE[3]
                elif inner > 0.2 or k > 0.75:
                    c = OR[3]
                else:
                    c = RD[3] if k > 0.2 else RD[2]
                cv.p(x, y, c)
    # one detached ember above
    ex = 3 + (frame * 2) % 5
    ey = 1 + (frame % 3)
    if cv.get(ex, ey)[3] == 0:
        cv.p(ex, ey, OR[3])
    return cv


# ------------------------------------------------------------------ crater
def crater():
    cv = Cv(28, 16)
    cx, cy = 13.5, 8.0
    rng = random.Random(3)
    for j in range(16):
        for i in range(28):
            dx, dy = (i + 0.5 - cx) / 13.0, (j + 0.5 - cy) / 7.0
            d = math.hypot(dx, dy) + math.sin(math.atan2(dy, dx) * 7) * 0.06 + rng.uniform(-0.04, 0.04)
            if d > 1.0:
                if d < 1.12 and rng.random() < 0.45:
                    cv.p(i, j, SC[2])          # soot speckle around the rim
                continue
            if d > 0.86:
                lit = (-(dx + dy)) > 0
                cv.p(i, j, PLATE[2] if lit else PLATE[0])   # torn, bent floor plate lip
            elif d > 0.7:
                cv.p(i, j, SC[3] if dy < 0 else SC[2])
            elif d > 0.4:
                cv.p(i, j, SC[1])
            else:
                cv.p(i, j, SC[0])
    # bent plate highlights on the top-left lip
    for i in range(6, 14):
        if cv.get(i, 1)[3] > 0:
            cv.p(i, 1, PLATE[3])
    # glowing fissures in the middle (glow layer)
    for k in range(5):
        a = k * 1.27 + 0.4
        for s in range(5):
            x = cx + math.cos(a) * s * 1.6
            y = cy + math.sin(a) * s * 0.85
            c = YE[3] if s == 0 else (OR[3] if s < 3 else RD[3])
            cv.p(x, y, c, glow=True, off=RD[1])
    cv.r(12, 7, 3, 2, YE[4], glow=True, off=OR[2])
    return cv


# ------------------------------------------------------------------ breaker pole
def breaker(ok):
    """Utility pole outside the base: crossarm with insulator (the cable to the base hangs off it),
    a weathered breaker box bolted to the pole, conduit down into a concrete footing."""
    cv = Cv(24, 56)
    cv.shade(5, 52, 16, 4, 110)                      # shadow on the sand
    cv.r(7, 50, 10, 4, K3); cv.hl(7, 50, 10, K5)     # concrete footing
    cv.frame(7, 50, 10, 4, OUT)
    cv.r(10, 4, 4, 47, K4)                           # pole
    cv.vl(10, 4, 47, K6); cv.vl(13, 4, 47, K2)
    cv.frame(9, 3, 6, 48, OUT)
    for y in (12, 40):                               # clamp bands
        cv.hl(9, y, 6, K2); cv.hl(9, y + 1, 6, K7)
    cv.r(1, 6, 22, 2, K3); cv.hl(1, 6, 22, K5)       # crossarm
    cv.frame(0, 5, 24, 4, OUT)
    cv.r(1, 3, 2, 3, C('#c9d6c4')); cv.p(1, 3, C('#eef6ea'))   # insulator (cable end)
    cv.r(21, 3, 2, 3, C('#c9d6c4')); cv.p(21, 3, C('#eef6ea'))
    bc = GR if ok else RD                            # beacon cap
    cv.r(10, 0, 4, 3, OUT)
    cv.r(11, 1, 2, 2, bc[3], glow=True, off=bc[1])
    cv.p(11, 1, bc[4], glow=True, off=bc[2])
    # breaker box bolted on the pole
    fy = slab(cv, 3, 15, 18, 22, 7, top=K5, top_hi=K6, face=K4, lip=K6, face_lo=K3)
    cv.r(5, 17, 14, 9, K3); cv.frame(5, 17, 14, 9, K2); cv.hl(6, 18, 12, K4)
    for n in range(3):
        x = 6 + n * 4
        cv.r(x, 19, 3, 6, OUT)
        if ok:
            cv.r(x, 19, 3, 2, K8); cv.hl(x, 19, 3, K9)
        else:
            cv.r(x, 23, 3, 2, K7); cv.hl(x, 23, 3, K8)
    for i in range(14):                              # hazard band
        cv.p(5 + i, fy + 1, YE[2] if (i // 2) % 2 == 0 else OUT)
    lamp = GR if ok else RD
    for n in range(3):
        cv.p(7 + n * 4, fy + 4, lamp[3], glow=True, off=lamp[1])
    for x, y in ((4, 16), (18, 16)):
        rivet(cv, x, y)
    cv.r(11, 37, 2, 13, K2); cv.vl(11, 37, 13, K4)   # conduit to the ground
    dust(cv, 7, 44, 10, 10, 0.25, 9)
    return cv


def dust(cv, x, y, w, h, density, seed):
    rng = random.Random(seed)
    cols = [C('#70322c'), C('#a04c36'), C('#cc6c46')]
    for j in range(h):
        for i in range(w):
            if rng.random() < density * (j / max(1, h)) and cv.get(x + i, y + j)[3] > 0:
                cv.p(x + i, y + j, rng.choice(cols))


def rivet(cv, x, y):
    cv.p(x, y, K8)
    cv.p(x + 1, y + 1, K2)


# ------------------------------------------------------------------ journal on the bench
def journal():
    cv = Cv(16, 11)
    cv.shade(2, 9, 13, 2, 90)
    # page block (side), then canvas cover
    cv.r(1, 2, 11, 8, PAPER[0])
    cv.hl(1, 9, 11, PAPER[0])
    cv.r(1, 1, 11, 8, CANVAS[2])
    cv.hl(1, 1, 11, CANVAS[3])
    cv.vl(1, 1, 8, CANVAS[3])
    cv.vl(3, 1, 8, CANVAS[1])            # hinge crease
    cv.r(5, 3, 5, 3, PAPER[1])          # taped paper label
    cv.hl(5, 3, 5, PAPER[2])
    cv.hl(6, 5, 3, C('#5b6f9a'))
    cv.vl(10, 1, 8, CANVAS[0])           # elastic strap
    cv.hl(1, 9, 11, PAPER[1])            # page edges
    cv.outline(OUT)
    # pencil next to it
    for k in range(5):
        cv.p(12 + (k // 2), 8 - k, YE[3])
    cv.p(14, 3, PK[3])
    cv.p(12, 9, K8)
    return cv


if __name__ == '__main__':
    os.makedirs(OUTDIR, exist_ok=True)
    mf = [meteor(i) for i in range(4)]
    strip(mf, 'meteor'); strip(mf, 'meteor_glow', 'gl')
    ff = [fire(i) for i in range(6)]
    strip(ff, 'fire')
    cr = crater()
    strip([cr], 'crater'); strip([cr], 'crater_glow', 'gl')
    bk = [breaker(False), breaker(True)]
    strip(bk, 'breaker'); strip(bk, 'breaker_glow', 'gl')
    strip([journal()], 'journal')
    if len(sys.argv) > 1:
        from PIL import Image
        parts = ['meteor', 'fire', 'crater', 'breaker', 'journal']
        ims = [Image.open(os.path.join(OUTDIR, p + '.png')) for p in parts]
        W = max(i.width for i in ims) + 8
        H = sum(i.height + 4 for i in ims) + 4
        sheet = Image.new('RGBA', (W, H), (178, 125, 134, 255))
        y = 4
        for im in ims:
            sheet.paste(im, (4, y), im)
            y += im.height + 4
        sheet.resize((W * 8, H * 8), 0).save(sys.argv[1])
    print('ok')
