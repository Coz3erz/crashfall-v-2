"""Blast-door halves for the day / shop transition (tileable horizontally, 64 px wide).

Run:  python3 tools/art/door.py [preview.png]
Writes sprites/ui/door_top.png, door_bottom.png (+ _glow). Drawn at 4x (or more) on screen.
The top half has interlocking teeth on its lower edge, the bottom half the matching notches.
"""
import os
import random
import sys

sys.path.insert(0, os.path.dirname(__file__))
from px import *  # noqa
from PIL import Image

D = os.path.join(os.path.dirname(__file__), '..', '..', 'sprites', 'ui')
TW, TH = 64, 100
TEETH = 4           # tooth height in px
TOOTH_W = 8


def base_plate(cv, seed, flip):
    rng = random.Random(seed)
    # steel plate with two horizontal panel bands
    cv.r(0, 0, TW, TH, K3)
    for y in range(TH):
        for x in range(TW):
            if (x * 7 + y * 13 + seed) % 23 == 0:
                cv.p(x, y, K4)
            elif (x * 11 + y * 5 + seed) % 31 == 0:
                cv.p(x, y, K2)
    bands = (8, 40, 70) if not flip else (22, 52, 84)
    for by in bands:
        cv.hl(0, by, TW, K1)
        cv.hl(0, by + 1, TW, K5)
    # vertical seams every 32 px (offset per half so they don't line up)
    sx = 0 if not flip else 16
    for x in (sx, sx + 32):
        for y in range(TH):
            cv.p(x % TW, y, K1)
            cv.p((x + 1) % TW, y, K4)
    # rivets along the bands
    for by in bands:
        for x in range(4, TW, 8):
            cv.p(x, by - 2, K7)
            cv.p(x + 1, by - 1, K1)
            cv.p(x, by + 3, K7)
            cv.p(x + 1, by + 4, K1)
    # scratches / dents
    for _ in range(9):
        x, y = rng.randrange(TW), rng.randrange(TH - 20)
        ln = rng.randint(2, 6)
        for k in range(ln):
            cv.p((x + k) % TW, y + (k // 3), K6 if rng.random() < 0.6 else K5)
    for _ in range(3):
        x, y = rng.randrange(TW), rng.randrange(10, TH - 20)
        cv.p(x, y, K1); cv.p((x + 1) % TW, y, K2); cv.p(x, y + 1, K5)


def stencil(cv, x, y, txt, col):
    cv.text(x, y, txt, col)


def top_half():
    cv = Cv(TW, TH)
    base_plate(cv, 3, False)
    # big recessed panel with stencil
    cv.r(6, 14, 52, 20, K2)
    cv.hl(6, 14, 52, K1)
    cv.hl(6, 33, 52, K5)
    cv.vl(57, 14, 20, K4)
    stencil(cv, 10, 19, 'O2', K6)
    stencil(cv, 26, 19, 'HAB', C('#9a8a6a'))
    stencil(cv, 26, 26, 'X7', K5)
    # warning lamp housing (lights driven at runtime via glow)
    cv.r(48, 18, 6, 6, OUT)
    cv.r(49, 19, 4, 4, K5)
    cv.r(50, 20, 2, 2, YE[3], glow=True, off=YE[1])
    # hazard band above the teeth
    hy = TH - TEETH - 9
    cv.hl(0, hy - 1, TW, K1)
    for y in range(hy, hy + 7):
        for x in range(TW):
            cv.p(x, y, YE[2] if ((x + (y - hy)) // 4) % 2 == 0 else OUT)
    cv.hl(0, hy, TW, YE[3])
    cv.hl(0, hy + 7, TW, K1)
    cv.hl(0, hy + 8, TW, K4)
    # teeth
    ty = TH - TEETH
    for x in range(TW):
        tooth = (x // TOOTH_W) % 2 == 0
        if tooth:
            for y in range(ty, TH):
                cv.p(x, y, K4)
            cv.p(x, TH - 1, K2)
            if x % TOOTH_W == 0:
                cv.vl(x, ty, TEETH, K6)
            if x % TOOTH_W == TOOTH_W - 1:
                cv.vl(x, ty, TEETH, K1)
        else:
            for y in range(ty, TH):
                cv.p(x, y, T)
            cv.p(x, ty, K1)
    return cv


def bottom_half():
    cv = Cv(TW, TH)
    base_plate(cv, 8, True)
    # notches on the top edge (matching the top half's teeth)
    for x in range(TW):
        notch = (x // TOOTH_W) % 2 == 0
        if notch:
            for y in range(0, TEETH):
                cv.p(x, y, T)
            cv.p(x, TEETH, K1)
        else:
            for y in range(0, TEETH):
                cv.p(x, y, K5)
            cv.p(x, 0, K6)
    # hazard band
    hy = TEETH + 2
    for y in range(hy, hy + 7):
        for x in range(TW):
            cv.p(x, y, YE[2] if ((x - (y - hy)) // 4) % 2 == 0 else OUT)
    cv.hl(0, hy + 7, TW, K1)
    cv.hl(0, hy - 1, TW, K1)
    # grille + handle
    cv.r(8, 30, 22, 14, K1)
    for y in range(31, 43, 2):
        cv.hl(9, y, 20, K4)
    cv.r(40, 32, 16, 4, OUT)
    cv.r(41, 33, 14, 2, K6)
    cv.hl(41, 33, 14, K8)
    stencil(cv, 38, 46, 'SEC', K6)
    stencil(cv, 38, 53, '2', C('#9a8a6a'))
    # lamp
    cv.r(10, 58, 6, 6, OUT)
    cv.r(11, 59, 4, 4, K5)
    cv.r(12, 60, 2, 2, YE[3], glow=True, off=YE[1])
    # grime at the bottom
    rng = random.Random(4)
    for y in range(TH - 14, TH):
        for x in range(TW):
            if rng.random() < (y - (TH - 14)) / 30:
                cv.p(x, y, rng.choice((C('#70322c'), C('#4a2a2c'), K2)))
    return cv


if __name__ == '__main__':
    os.makedirs(D, exist_ok=True)
    top, bot = top_half(), bottom_half()
    top.im.save(os.path.join(D, 'door_top.png'))
    top.gl.save(os.path.join(D, 'door_top_glow.png'))
    bot.im.save(os.path.join(D, 'door_bottom.png'))
    bot.gl.save(os.path.join(D, 'door_bottom_glow.png'))
    if len(sys.argv) > 1:
        img = Image.new('RGBA', (TW * 5, 180), (0, 0, 0, 255))
        for i in range(5):
            img.alpha_composite(top.im, (i * TW, 90 - TH + 2))
            img.alpha_composite(bot.im, (i * TW, 90 - 2))
        img.resize((img.width * 4, img.height * 4), Image.NEAREST).save(sys.argv[1])
    print('ok')
