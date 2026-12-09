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


def chip(n, dur, vol=1.0, duty=0.25, kind='sq', vib=0.0):
    f = note(n)
    tt = t_(dur)
    fr = f * (1 + vib * np.sin(2 * np.pi * 5.5 * tt) * np.clip(tt * 3 - 0.3, 0, 1))
    w = sq(fr, dur, duty) if kind == 'sq' else tri(fr, dur)
    return w * env(len(w), a=0.004, d=dur * 0.6, s=0.35, r=dur * 0.35) * vol


# ------------------------------------------------------------------ blast door (shutter close / open)
def door_close():
    d = 0.62
    rumble = lp(noise(d), np.linspace(0.02, 0.18, int(SR * d))) * np.linspace(0.2, 1.0, int(SR * d)) ** 2 * 0.9
    servo = sq(np.linspace(110, 70, int(SR * d)), d, 0.3) * 0.08 * env(int(SR * d), a=0.05, d=0.5, s=0.4, r=0.05)
    slam_t = 0.5
    thud = sine(np.linspace(80, 38, int(SR * 0.45)), 0.45) * env(int(SR * 0.45), a=0.001, d=0.4, s=0, r=0.02) * 1.3
    clank = mixdown(*[sine(f, 0.4) * env(int(SR * 0.4), a=0.001, d=0.3 + i * 0.05) * a
                      for i, (f, a) in enumerate(((523, 0.25), (797, 0.18), (1240, 0.1), (1876, 0.06)))])
    grit = lp(noise(0.08), 0.5) * env(int(SR * 0.08), a=0.001, d=0.07) * 0.6
    return mixdown(rumble, servo, at(thud, slam_t), at(clank, slam_t), at(grit, slam_t))


def door_open():
    d = 0.9
    n = int(SR * d)
    hiss = bp(noise(d), 0.25, 0.7) * env(n, a=0.01, d=0.7, s=0.0, r=0.1) * 0.55
    servo = sq(np.linspace(70, 140, n), d, 0.3) * 0.07 * env(n, a=0.08, d=0.6, s=0.3, r=0.15)
    whine = sine(np.linspace(300, 620, n), d) * 0.05 * env(n, a=0.1, d=0.6, s=0.2, r=0.1)
    clunk = sine(np.linspace(120, 60, int(SR * 0.15)), 0.15) * env(int(SR * 0.15), a=0.001, d=0.14) * 0.7
    return mixdown(at(clunk, 0.0), hiss, servo, whine)


# ------------------------------------------------------------------ stings
def sting_dawn():
    # little rising tune, triangle lead over a soft square pad, then echo
    seq = [(60, 0.0), (64, 0.12), (67, 0.24), (72, 0.36), (71, 0.6), (72, 0.72)]
    lead = mixdown(*[at(chip(n, 0.3 if i < 5 else 0.9, 0.9, kind='tri', vib=0.006), s) for i, (n, s) in enumerate(seq)])
    pad = mixdown(*[at(chip(n, 1.4, 0.18, duty=0.5), 0.36) for n in (48, 55, 64)])
    bass = at(chip(36, 1.5, 0.35, kind='tri'), 0.0)
    return echo(mixdown(lead, pad, bass), 0.16, 0.3, 2)


def sting_clear():
    seq = [(67, 0.0), (72, 0.1), (76, 0.2), (79, 0.3), (84, 0.45)]
    lead = mixdown(*[at(chip(n, 0.22 if i < 4 else 0.9, 0.8, duty=0.25, vib=0.008), s) for i, (n, s) in enumerate(seq)])
    harm = mixdown(*[at(chip(n - 12, 0.22 if i < 4 else 0.9, 0.3, kind='tri'), s) for i, (n, s) in enumerate(seq)])
    chord = mixdown(*[at(chip(n, 1.2, 0.14, duty=0.5), 0.45) for n in (60, 64, 67, 72)])
    return echo(mixdown(lead, harm, chord), 0.14, 0.28, 2)


def sting_rescue():
    seq = [(60, 0.0, 0.18), (60, 0.2, 0.12), (60, 0.34, 0.12), (65, 0.48, 0.5), (67, 1.0, 0.5),
           (69, 1.5, 0.18), (67, 1.7, 0.18), (69, 1.9, 0.18), (72, 2.1, 1.3)]
    lead = mixdown(*[at(chip(n, d, 0.85, duty=0.25, vib=0.01), s) for n, s, d in seq])
    bass = mixdown(*[at(chip(n, d, 0.4, kind='tri'), s) for n, s, d in
                     ((41, 0.0, 0.48), (41, 0.48, 0.5), (43, 1.0, 0.5), (45, 1.5, 0.6), (48, 2.1, 1.3))])
    chord = mixdown(*[at(chip(n, 1.4, 0.13, duty=0.5), 2.1) for n in (60, 64, 67, 72)])
    return echo(mixdown(lead, bass, chord), 0.15, 0.3, 2)


def sting_fail():
    seq = [(67, 0.0), (66, 0.18), (65, 0.36), (64, 0.54)]
    lead = mixdown(*[at(chip(n, 0.2 if i < 3 else 1.1, 0.7, duty=0.5, vib=0.02 if i == 3 else 0), s) for i, (n, s) in enumerate(seq)])
    bass = at(chip(40, 1.6, 0.4, kind='tri'), 0.0)
    return echo(mixdown(lead, bass), 0.2, 0.3, 2)


# ------------------------------------------------------------------ small sfx
def scratch():
    d = 0.32
    n = int(SR * d)
    g = bp(noise(d), 0.35, 0.85)
    jitter = np.repeat(rng.uniform(0.35, 1.0, n // 220 + 1), 220)[:n]
    return g * jitter * env(n, a=0.01, d=0.25, s=0.3, r=0.06) * 0.8


def banner_hit():
    thump = sine(np.linspace(140, 50, int(SR * 0.25)), 0.25) * env(int(SR * 0.25), a=0.001, d=0.24) * 1.0
    blip = mixdown(chip(76, 0.07, 0.35), at(chip(83, 0.12, 0.3), 0.06))
    tick = lp(noise(0.03), 0.6) * env(int(SR * 0.03), a=0.0005, d=0.03) * 0.5
    return mixdown(thump, tick, blip)


def klaxon():
    parts = []
    for k in range(2):
        parts.append(at(sq(np.full(int(SR * 0.22), 440.0), 0.22, 0.5) * env(int(SR * 0.22), a=0.005, d=0.2, s=0.6, r=0.02) * 0.45, k * 0.3))
        parts.append(at(sq(np.full(int(SR * 0.22), 349.0), 0.22, 0.5) * env(int(SR * 0.22), a=0.005, d=0.2, s=0.6, r=0.02) * 0.45, k * 0.3 + 0.15))
    thump = sine(np.linspace(120, 45, int(SR * 0.3)), 0.3) * env(int(SR * 0.3), a=0.001, d=0.28) * 1.0
    return lp(mixdown(thump, *parts), 0.5)


def card_out():
    d = 0.22
    return mixdown(chip(72, 0.08, 0.4), at(chip(67, 0.14, 0.3), 0.07)) * 0.8


def build_done():
    clicks = mixdown(*[at(lp(noise(0.02), 0.7) * env(int(SR * 0.02), a=0.0005, d=0.02) * 0.6, k * 0.06) for k in range(4)])
    ding = mixdown(sine(note(84), 0.8) * env(int(SR * 0.8), a=0.002, d=0.75) * 0.5,
                   sine(note(91), 0.6) * env(int(SR * 0.6), a=0.002, d=0.5) * 0.25,
                   at(chip(79, 0.1, 0.25), 0.0), at(chip(84, 0.25, 0.25), 0.08))
    return mixdown(clicks, at(ding, 0.26))


def repair_done():
    seq = [(72, 0.0), (76, 0.07), (79, 0.14), (84, 0.21)]
    return echo(mixdown(*[at(chip(n, 0.16 if i < 3 else 0.5, 0.6, duty=0.25), s) for i, (n, s) in enumerate(seq)]), 0.12, 0.25, 2)


def ratchet():
    d = 0.05
    c = lp(noise(d), 0.8) * env(int(SR * d), a=0.0005, d=0.04) * 0.8
    tone = sine(1800, d) * env(int(SR * d), a=0.0005, d=0.02) * 0.2
    return mixdown(c, tone)


def weld():
    d = 0.18
    n = int(SR * d)
    crackle = noise(d) * (rng.random(n) < 0.08) * 1.0
    buzz = sq(np.full(n, 120.0), d, 0.5) * 0.12
    return lp(mixdown(crackle, buzz), 0.6) * env(n, a=0.005, d=0.15, s=0.2, r=0.02)


def power_on():
    d = 0.7
    n = int(SR * d)
    relay = lp(noise(0.015), 0.8) * env(int(SR * 0.015), a=0.0005, d=0.015) * 0.9
    f = np.linspace(55, 110, n)
    hum = (sq(f, d, 0.5) * 0.25 + sine(f * 2, d) * 0.3) * env(n, a=0.05, d=0.5, s=0.3, r=0.15)
    return lp(mixdown(relay, at(hum, 0.02)), 0.25)


def power_off():
    d = 0.6
    n = int(SR * d)
    f = np.linspace(110, 40, n)
    hum = (sq(f, d, 0.5) * 0.25 + sine(f * 2, d) * 0.3) * env(n, a=0.005, d=0.55, s=0.0, r=0.05)
    relay = lp(noise(0.015), 0.8) * env(int(SR * 0.015), a=0.0005, d=0.015) * 0.7
    return lp(mixdown(hum, at(relay, 0.0)), 0.25)


def place():
    thud = sine(np.linspace(160, 60, int(SR * 0.18)), 0.18) * env(int(SR * 0.18), a=0.001, d=0.17) * 1.0
    clack = mixdown(*[sine(f, 0.12) * env(int(SR * 0.12), a=0.001, d=0.1) * a for f, a in ((700, 0.2), (1130, 0.12))])
    return mixdown(thud, clack)


def timer_start():
    return mixdown(chip(84, 0.06, 0.5), at(chip(84, 0.06, 0.5), 0.12), at(chip(91, 0.3, 0.5), 0.24))


if __name__ == '__main__':
    for name, fn, peak in (
            ('door_close', door_close, 0.8), ('door_open', door_open, 0.65),
            ('sting_dawn', sting_dawn, 0.7), ('sting_clear', sting_clear, 0.7),
            ('sting_rescue', sting_rescue, 0.7), ('sting_fail', sting_fail, 0.7),
            ('scratch', scratch, 0.6), ('banner_hit', banner_hit, 0.75), ('klaxon', klaxon, 0.6),
            ('card_out', card_out, 0.5), ('build_done', build_done, 0.6), ('repair_done', repair_done, 0.55),
            ('ratchet', ratchet, 0.5), ('weld', weld, 0.45), ('power_on', power_on, 0.55),
            ('power_off', power_off, 0.5), ('place', place, 0.7), ('timer_start', timer_start, 0.5)):
        save(name, fn(), peak)
    print('ok')
