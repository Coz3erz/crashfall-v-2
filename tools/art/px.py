"""Tiny pixel-art canvas used to author the module / ship sprites.
Every sprite is drawn pixel by pixel on the same 4-world-units-per-pixel grid as the player.
A canvas keeps two layers: the base sprite and a 'glow' layer (lit LEDs, cores, coils)
that the game draws again with an HDR modulate so it shines through the dark ambient."""
from PIL import Image
import math

def C(h, a=255):
    h = h.lstrip('#')
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)

T = (0, 0, 0, 0)

# station steel (matches the space-station tileset objects)
OUT = C('#0c0e18')
K1 = C('#1b1d2b'); K2 = C('#262938'); K3 = C('#343849'); K4 = C('#454b60')
K5 = C('#596277'); K6 = C('#737b90'); K7 = C('#8b93a6'); K8 = C('#a5b0c2'); K9 = C('#cbd4e0')

def ramp(*hs):
    return [C(h) for h in hs]

CY = ramp('#10303d', '#1c5868', '#2b8e9e', '#5fd8e4', '#d2fcff')
YE = ramp('#47300f', '#86591a', '#d0972a', '#f5cf55', '#fff1b2')
RD = ramp('#3a0f1e', '#76202f', '#c03838', '#ff6655', '#ffc4b4')
GR = ramp('#103522', '#1e673a', '#34a457', '#7bef88', '#d2ffd6')
OR = ramp('#3a1710', '#772b17', '#c64f1d', '#ff8b2e', '#ffd88e')
TE = ramp('#0e3533', '#185f58', '#25a08c', '#5de8c6', '#ccfff0')
VI = ramp('#20153e', '#3c2a76', '#6948c6', '#a98bff', '#e4daff')
PK = ramp('#39102f', '#6c1e50', '#b6377a', '#ff73b3', '#ffd2e7')
SB = ramp('#111a3f', '#1c2b6c', '#2b44a2', '#4d76de', '#a9c9ff')

TINY = {  # 3x5 font for stencilled labels
    'O': ["111", "101", "101", "101", "111"], '2': ["111", "001", "111", "100", "111"],
    'A': ["010", "101", "111", "101", "101"], 'R': ["110", "101", "110", "101", "101"],
    'E': ["111", "100", "110", "100", "111"], 'S': ["111", "100", "111", "001", "111"],
    '7': ["111", "001", "010", "010", "010"], '-': ["000", "000", "111", "000", "000"],
    'H': ["101", "101", "111", "101", "101"], 'T': ["111", "010", "010", "010", "010"],
    'C': ["111", "100", "100", "100", "111"], 'X': ["101", "101", "010", "101", "101"],
    'B': ["110", "101", "110", "101", "110"], '1': ["010", "110", "010", "010", "111"],
}


class Cv:
    def __init__(s, w, h):
        s.w, s.h = w, h
        s.im = Image.new('RGBA', (w, h), T)
        s.gl = Image.new('RGBA', (w, h), T)
        s.tn = Image.new('RGBA', (w, h), T)
        s.a = s.im.load()
        s.g = s.gl.load()
        s.t = s.tn.load()

    def ok(s, x, y):
        return 0 <= x < s.w and 0 <= y < s.h

    def p(s, x, y, c, glow=False, off=None, tint=False):
        """glow: base gets the unlit colour (off or auto-dimmed), glow layer gets c.
        tint: same, but the tint layer stores c's brightness so the game can colour it."""
        x, y = int(x), int(y)
        if c is None or not s.ok(x, y):
            return
        if glow or tint:
            s.a[x, y] = off if off is not None else dim(c)
            s.g[x, y] = c if glow else T
            if tint:
                l = int(0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2])
                s.t[x, y] = (l, l, l, c[3])
            else:
                s.t[x, y] = T
        else:
            s.a[x, y] = c
            s.g[x, y] = T
            s.t[x, y] = T

    def get(s, x, y):
        return s.a[int(x), int(y)] if s.ok(x, y) else T

    def r(s, x, y, w, h, c, glow=False, off=None, tint=False):
        for j in range(int(y), int(y + h)):
            for i in range(int(x), int(x + w)):
                s.p(i, j, c, glow, off, tint)

    def hl(s, x, y, w, c, glow=False, off=None, tint=False):
        s.r(x, y, w, 1, c, glow, off, tint)

    def vl(s, x, y, h, c, glow=False, off=None, tint=False):
        s.r(x, y, 1, h, c, glow, off, tint)

    def frame(s, x, y, w, h, c):
        s.hl(x, y, w, c); s.hl(x, y + h - 1, w, c)
        s.vl(x, y, h, c); s.vl(x + w - 1, y, h, c)

    def disc(s, cx, cy, rad, c, glow=False, off=None, tint=False):
        for j in range(int(cy - rad - 1), int(cy + rad + 2)):
            for i in range(int(cx - rad - 1), int(cx + rad + 2)):
                if (i + 0.5 - cx) ** 2 + (j + 0.5 - cy) ** 2 <= rad * rad:
                    s.p(i, j, c, glow, off, tint)

    def ell(s, cx, cy, rx, ry, c, glow=False, off=None, tint=False):
        for j in range(int(cy - ry - 1), int(cy + ry + 2)):
            for i in range(int(cx - rx - 1), int(cx + rx + 2)):
                if ((i + 0.5 - cx) / rx) ** 2 + ((j + 0.5 - cy) / ry) ** 2 <= 1.0:
                    s.p(i, j, c, glow, off, tint)

    def poly(s, pts, c, glow=False, off=None, tint=False):
        xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
        for j in range(int(min(ys)) - 1, int(max(ys)) + 2):
            for i in range(int(min(xs)) - 1, int(max(xs)) + 2):
                if inside(pts, i + 0.5, j + 0.5):
                    s.p(i, j, c, glow, off, tint)

    def line(s, x0, y0, x1, y1, c, glow=False, off=None, tint=False):
        x0, y0, x1, y1 = int(x0), int(y0), int(x1), int(y1)
        dx = abs(x1 - x0); dy = -abs(y1 - y0)
        sx = 1 if x0 < x1 else -1; sy = 1 if y0 < y1 else -1
        e = dx + dy
        while True:
            s.p(x0, y0, c, glow, off, tint)
            if x0 == x1 and y0 == y1:
                break
            e2 = 2 * e
            if e2 >= dy:
                e += dy; x0 += sx
            if e2 <= dx:
                e += dx; y0 += sy

    def outline(s, c, src=None):
        """1px outline around every opaque pixel (drawn into transparent neighbours)."""
        src = src or s
        add = []
        for j in range(s.h):
            for i in range(s.w):
                if src.get(i, j)[3] == 0:
                    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        if src.get(i + dx, j + dy)[3] > 0:
                            add.append((i, j)); break
        for i, j in add:
            s.p(i, j, c)

    def text(s, x, y, txt, c, glow=False):
        for ch in txt:
            g = TINY.get(ch)
            if g:
                for j, row in enumerate(g):
                    for i, b in enumerate(row):
                        if b == '1':
                            s.p(x + i, y + j, c, glow)
            x += 4

    def shade(s, x, y, w, h, a):
        """Translucent black over whatever is there (cast shadow)."""
        for j in range(int(y), int(y + h)):
            for i in range(int(x), int(x + w)):
                if s.ok(i, j):
                    c = s.a[i, j]
                    if c[3] == 0:
                        s.a[i, j] = (0, 0, 0, a)
                    else:
                        k = a / 255.0 * 0.6
                        s.a[i, j] = mix(c, (0, 0, 0, 255), k)

    def corners(s, x, y, w, h, n=1):
        for k in range(n):
            for (cx, cy, dx, dy) in ((x, y, 1, 1), (x + w - 1, y, -1, 1), (x, y + h - 1, 1, -1), (x + w - 1, y + h - 1, -1, -1)):
                for t in range(n - k):
                    s.p(cx + dx * t, cy + dy * k, T)


def mix(a, b, k):
    return tuple(int(a[i] + (b[i] - a[i]) * k) for i in range(3)) + (a[3],)


def dim(c):
    return mix(c, (27, 29, 43, 255), 0.62)


def inside(pts, x, y):
    n = len(pts); c = False; j = n - 1
    for i in range(n):
        xi, yi = pts[i]; xj, yj = pts[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi + 1e-9) + xi:
            c = not c
        j = i
    return c


def slab(cv, x, y, w, h, front, top=K6, top_hi=K7, face=K4, lip=K5, face_lo=K3, edge=OUT, cut=1):
    """A 3/4-view box: lit top face, a lip, then the darker front face. Rounded by cut corners."""
    cv.r(x, y, w, h, edge)
    cv.r(x + 1, y + 1, w - 2, h - 2 - front, top)
    cv.hl(x + 1, y + 1, w - 2, top_hi)
    cv.vl(x + 1, y + 1, h - 2 - front, top_hi)
    fy = y + h - 1 - front
    cv.r(x + 1, fy, w - 2, front, face)
    cv.hl(x + 1, fy, w - 2, lip)
    if front > 2:
        cv.hl(x + 1, y + h - 2, w - 2, face_lo)
    cv.corners(x, y, w, h, cut)
    return fy


def sheet(frames, path):
    """frames: list of rows, each a list of Cv. Writes <path>.png, <path>_glow.png, <path>_tint.png."""
    fw, fh = frames[0][0].w, frames[0][0].h
    cols = max(len(r) for r in frames)
    out = {k: Image.new('RGBA', (fw * cols, fh * len(frames)), T) for k in ('', '_glow', '_tint')}
    for j, row in enumerate(frames):
        for i, f in enumerate(row):
            out[''].paste(f.im, (i * fw, j * fh))
            out['_glow'].paste(f.gl, (i * fw, j * fh))
            out['_tint'].paste(f.tn, (i * fw, j * fh))
    for k, im in out.items():
        if k == '' or im.getbbox() is not None:
            im.save(path + k + '.png')
    return out['']
