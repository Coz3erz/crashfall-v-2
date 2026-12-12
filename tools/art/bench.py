"""Workbench the field journal lies on. 32x32 art px (128x128 world at 4x), 2x2 tiles; top is 22 px deep so the journal fits.
Writes sprites/hazards/bench.png. Palette taken from the station tileset."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from px import *  # noqa

OUT = C('#331541'); DK = C('#43234d'); NAVY = C('#162841')
TOP = ramp('#b37fa1', '#cea3ad', '#e6c9c3', '#ffddcb')
FRONT = ramp('#5b3b4d', '#8a5a6a', '#b37fa1')
MINT = ramp('#569082', '#86c1a3', '#c9dab8')


def bench():
    cv = Cv(32, 32)
    cv.r(2, 30, 28, 2, C('#000000', 70))                  # floor shadow
    for x in (2, 27):                                     # legs
        cv.r(x, 27, 3, 4, DK)
        cv.vl(x, 27, 4, FRONT[1])
    cv.hl(5, 29, 22, DK)                                  # foot rail
    cv.r(1, 1, 30, 21, TOP[1])                            # top surface (3/4 view)
    cv.hl(1, 1, 30, TOP[3])
    cv.vl(1, 1, 21, TOP[2])
    for y in (6, 11, 16):                                 # plank seams
        cv.hl(2, y, 28, TOP[0])
    for (x, y) in ((6, 3), (20, 8), (25, 13), (11, 19), (4, 14)):
        cv.hl(x, y, 2, TOP[2])                            # wear marks
    cv.hl(1, 21, 30, TOP[0])
    cv.r(1, 22, 30, 5, FRONT[1])                          # front apron + drawer
    cv.hl(1, 22, 30, FRONT[2])
    cv.frame(9, 23, 14, 4, FRONT[0])
    cv.hl(14, 24, 4, MINT[1])
    cv.hl(1, 26, 30, FRONT[0])
    cv.r(25, 3, 4, 4, MINT[1]); cv.hl(25, 3, 4, MINT[2]); cv.vl(29, 4, 2, MINT[0])   # mug
    cv.r(26, 4, 2, 1, NAVY)
    cv.p(23, 7, TOP[0]); cv.p(24, 8, TOP[0])              # coffee ring
    cv.outline(OUT)
    return cv


if __name__ == '__main__':
    d = os.path.join(os.path.dirname(__file__), '..', '..', 'sprites', 'hazards')
    bench().im.save(os.path.join(d, 'bench.png'))
