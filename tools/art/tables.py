"""The two big tables at the back of the base, in the same style/palette as bench.py.
48x30 art px each (192x120 world at 4x). Writes sprites/hazards/workshop.png and lab.png."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from px import *  # noqa

OUT = C('#331541'); DK = C('#43234d'); NAVY = C('#162841')
TOP = ramp('#b37fa1', '#cea3ad', '#e6c9c3', '#ffddcb')
FRONT = ramp('#5b3b4d', '#8a5a6a', '#b37fa1')
MINT = ramp('#569082', '#86c1a3', '#c9dab8')
WOOD = ramp('#5b3b2d', '#8a5a3a', '#b9814f', '#e2b07a')
STEEL = ramp('#262938', '#454b60', '#737b90', '#a5b0c2')
W, H = 48, 30


def base(cv, top_ramp, front_ramp):
    cv.r(2, H - 2, W - 4, 2, C('#000000', 70))             # floor shadow
    for x in (2, W - 5):                                    # legs
        cv.r(x, H - 5, 3, 4, DK)
        cv.vl(x, H - 5, 4, front_ramp[1])
    cv.hl(5, H - 3, W - 10, DK)                             # foot rail
    cv.r(1, 1, W - 2, 19, top_ramp[1])                      # top surface (3/4 view)
    cv.hl(1, 1, W - 2, top_ramp[3])
    cv.vl(1, 1, 19, top_ramp[2])
    cv.hl(1, 19, W - 2, top_ramp[0])
    cv.r(1, 20, W - 2, 5, front_ramp[1])                    # front apron
    cv.hl(1, 20, W - 2, front_ramp[2])
    cv.hl(1, 24, W - 2, front_ramp[0])


def workshop():
    cv = Cv(W, H)
    base(cv, WOOD, FRONT)
    for y in (5, 10, 15):                                   # plank seams
        cv.hl(2, y, W - 4, WOOD[0])
    for (x, y) in ((7, 3), (30, 8), (40, 13), (15, 17), (22, 12)):
        cv.hl(x, y, 2, WOOD[2])                             # grain
    # saw lying on the bench
    cv.r(5, 7, 10, 2, STEEL[2]); cv.hl(5, 7, 10, STEEL[3])
    for x in range(5, 15, 2): cv.p(x, 9, STEEL[1])
    cv.r(15, 6, 3, 4, WOOD[0]); cv.hl(15, 6, 3, WOOD[1])
    # hammer
    cv.r(22, 3, 2, 7, WOOD[0]); cv.r(20, 2, 6, 2, STEEL[1]); cv.hl(20, 2, 6, STEEL[3])
    # vise at the right edge
    cv.r(37, 2, 8, 5, STEEL[1]); cv.hl(37, 2, 8, STEEL[3]); cv.r(39, 4, 4, 1, STEEL[0])
    cv.hl(36, 7, 10, STEEL[2])
    # a couple of planks
    cv.r(27, 14, 12, 2, WOOD[2]); cv.hl(27, 14, 12, WOOD[3])
    cv.r(29, 16, 10, 2, WOOD[1]); cv.hl(29, 16, 10, WOOD[2])
    # drawers
    cv.frame(8, 21, 12, 4, FRONT[0]); cv.hl(12, 22, 4, MINT[1])
    cv.frame(28, 21, 12, 4, FRONT[0]); cv.hl(32, 22, 4, MINT[1])
    cv.outline(OUT)
    return cv


def lab():
    cv = Cv(W, H)
    base(cv, TOP, FRONT)
    cv.r(3, 3, W - 6, 15, TOP[2]); cv.frame(3, 3, W - 6, 15, TOP[0])   # white lab mat
    # rack of test tubes
    cv.r(6, 12, 12, 2, STEEL[1]); cv.hl(6, 12, 12, STEEL[3])
    for i, c in enumerate((RD[3], CY[3], YE[3], GR[3])):
        x = 7 + i * 3
        cv.r(x, 5, 2, 7, C('#e6f2ff')); cv.r(x, 8, 2, 4, c)
    # round flask in the middle over a burner
    cv.r(23, 3, 2, 3, C('#e6f2ff'))
    cv.disc(24, 9, 4, C('#e6f2ff'))
    cv.disc(24, 10, 3, GR[2], glow=True, off=GR[1])
    cv.p(22, 8, C('#ffffff'))
    cv.r(21, 14, 7, 2, STEEL[1]); cv.hl(22, 16, 5, OR[3], glow=True, off=OR[1])
    # beaker + coil on the right
    cv.r(33, 7, 5, 7, C('#e6f2ff')); cv.r(33, 10, 5, 4, CY[2]); cv.hl(33, 10, 5, CY[3])
    for y in range(5, 13, 2):
        cv.hl(40, y, 4, OR[2])
    cv.vl(44, 5, 8, OR[1])
    # cabinet doors
    cv.frame(6, 21, 16, 4, FRONT[0]); cv.p(20, 22, MINT[2])
    cv.frame(26, 21, 16, 4, FRONT[0]); cv.p(28, 22, MINT[2])
    cv.outline(OUT)
    return cv


if __name__ == '__main__':
    d = os.path.join(os.path.dirname(__file__), '..', '..', 'sprites', 'hazards')
    workshop().im.save(os.path.join(d, 'workshop.png'))
    lab().im.save(os.path.join(d, 'lab.png'))
