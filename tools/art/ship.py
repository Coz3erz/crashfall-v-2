"""Hand-built pixel art for the crashed ship (1 art px = 4 world units).
Run: python3 tools/art/ship.py  -> sprites/mars/ship_wreck.png
Geometry matches the hull consts in scripts/main scenes/ship.gd so collision lines up."""
import math, os, random
import numpy as np
from PIL import Image, ImageDraw

W, H = 240, 112
OX, OY = 170, 56                      # art px of the node origin (ART_ORIGIN in ship.gd)
S = 380.0 / 440.0 / 4.0               # ship units -> art px
FR_ROT, FR_OFF = -0.07, (14, -6)
RE_ROT, RE_OFF = 0.10, (-10, 8)
FRONT = [(-26,-60),(60,-70),(130,-52),(190,-22),(212,0),(190,22),(130,52),(60,70),(-26,60),(-12,42),(-34,28),(-14,10),(-32,-6),(-10,-24),(-30,-40)]
REAR = [(-62,-58),(-120,-66),(-190,-56),(-216,-40),(-216,40),(-190,56),(-120,66),(-62,58),(-44,38),(-66,22),(-42,4),(-64,-14),(-46,-32),(-66,-46)]
WING = [(-40,-60),(-85,-150),(-150,-175),(-172,-160),(-142,-100),(-112,-60)]
STUB = [(36,62),(12,100),(-6,94),(-10,112),(-24,62)]
GLASS = [(112,-20),(158,-12),(172,0),(158,12),(112,20),(96,0)]
rnd = random.Random(1337)

PAL = dict(out=(28,20,22), hull=(118,126,140), hull_hi=(168,176,188), hull_lo=(78,82,96), hull_dk=(52,54,64),
           stripe=(214,104,46), stripe_lo=(150,64,30), glass=(22,48,64), glass_hi=(110,190,230),
           soot=(40,30,30), hot=(255,150,60), hot2=(255,214,120), gouge=(58,26,18), dirt_hi=(166,84,50), dirt_lo=(96,44,26))

def tp(pts, rot, off):
    c, s = math.cos(rot), math.sin(rot)
    return [(OX + (x * c - y * s + off[0]) * S, OY + (x * s + y * c + off[1]) * S) for x, y in pts]

img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
d = ImageDraw.Draw(img)

# ---- ground: gouge trail (dithered, fades out behind), berms, nose dirt pile
for x in range(8, OX - 2):
    t = (x - 8) / (OX - 10)
    w = 2 + t * 7
    yc = OY + math.sin(x * 0.07) * 2 * (1 - t)
    for y in range(int(yc - w - 2), int(yc + w + 3)):
        dy = abs(y - yc)
        if dy <= w and (t > 0.35 or (x + y) % 2 == 0):
            if rnd.random() < 0.25 + t * 0.7:
                img.putpixel((x, y), PAL['gouge'] + (255,))
        elif dy <= w + 2 and rnd.random() < 0.5 * t:
            img.putpixel((x, y), (PAL['dirt_hi'] if y < yc else PAL['dirt_lo']) + (255,))
for i in range(40):
    x, y = OX + 52 + rnd.randint(-3, 8), OY + rnd.randint(-8, 8)
    img.putpixel((x, y), (PAL['dirt_hi'] if rnd.random() < 0.5 else PAL['dirt_lo']) + (255,))

# ---- hard drop shadow of the whole wreck (2px down-right, 50% black)
shadow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
sd = ImageDraw.Draw(shadow)
for pts, r, o in ((FRONT, FR_ROT, FR_OFF), (REAR, RE_ROT, RE_OFF), (WING, RE_ROT, RE_OFF), (STUB, FR_ROT, FR_OFF)):
    sd.polygon([(x + 3, y + 4) for x, y in tp(pts, r, o)], fill=(10, 4, 4, 120))
img.alpha_composite(shadow)

# ---- hull pieces: flat fill, then shade by local position (top-left light)
def piece(pts, rot, off, fill):
    layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(layer).polygon(tp(pts, rot, off), fill=fill + (255,))
    a = np.array(layer)
    m = a[..., 3] > 0
    ys, xs = np.nonzero(m)
    for y, x in zip(ys, xs):
        up = y == 0 or not m[y - 1, x]
        lf = x == 0 or not m[y, x - 1]
        dn = y == H - 1 or not m[y + 1, x]
        rt = x == W - 1 or not m[y, x + 1]
        if up or lf:
            a[y, x, :3] = PAL['hull_hi']
        elif dn or rt:
            a[y, x, :3] = PAL['hull_dk']
        elif y > ys.mean() + 3:
            a[y, x, :3] = PAL['hull_lo']
    img.alpha_composite(Image.fromarray(a))
    return m

piece(WING, RE_ROT, RE_OFF, PAL['hull_lo'])
piece(STUB, FR_ROT, FR_OFF, PAL['hull_lo'])
# exposed interior between halves
d.polygon(tp([(-72,-52),(-20,-54),(-20,54),(-72,50)], 0, (0, 0)), fill=(14, 12, 16, 255))
mr = piece(REAR, RE_ROT, RE_OFF, PAL['hull'])
mf = piece(FRONT, FR_ROT, FR_OFF, PAL['hull'])

# livery stripes, panel seams, cockpit
def line_in(p0, p1, col, rot, off, w=1):
    (x0, y0), (x1, y1) = tp([p0, p1], rot, off)
    d.line([(round(x0), round(y0)), (round(x1), round(y1))], fill=col + (255,), width=w)
for y in (-4, 4):
    line_in((-210, y), (-70, y), PAL['stripe'] if y < 0 else PAL['stripe_lo'], RE_ROT, RE_OFF)
    line_in((-8, y), (186, y), PAL['stripe'] if y < 0 else PAL['stripe_lo'], FR_ROT, FR_OFF)
for x in (-100, -150):
    line_in((x, -50), (x, 50), PAL['hull_lo'], RE_ROT, RE_OFF)
for x in (40, 96):
    line_in((x, -50), (x, 50), PAL['hull_lo'], FR_ROT, FR_OFF)
d.polygon(tp(GLASS, FR_ROT, FR_OFF), fill=PAL['glass'] + (255,), outline=PAL['out'] + (255,))
line_in((120, -12), (146, -8), PAL['glass_hi'], FR_ROT, FR_OFF)
line_in((150, -6), (160, 6), (200, 220, 230), FR_ROT, FR_OFF)   # crack
# engines (rear) with hot glow
for sgn in (-1, 1):
    ex, ey = tp([(-236, 26 * sgn)], RE_ROT, RE_OFF)[0]
    d.rectangle([ex - 4, ey - 3, ex + 1, ey + 3], fill=PAL['out'] + (255,))
    d.rectangle([ex - 3, ey - 2, ex, ey + 2], fill=PAL['hot'] + (255,))
    img.putpixel((int(ex - 2), int(ey)), PAL['hot2'] + (255,))
# torn edge glowing at the break
for pts, r, o in (([(-26,60),(-12,42),(-34,28),(-14,10),(-32,-6),(-10,-24),(-30,-40),(-26,-60)], FR_ROT, FR_OFF),
                  ([(-62,58),(-44,38),(-66,22),(-42,4),(-64,-14),(-46,-32),(-66,-46),(-62,-58)], RE_ROT, RE_OFF)):
    q = tp(pts, r, o)
    d.line([(round(x), round(y)) for x, y in q], fill=PAL['hot'] + (255,), width=1)
# rivets
for _ in range(26):
    x, y = rnd.randint(OX - 50, OX + 45), rnd.randint(OY - 14, OY + 14)
    if img.getpixel((x, y))[:3] == PAL['hull']:
        img.putpixel((x, y), PAL['hull_hi'] + (255,))
# soot: dithered dark patches on the hull
a = np.array(img)
for cx, cy, r in ((OX - 30, OY + 2, 7), (OX - 44, OY - 6, 5), (OX + 6, OY + 6, 5), (OX - 8, OY - 8, 4)):
    for y in range(cy - r, cy + r + 1):
        for x in range(cx - r, cx + r + 1):
            if (x - cx) ** 2 + (y - cy) ** 2 <= r * r and a[y, x, 3] and (x + y) % 2 == 0 and tuple(a[y, x, :3]) not in (PAL['glass'], PAL['hot']):
                a[y, x, :3] = PAL['soot']
img = Image.fromarray(a)
d = ImageDraw.Draw(img)
# debris chunks (2-5 px), each with a light and dark pixel
for i in range(26):
    ang = rnd.uniform(0, math.tau)
    dist = rnd.uniform(18, 44)
    x, y = int(OX - 10 + math.cos(ang) * dist * 1.2), int(OY + math.sin(ang) * dist * 0.75)
    w, h = rnd.randint(1, 4), rnd.randint(1, 3)
    d.rectangle([x, y, x + w, y + h], fill=PAL['hull_lo'] + (255,))
    img.putpixel((x, y), PAL['hull_hi'] + (255,))
    if w > 1 and y + h + 1 < H:
        d.line([(x + 1, y + h + 1), (x + w + 1, y + h + 1)], fill=(20, 8, 8, 140))
# 1px dark outline around everything solid (not around ground decals)
a = np.array(img)
solid = a[..., 3] > 200
hullish = solid & ~np.isin(a[..., :3].reshape(-1, 3).view([('', a.dtype)] * 3).ravel(),
                           np.array([PAL['gouge'], PAL['dirt_hi'], PAL['dirt_lo']], dtype=a.dtype).view([('', a.dtype)] * 3).ravel()).reshape(H, W)
edge = np.zeros_like(hullish)
for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
    edge |= np.roll(np.roll(hullish, dy, 0), dx, 1)
out = edge & ~hullish
a[out] = PAL['out'] + (255,)
img = Image.fromarray(a)
os.makedirs('sprites/mars', exist_ok=True)
img.save('sprites/mars/ship_wreck.png')
img.resize((W * 4, H * 4), Image.NEAREST).save('/tmp/shots/ship_art.png')
print('ok')
