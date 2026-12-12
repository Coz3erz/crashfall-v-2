"""Generates the game's small synth sound effects as 16-bit WAVs.

Run:  python3 tools/audio/sfx.py
Writes into sounds/sfx/gen/. Everything is plain additive / subtractive synthesis
(square, triangle, filtered noise) so the sounds sit with the pixel art instead of
sounding like stock trailer whooshes.
"""
import os
import wave

import numpy as np

SR = 22050
OUT = os.path.join(os.path.dirname(__file__), '..', '..', 'sounds', 'sfx', 'gen')
rng = np.random.default_rng(7)


def t_(dur):
    return np.arange(int(SR * dur)) / SR


def env(n, a=0.005, d=0.1, s=0.0, r=0.05, sus_t=0.0):
    """ADSR envelope of length n samples."""
    ai, di, si, ri = int(a * SR), int(d * SR), int(sus_t * SR), int(r * SR)
    e = np.concatenate([np.linspace(0, 1, max(ai, 1)), np.linspace(1, s, max(di, 1)),
                        np.full(si, s), np.linspace(s, 0, max(ri, 1))])
    if len(e) < n:
        e = np.concatenate([e, np.zeros(n - len(e))])
    return e[:n]


def sq(f, dur, duty=0.5):
    ph = np.cumsum(np.full(int(SR * dur), f) if np.isscalar(f) else f) / SR
    return np.where((ph % 1.0) < duty, 1.0, -1.0)


def tri(f, dur):
    ph = np.cumsum(np.full(int(SR * dur), f) if np.isscalar(f) else f) / SR
    return 2.0 * np.abs(2.0 * (ph % 1.0) - 1.0) - 1.0


def sine(f, dur):
    ph = np.cumsum(np.full(int(SR * dur), f) if np.isscalar(f) else f) / SR
    return np.sin(2 * np.pi * ph)


def noise(dur):
    return rng.uniform(-1, 1, int(SR * dur))


def lp(x, k):
    """one-pole low-pass, k in (0,1] (array or scalar)."""
    y = np.zeros_like(x)
    acc = 0.0
    ks = np.broadcast_to(k, x.shape)
    for i in range(len(x)):
        acc += ks[i] * (x[i] - acc)
        y[i] = acc
    return y


def hp(x, k):
    return x - lp(x, k)


def bp(x, lo, hi):
    return lp(hp(x, lo), hi)


def mixdown(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[:len(p)] += p
    return out


def at(x, sec, total=None):
    pad = np.zeros(int(sec * SR))
    y = np.concatenate([pad, x])
    if total:
        n = int(total * SR)
        y = np.concatenate([y, np.zeros(max(0, n - len(y)))])[:n]
    return y


def echo(x, delay=0.18, fb=0.35, taps=3):
    out = x.copy()
    d = int(delay * SR)
    out = np.concatenate([out, np.zeros(d * taps)])
    for k in range(1, taps + 1):
        out[d * k:d * k + len(x)] += x * (fb ** k)
    return out


def note(n):
    """MIDI note -> Hz"""
    return 440.0 * 2 ** ((n - 69) / 12.0)


def save(name, x, peak=0.85):
    x = np.asarray(x, dtype=np.float64)
    m = np.max(np.abs(x)) or 1.0
    x = x / m * peak
    fade = min(len(x), int(0.004 * SR))
    x[-fade:] *= np.linspace(1, 0, fade)
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((x * 32767).astype('<i2').tobytes())



def verb(x, size=0.35, mix=0.35):
    """cheap dark reverb: several low-passed feedback echoes."""
    out = np.concatenate([x, np.zeros(int(SR * size * 6))])
    wet = np.zeros_like(out)
    for d, g in ((0.031, .6), (0.047, .5), (0.067, .45), (0.089, .4), (0.113, .33)):
        y = echo(x, d * size * 6, 0.55, 6)
        wet[:len(y)] += lp(y, 0.25) * g
    return out * (1 - mix) + wet * mix


def drone(f, dur, det=0.6, vol=1.0):
    tt = t_(dur)
    w = sine(f, dur) + 0.6 * sine(f * 1.5 + det, dur) + 0.35 * tri(f * 0.5, dur)
    w *= 1 + 0.25 * np.sin(2 * np.pi * 0.7 * tt)
    return w * env(len(w), a=dur * 0.25, d=0.01, s=1.0, r=dur * 0.45, sus_t=dur * 0.3) * vol


def boom(dur=1.2, f0=70, f1=28, vol=1.0):
    tt = t_(dur)
    fr = f1 + (f0 - f1) * np.exp(-tt * 6)
    w = sine(fr, dur) + 0.4 * lp(noise(dur), 0.05)
    return w * np.exp(-tt * 3.2) * vol


def metal(f=180, dur=0.6, vol=1.0):
    tt = t_(dur)
    w = sum(sine(f * r, dur) * a for r, a in ((1, 1), (2.76, .6), (5.4, .4), (8.9, .25)))
    w += bp(noise(dur), 0.2, 0.6) * np.exp(-tt * 40) * 2
    return w * np.exp(-tt * 7) * vol


def hiss(dur, k=0.3, vol=1.0):
    return lp(noise(dur), k) * vol


def door_close():
    d = 1.4
    slide = bp(noise(0.9), 0.02, 0.15) * env(int(0.9 * SR), a=0.1, d=0.7, s=0.3, r=0.1)
    return verb(mixdown(slide * 0.6, at(boom(1.1, 90, 30), 0.85), at(metal(110, 0.8, 0.6), 0.85)), 0.5, 0.4)


def door_open():
    return verb(mixdown(metal(140, 0.4, 0.5), at(bp(noise(1.0), 0.02, 0.12) * env(int(SR), a=0.05, d=0.8, s=0.2, r=0.1) * 0.7, 0.1),
                        at(hiss(0.6, 0.6, 0.3) * env(int(0.6 * SR), a=0.01, d=0.5), 0.05)), 0.4, 0.35)


def sting_dawn():   # slow rising minor drone, uneasy second on top
    return verb(mixdown(drone(note(38), 3.2), drone(note(45), 3.2, vol=0.5), at(drone(note(46), 2.0, vol=0.35), 1.0),
                        boom(1.6, 60, 25, 0.8)), 0.7, 0.45)


def sting_clear():  # relief, but still cold: low fifth, no melody
    return verb(mixdown(drone(note(41), 2.6), drone(note(48), 2.6, vol=0.6), at(metal(220, 1.2, 0.25), 0.2)), 0.7, 0.45)


def sting_rescue():
    return verb(mixdown(drone(note(36), 4.0), at(drone(note(43), 3.0, vol=0.6), 0.6), at(drone(note(48), 2.4, vol=0.4), 1.3),
                        boom(2.0, 50, 22)), 0.8, 0.5)


def sting_fail():   # falling sub + dissonant cluster
    tt = t_(3.0)
    fall = sine(note(40) * np.exp(-tt * 0.35), 3.0) * env(len(tt), a=0.05, d=2.6, s=0.0, r=0.3)
    return verb(mixdown(fall, drone(note(41), 2.6, vol=0.5), drone(note(42), 2.6, vol=0.4), boom(2.2, 55, 20)), 0.8, 0.5)


def scratch():
    return verb(bp(noise(0.35), 0.1, 0.5) * env(int(0.35 * SR), a=0.01, d=0.3), 0.2, 0.2)


def banner_hit():
    return verb(mixdown(boom(1.0, 80, 30), metal(95, 0.9, 0.5)), 0.6, 0.4)


def klaxon():       # slow, low two-tone alarm through a muffled wall
    parts = []
    for i in range(3):
        f = note(50) if i % 2 == 0 else note(49)
        w = sq(f, 0.42, 0.5) * env(int(0.42 * SR), a=0.03, d=0.01, s=1, r=0.08, sus_t=0.3)
        parts.append(at(lp(w, 0.12), i * 0.5))
    return verb(mixdown(*parts), 0.5, 0.4)


def card_out():
    return verb(bp(noise(0.5), 0.01, 0.08) * env(int(0.5 * SR), a=0.02, d=0.45) , 0.4, 0.3)


def build_done():
    return verb(mixdown(metal(160, 0.6, 0.8), at(metal(120, 0.8, 0.6), 0.12), boom(0.6, 90, 40, 0.5)), 0.35, 0.3)


def repair_done():
    return verb(mixdown(metal(200, 0.5, 0.7), at(drone(note(45), 0.8, vol=0.4), 0.05)), 0.3, 0.3)


def ratchet():
    parts = [at(bp(noise(0.03), 0.3, 0.8) * np.exp(-t_(0.03) * 120), i * 0.05) for i in range(4)]
    return mixdown(*parts)


def weld():
    tt = t_(0.35)
    w = hp(noise(0.35), 0.4) * (0.5 + 0.5 * (np.random.default_rng(3).random(len(tt)) > 0.7))
    return w * env(len(w), a=0.01, d=0.3)


def power_on():
    tt = t_(0.9)
    hum = sine(50 + 70 * (1 - np.exp(-tt * 5)), 0.9) + 0.4 * sq(100 + 140 * (1 - np.exp(-tt * 5)), 0.9)
    return verb(mixdown(lp(hum, 0.2) * env(len(tt), a=0.2, d=0.6, s=0.3, r=0.1), metal(300, 0.15, 0.4)), 0.3, 0.3)


def power_off():
    tt = t_(1.0)
    hum = sine(120 * np.exp(-tt * 2.5) + 20, 1.0) + 0.3 * sq(240 * np.exp(-tt * 2.5) + 30, 1.0)
    return verb(lp(hum, 0.2) * env(len(tt), a=0.005, d=0.95), 0.3, 0.3)


def place():
    return verb(mixdown(boom(0.5, 110, 45, 0.9), metal(130, 0.35, 0.5)), 0.25, 0.25)


def timer_start():
    return verb(mixdown(metal(80, 1.0, 0.6), drone(note(38), 1.6, vol=0.6)), 0.5, 0.4)


def crate_whoosh():
    tt = t_(0.6)
    return bp(noise(0.6), 0.02 + 0.1 * tt, 0.2 + 0.3 * tt) * env(len(tt), a=0.25, d=0.35)


def crate_land():
    return verb(mixdown(boom(0.7, 70, 30), metal(90, 0.5, 0.4), hiss(0.5, 0.08, 0.4) * np.exp(-t_(0.5) * 6)), 0.3, 0.3)


def crate_open():
    return verb(mixdown(metal(170, 0.4, 0.6), at(hiss(0.6, 0.5, 0.4) * env(int(0.6 * SR), a=0.01, d=0.55), 0.05)), 0.3, 0.3)


def rover_hum():   # seamless-ish 2s loop
    d = 2.0
    w = lp(sq(55, d, 0.3), 0.08) + 0.5 * sine(110, d) + 0.25 * hiss(d, 0.05)
    return w


def unpowered():
    return mixdown(lp(sq(note(40), 0.14, 0.5), 0.15), at(lp(sq(note(39), 0.2, 0.5), 0.15), 0.16))


def ui_move():
    return lp(sq(note(52), 0.03, 0.5), 0.3) * np.exp(-t_(0.03) * 80)


def ui_select():
    return verb(mixdown(metal(240, 0.18, 0.5), lp(sq(note(45), 0.08, 0.5), 0.2) * 0.4), 0.15, 0.2)


def ui_back():
    return verb(lp(sq(note(40), 0.1, 0.5), 0.15) * env(int(0.1 * SR), a=0.003, d=0.09), 0.15, 0.2)


def ui_slide():
    tt = t_(0.35)
    return verb(bp(noise(0.35), 0.03, 0.12 + 0.2 * (1 - tt)) * env(len(tt), a=0.05, d=0.3), 0.2, 0.25)


# ---------------------------------------------------------------- hazards: meteorites
def rattle(n=7, seed=11):
    r = np.random.default_rng(seed)
    parts = []
    for i in range(n):
        d = 0.04 + r.random() * 0.05
        c = bp(noise(d), 0.15 + r.random() * 0.2, 0.6) * np.exp(-t_(d) * 70)
        parts.append(at(c * (0.4 + r.random() * 0.6), i * 0.06 + r.random() * 0.05))
    return mixdown(*parts)


def meteor_fall():   # ~1.1 s: thin descending whistle that thickens into a roar
    d = 1.15
    tt = t_(d)
    k = tt / d
    f = 1500 * np.exp(-tt * 1.7) + 170
    whistle = (sine(f, d) * 0.5 + 0.25 * tri(f * 0.5, d)) * (k ** 1.3)
    roar = lp(noise(d), 0.02 + 0.3 * k) * (k ** 2.2) * 1.8
    return verb(mixdown(whistle * 0.55, roar), 0.3, 0.25)


def meteor_impact():
    return verb(mixdown(boom(1.5, 100, 24, 1.3), metal(115, 0.7, 0.55),
                        at(hiss(1.0, 0.14, 0.7) * np.exp(-t_(1.0) * 3.5), 0.02),
                        at(rattle(), 0.1)), 0.5, 0.35)


def meteor_alarm():   # three short rising pulses, muffled through the hull
    parts = []
    for i, n in enumerate((52, 55, 59)):
        w = sq(note(n), 0.16, 0.5) * env(int(0.16 * SR), a=0.005, d=0.02, s=1, r=0.04, sus_t=0.1)
        parts.append(at(lp(w, 0.16), i * 0.2))
    return verb(mixdown(*parts), 0.4, 0.35)


def fire_loop():   # 2 s seamless crackle bed
    d = 2.0
    n = int(SR * d)
    bed = lp(noise(d), 0.035) * 1.6 + bp(noise(d), 0.08, 0.3) * 0.35
    bed *= 0.75 + 0.25 * np.sin(2 * np.pi * 1.5 * t_(d))
    r = np.random.default_rng(21)
    pops = np.zeros(n)
    for _ in range(26):
        pos = r.integers(0, n - 800)
        dd = 0.008 + r.random() * 0.02
        c = bp(noise(dd), 0.25, 0.9) * np.exp(-t_(dd) * 220) * (0.4 + r.random())
        pops[pos:pos + len(c)] += c
    x = bed + pops * 1.4
    fade = int(SR * 0.2)
    x[-fade:] = x[-fade:] * np.linspace(1, 0, fade) + x[:fade] * np.linspace(0, 1, fade)
    return x


def burn():   # hot sizzle when you step in fire
    tt = t_(0.55)
    s = hp(noise(0.55), 0.55) * env(len(tt), a=0.01, d=0.5) * (0.7 + 0.3 * np.sin(2 * np.pi * 37 * tt))
    return verb(mixdown(s, lp(noise(0.55), 0.06) * env(len(tt), a=0.02, d=0.4) * 0.8), 0.2, 0.2)


# ---------------------------------------------------------------- hazards: power outage
def outage():   # breaker trips: thunk, the hum dies, a far relay clicks
    d = 1.8
    tt = t_(d)
    fr = 180 * np.exp(-tt * 2.2) + 18
    whine = lp(sq(fr, d, 0.3), 0.15) * np.exp(-tt * 1.4) * 0.8 + sine(fr * 2, d) * np.exp(-tt * 2.0) * 0.3
    return verb(mixdown(boom(0.7, 80, 30, 1.0), metal(70, 0.6, 0.7), whine, at(metal(900, 0.08, 0.2), 1.2)), 0.6, 0.4)


def breaker_flip():
    return verb(mixdown(metal(210, 0.25, 0.8), boom(0.25, 140, 60, 0.6)), 0.15, 0.2)


def breaker_zap():
    tt = t_(0.4)
    buzz = sq(60 + 8 * np.sin(2 * np.pi * 30 * tt), 0.4, 0.5) * (np.random.default_rng(4).random(len(tt)) > 0.35)
    return verb(mixdown(lp(buzz, 0.4) * env(len(tt), a=0.002, d=0.38) * 0.7, hp(noise(0.4), 0.5) * env(len(tt), a=0.002, d=0.2) * 0.6), 0.2, 0.25)


def reboot():   # relays click in one by one, then the grid hums back up
    tt = t_(1.6)
    hum = sine(40 + 80 * (1 - np.exp(-np.maximum(tt - 0.45, 0) * 3)), 1.6) + 0.35 * sq(80 + 160 * (1 - np.exp(-np.maximum(tt - 0.45, 0) * 3)), 1.6)
    hum = lp(hum, 0.18) * np.clip((tt - 0.45) * 2, 0, 1) * env(len(tt), a=0.01, d=0.01, s=1, r=0.3, sus_t=1.2)
    clicks = mixdown(*[at(metal(500 + 200 * i, 0.07, 0.6), 0.12 * i) for i in range(3)])
    return verb(mixdown(clicks, hum * 0.8), 0.4, 0.3)


# ---------------------------------------------------------------- field journal
def scribble():   # pencil on paper
    tt = t_(0.32)
    strokes = 0.5 + 0.5 * np.abs(np.sin(2 * np.pi * 9 * tt + 1.3 * np.sin(2 * np.pi * 3 * tt)))
    return bp(noise(0.32), 0.25, 0.75) * strokes * env(len(tt), a=0.02, d=0.28) * 0.9


def journal_note():   # paper slides in, a soft cold two-note mark
    slide = bp(noise(0.3), 0.03, 0.25) * env(int(0.3 * SR), a=0.06, d=0.24)
    a = tri(note(57), 0.5) * env(int(0.5 * SR), a=0.004, d=0.45) * 0.35
    b = tri(note(64), 0.7) * env(int(0.7 * SR), a=0.004, d=0.65) * 0.3
    return verb(mixdown(slide, at(lp(a, 0.3), 0.12), at(lp(b, 0.3), 0.26)), 0.4, 0.35)


def secret():   # dev console unlock: four muffled square notes
    parts = [at(lp(sq(note(n), 0.09, 0.25), 0.25) * env(int(0.09 * SR), a=0.003, d=0.08), i * 0.07)
             for i, n in enumerate((57, 60, 64, 69))]
    return verb(mixdown(*parts), 0.3, 0.3)


def glass_shatter():   # helmet visor cracks: hard crack, burst, then shards tinkling down
    dur = 1.6
    crack = hp(noise(0.05), 0.6) * env(int(0.05 * SR), a=0.0005, d=0.045) * 2.5
    burst = bp(noise(0.5), 0.35, 0.95) * np.exp(-t_(0.5) * 9) * 1.4
    thump = boom(0.4, 120, 40, 0.8)
    r = np.random.default_rng(11)
    shards = []
    for i in range(46):
        t0 = 0.02 + r.exponential(0.22)
        f = r.uniform(2400, 7800)
        d = r.uniform(0.04, 0.16)
        tt = t_(d)
        w = (sine(f, d) + 0.5 * sine(f * 1.73, d)) * np.exp(-tt * r.uniform(30, 60)) * r.uniform(0.15, 0.5)
        shards.append(at(w, min(t0, dur - 0.2)))
    return verb(mixdown(crack, burst, thump, *shards), 0.35, 0.25)


if __name__ == '__main__':
    peaks = dict(weld=0.4, ratchet=0.45, ui_move=0.35, ui_select=0.5, ui_back=0.45, ui_slide=0.45, rover_hum=0.5, fire_loop=0.55, scribble=0.4, burn=0.6)
    for name in ('door_close door_open sting_dawn sting_clear sting_rescue sting_fail scratch banner_hit klaxon card_out '
                 'build_done repair_done ratchet weld power_on power_off place timer_start crate_whoosh crate_land '
                 'crate_open rover_hum unpowered ui_move ui_select ui_back ui_slide '
                 'meteor_fall meteor_impact meteor_alarm fire_loop burn outage breaker_flip breaker_zap reboot '
                 'scribble journal_note secret glass_shatter').split():
        save(name, globals()[name](), peaks.get(name, 0.7))
    print('ok')
