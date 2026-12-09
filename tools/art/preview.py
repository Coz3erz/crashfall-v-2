"""Compose base + tint(colour) + glow for frame f of each module, at 4x, on the floor colour."""
import sys, os
from PIL import Image, ImageChops
D = os.path.join(os.path.dirname(__file__), '..', '..', 'sprites', 'modules', 'pixel')
TINT = {'reactor': (90, 235, 255)}
def comp(name, frames, f, on=True):
    b = Image.open(f'{D}/{name}.png').convert('RGBA')
    fw = b.width // frames
    box = (f * fw, 0, (f + 1) * fw, b.height)
    img = b.crop(box)
    if on and os.path.exists(f'{D}/{name}_tint.png'):
        t = Image.open(f'{D}/{name}_tint.png').convert('RGBA').crop(box)
        col = Image.new('RGBA', t.size, TINT.get(name, (255, 255, 255)) + (255,))
        tc = ImageChops.multiply(t, col)
        img.alpha_composite(tc)
    if on and os.path.exists(f'{D}/{name}_glow.png'):
        g = Image.open(f'{D}/{name}_glow.png').convert('RGBA').crop(box)
        img.alpha_composite(g)
    return img
names = ['solar', 'reactor', 'life', 'thermal', 'shield', 'comms']
out = Image.new('RGBA', (64 * 6 + 70, 64 * 2 + 30), (179, 127, 161, 255))
x = 5
for n in names:
    a = comp(n, 8, 0, False); b = comp(n, 8, 2, True)
    out.alpha_composite(a, (x, 5)); out.alpha_composite(b, (x, 74))
    x += a.width + 8
out = out.resize((out.width * 3, out.height * 3), Image.NEAREST)
out.save(sys.argv[1])
