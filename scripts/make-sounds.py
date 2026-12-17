"""Listy's interface sounds, synthesized from scratch: 48 kHz, 24-bit, mono.

Every sound is built from a few physical-model ingredients (struck bars and bells made of decaying partials,
filtered air and paper noise), tuned to D major so the whole set sounds like one family, then given the same
small room, gentle filtering and loudness targets so nothing is harsh or louder than it needs to be."""
import numpy as np, subprocess, os, sys, json
from scipy.signal import butter, sosfilt, fftconvolve

SR = 48000
OUT = sys.argv[1] if len(sys.argv) > 1 else 'out'
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(7)          # fixed seed: the same sounds every build

def t(dur): return np.arange(int(SR * dur)) / SR
def note(n): return 440.0 * 2 ** ((n - 69) / 12)       # MIDI note number to Hz
D5, E5, Fs5, A5, B5, D6, E6, Fs6, A6, B6 = 74, 76, 78, 81, 83, 86, 88, 90, 93, 95

def env(n, attack=0.002, decay=0.3):
    x = np.arange(n) / SR
    a = np.clip(x / attack, 0, 1) ** 2 if attack > 0 else np.ones(n)
    return a * np.exp(-x / decay)

def tailfade(y, frac=0.35, max_s=0.08):
    """Fades the end of a note to true silence, so a note that's cut short never clicks."""
    k = int(min(len(y) * frac, SR * max_s))
    if k > 1: y[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    return y

def bar(freq, dur, partials, bright=1.0, attack=0.0015):
    """A struck bar or bell: decaying sine partials (ratio, amplitude, decay seconds)."""
    n = int(SR * dur); x = t(dur); y = np.zeros(n)
    for ratio, amp, dec in partials:
        f = freq * ratio
        if f > 15000: continue
        ph = rng.uniform(0, 2 * np.pi)
        y += amp * (bright if ratio > 1.5 else 1.0) * np.sin(2 * np.pi * f * x + ph) * env(n, attack, dec)
    return tailfade(y)

# Timbres
def chime(freq, dur=0.7, decay=0.42):          # soft glass/kalimba: the "good" sound family
    return bar(freq, dur, [(1.0, 1.0, decay), (2.0, 0.18, decay * 0.45), (3.01, 0.07, decay * 0.25),
                           (5.43, 0.035, decay * 0.12), (8.9, 0.012, decay * 0.06)])

def marimba(freq, dur=0.9, decay=0.25):        # warmer, rounder: timer start
    return bar(freq, dur, [(1.0, 1.0, decay), (3.93, 0.22, decay * 0.25), (9.2, 0.05, decay * 0.08)], attack=0.001)

def wood(freq, dur=0.2):                      # soft wooden knock
    return bar(freq, dur, [(1.0, 1.0, 0.035), (2.57, 0.45, 0.018), (4.2, 0.2, 0.009)], attack=0.0006)

def bell(freq, dur=4.5):                       # hand bell: hum, prime, tierce, quint, nominal…
    return bar(freq, dur, [(0.5, 0.55, 1.9), (1.0, 1.0, 1.4), (1.19, 0.38, 0.9), (1.5, 0.22, 0.7),
                           (2.0, 0.42, 0.55), (2.52, 0.14, 0.32), (2.67, 0.12, 0.28), (3.0, 0.08, 0.2),
                           (4.08, 0.04, 0.12)], attack=0.0012)

def noise(dur): return rng.standard_normal(int(SR * dur))

def band(y, lo, hi, order=2):
    return sosfilt(butter(order, [lo, hi], 'bandpass', fs=SR, output='sos'), y)

def lowpass(y, f, order=2): return sosfilt(butter(order, f, 'lowpass', fs=SR, output='sos'), y)
def highpass(y, f, order=2): return sosfilt(butter(order, f, 'highpass', fs=SR, output='sos'), y)

def place(parts, total):
    """Mix (start seconds, signal, gain) parts into one buffer."""
    out = np.zeros(int(SR * total))
    for start, sig, g in parts:
        i = int(SR * start); j = min(len(out), i + len(sig))
        out[i:j] += g * sig[: j - i]
    return out

# A small, soft room shared by every sound: short decaying noise, darkened, early reflections.
ir_len = int(SR * 0.32)
ir = rng.standard_normal(ir_len) * np.exp(-np.arange(ir_len) / (SR * 0.075))
ir = lowpass(ir, 5200); ir[0] = 0; ir /= np.sqrt(np.sum(ir ** 2))
for d, g in [(0.0071, 0.35), (0.0113, 0.25), (0.0167, 0.18)]:
    ir[int(SR * d)] += g

def finish(y, wet=0.14, target_rms_db=-24.0, tail=0.25, boost=5.0):
    y = np.concatenate([y, np.zeros(int(SR * tail))])
    rev = fftconvolve(y, ir)[: len(y)]
    y = (1 - wet) * y + wet * rev
    y = highpass(y, 90, 2)
    y = lowpass(y, 13500, 2)
    # Trim silence at the end, then short fades so nothing clicks.
    level = np.abs(y); thresh = level.max() * 10 ** (-66 / 20)
    last = np.nonzero(level > thresh)[0][-1] + int(SR * 0.01)
    y = y[: last]
    fi, fo = int(SR * 0.0008), int(SR * 0.012)
    y[:fi] *= np.linspace(0, 1, fi); y[-fo:] *= np.linspace(1, 0, fo) ** 2
    # Loudness by role: each sound's peak is set from the PEAK table below (soft touches quiet, the timer bell
    # loudest), so the set feels balanced at any app volume.
    y *= 10 ** (PEAK[CURRENT[0]] / 20) / (np.abs(y).max() + 1e-12)
    return y

PEAK = {'serve': -9, 'fire': -10, 'undo': -13, 'add': -12, 'tap': -15, 'toggleOn': -14, 'toggleOff': -15,
        'hold': -12, 'void': -13, 'note': -15, 'timerStart': -9, 'timerDone': -5, 'allDone': -7, 'error': -12,
        'spike': -10, 'peel': -16, 'stick': -15, 'crumple': -14, 'lighter': -12, 'burn': -15,
        'printLine': -15, 'printTotals': -15, 'tear': -13}
CURRENT = ['']
class _S(dict):
    pass
S = {}
# serve: the "done" sound. Two bright notes, a fifth apart, the second a little louder: a satisfying "ta-ding".
CURRENT[0] = 'serve'; S['serve'] = finish(place([(0.0, chime(note(A5), 1.0, 0.30), 0.55), (0.085, chime(note(E6), 1.6, 0.5), 0.9)], 1.8),
                    target_rms_db=-23)
# fire: you've started something. A warm low thump that blooms, with a breath of air.
x = t(0.35); f = 165 * np.exp(-x / 0.12) + 110
thump = tailfade(np.sin(2 * np.pi * np.cumsum(f) / SR) * env(len(x), 0.003, 0.11))
breath = tailfade(band(noise(0.35), 700, 2600) * env(len(x), 0.012, 0.07) * 0.22)
CURRENT[0] = 'fire'; S['fire'] = finish(place([(0.0, thump, 1.0), (0.0, breath, 1.0), (0.012, chime(note(D6), 0.5, 0.12), 0.18)], 0.6),
                   wet=0.10, target_rms_db=-24)
# undo: the serve gesture in reverse, softer.
CURRENT[0] = 'undo'; S['undo'] = finish(place([(0.0, chime(note(E6), 0.7, 0.16), 0.6), (0.07, chime(note(A5), 0.9, 0.22), 0.7)], 1.0),
                   target_rms_db=-27)
# add: a single bright "plink" for a new task.
CURRENT[0] = 'add'; S['add'] = finish(chime(note(Fs6), 1.0, 0.26), target_rms_db=-25)
# tap: the lightest touch, for ticking a step or a switch.
tick = bar(1480, 0.06, [(1.0, 1.0, 0.009), (2.41, 0.25, 0.004), (0.5, 0.35, 0.012)], attack=0.0004)
CURRENT[0] = 'tap'; S['tap'] = finish(tick + tailfade(lowpass(highpass(noise(0.06), 1500), 5000) * env(int(SR * 0.06), 0.0002, 0.002) * 0.12),
                  wet=0.06, target_rms_db=-26, tail=0.05)
# toggle on / off: two tiny steps up or down.
CURRENT[0] = 'toggleOn'; S['toggleOn'] = finish(place([(0.0, wood(note(A5) * 1.0), 0.6), (0.045, wood(note(E6)), 0.8)], 0.3), wet=0.06,
                       target_rms_db=-29, tail=0.08)
CURRENT[0] = 'toggleOff'; S['toggleOff'] = finish(place([(0.0, wood(note(E6)), 0.6), (0.045, wood(note(A5)), 0.8)], 0.3), wet=0.06,
                        target_rms_db=-30, tail=0.08)
# hold: a soft wooden knock, "set aside for later".
CURRENT[0] = 'hold'; S['hold'] = finish(place([(0.0, wood(note(D5)), 1.0), (0.11, wood(note(A5) / 2 * 1.5), 0.55)], 0.4), wet=0.08,
                   target_rms_db=-27, tail=0.08)
# void: an airy swish down and away. Noise through several fixed bands, cross-faded from high to low, so the
# sweep is perfectly smooth.
n = int(SR * 0.3); src = noise(0.3); pos = np.linspace(0, 1, n) ** 0.8
centers = np.geomspace(2600, 450, 7); out = np.zeros(n)
for i, c in enumerate(centers):
    w = np.exp(-((pos * (len(centers) - 1) - i) ** 2) / 0.9)
    out += band(src, c / 1.35, c * 1.35) * w
win = np.sin(np.pi * np.linspace(0, 1, n)) ** 1.5
CURRENT[0] = 'void'; S['void'] = finish(lowpass(out * win, 6000), wet=0.12, target_rms_db=-25)
# timerStart: three warm notes rising, "let's go".
CURRENT[0] = 'timerStart'; S['timerStart'] = finish(place([(0.0, marimba(note(D5)), 0.8), (0.075, marimba(note(Fs5)), 0.85),
                                (0.15, marimba(note(A5), 1.2, 0.35), 1.0)], 1.4), target_rms_db=-23)
# timerDone: a warm hand bell, struck twice.
CURRENT[0] = 'timerDone'; S['timerDone'] = finish(place([(0.0, bell(note(A5) / 2 * 2), 1.0), (0.95, bell(note(A5) / 2 * 2), 0.7)], 5.6),
                        wet=0.18, target_rms_db=-20, tail=0.4)
# allDone: the day is clear. A rising sparkle that lands on the octave.
CURRENT[0] = 'allDone'; S['allDone'] = finish(place([(0.0, chime(note(A5), 1.0, 0.3), 0.55), (0.07, chime(note(D6), 1.0, 0.3), 0.6),
                             (0.14, chime(note(Fs6), 1.1, 0.35), 0.65), (0.23, chime(note(A6), 1.8, 0.7), 0.8)], 2.1),
                      wet=0.2, target_rms_db=-18)
# note: a paper flick, for a new sticky note.
n = int(SR * 0.09); flick = band(noise(0.09), 1200, 6000) * env(n, 0.0008, 0.014)
CURRENT[0] = 'note'; S['note'] = finish(tailfade(flick) + 0.25 * bar(1650, 0.09, [(1.0, 1.0, 0.02)], attack=0.0005), wet=0.08,
                   target_rms_db=-28, tail=0.06)
# error: a soft, low "not quite" (never a buzzer).
CURRENT[0] = 'error'; S['error'] = finish(place([(0.0, marimba(note(E5) / 2, 0.5, 0.11), 0.9), (0.14, marimba(note(D5) / 2, 0.9, 0.22), 0.8)], 1.1),
                    target_rms_db=-25)

# --- Kitchen sounds for the alpha: the spike, sticky notes and the lighter. ---

def crackle(dur, rate, lo, hi, decay=None, gain=1.0, grain=0.004):
    """Random short clicks (paper, tape, fire): `rate` clicks a second, band-limited."""
    n = int(SR * dur); out = np.zeros(n)
    count = int(rate * dur)
    for _ in range(count):
        at = rng.random() ** (1.6 if decay else 1.0)
        i = int(at * (n - int(SR * grain) - 1))
        g = rng.uniform(0.25, 1.0) * (np.exp(-at * dur / decay) if decay else 1.0)
        m = int(SR * rng.uniform(0.4, 1.0) * grain)
        out[i:i + m] += g * rng.standard_normal(m) * np.hanning(m)
    return gain * band(out, lo, hi)

# spike: a paper slip pushed down a steel spike. A crisp "tchk" of paper, a tiny metal ping, and the stack settling.
pierce = tailfade(band(noise(0.05), 1600, 4800) * env(int(SR * 0.05), 0.0004, 0.008))
ping = bar(2350, 0.35, [(1.0, 1.0, 0.11), (2.76, 0.35, 0.05), (5.4, 0.12, 0.02)], attack=0.0006)
settle = tailfade(lowpass(noise(0.12), 700) * env(int(SR * 0.12), 0.002, 0.03))
CURRENT[0] = 'spike'; S['spike'] = finish(place([(0.0, pierce, 1.0), (0.004, ping, 0.22), (0.035, settle, 1.0),
                                               (0.04, wood(note(D5) / 2), 0.35)], 0.5), wet=0.10, target_rms_db=-24, tail=0.1)
# peel: a sticky note lifted off: a short tape peel that brightens as it comes away.
n = int(SR * 0.32); sweep = np.linspace(0, 1, n)
peel = crackle(0.32, 240, 1100, 5200, gain=0.9) * np.sin(np.pi * sweep) ** 0.8 * (0.5 + 0.5 * sweep)
CURRENT[0] = 'peel'; S['peel'] = finish(tailfade(peel + 0.2 * band(noise(0.32), 1800, 5000) * np.sin(np.pi * sweep) ** 2),
                                        wet=0.06, target_rms_db=-28, tail=0.05)
# stick: a note pressed back onto the board: a soft pat and a tiny tape tick.
pat = tailfade(lowpass(noise(0.06), 900) * env(int(SR * 0.06), 0.001, 0.012))
CURRENT[0] = 'stick'; S['stick'] = finish(place([(0.0, pat, 1.0), (0.0, wood(note(A5) / 2, 0.12), 0.4),
                                               (0.012, crackle(0.05, 300, 1500, 4500, gain=0.4), 1.0)], 0.2),
                                          wet=0.06, target_rms_db=-28, tail=0.05)
# crumple: a finished note scrunched up: a quick burst of paper crackle that thins out.
CURRENT[0] = 'crumple'; S['crumple'] = finish(tailfade(crackle(0.5, 320, 600, 4600, decay=0.16, gain=1.0, grain=0.007)),
                                              wet=0.08, target_rms_db=-25, tail=0.08)
# lighter: the flint wheel, a spark, and the flame catching with a soft whoomp.
wheel = crackle(0.09, 650, 1800, 6500, gain=0.7, grain=0.002)
n = int(SR * 0.7); x = np.linspace(0, 1, n)
whoomp = lowpass(noise(0.7), 500) * (np.minimum(1, x / 0.12) * np.exp(-np.maximum(0, x - 0.12) / 0.35))
roar = band(noise(0.7), 150, 1200) * 0.35 * np.sin(np.pi * x) ** 0.6
CURRENT[0] = 'lighter'; S['lighter'] = finish(place([(0.0, tailfade(wheel), 1.0), (0.1, tailfade(whoomp + roar), 1.1)], 0.9),
                                              wet=0.12, target_rms_db=-23, tail=0.1)
# burn: the tickets going up: a warm roar with crackles, rising then dying down.
dur = 2.8; n = int(SR * dur); x = np.linspace(0, 1, n)
shape = np.sin(np.pi * np.minimum(1, x * 1.15)) ** 0.7
roar = lowpass(noise(dur), 420) * 1.3 + band(noise(dur), 300, 1400) * 0.35
pops = crackle(dur, 45, 600, 3800, gain=1.2, grain=0.0035)
CURRENT[0] = 'burn'; S['burn'] = finish(tailfade((roar + pops) * shape, frac=0.25, max_s=0.4), wet=0.16, target_rms_db=-24, tail=0.2)

# --- The receipt printer (added at the end, so every sound above stays exactly the same). ---

def stepper(dur, steps_hz, lo=600, hi=4200, whine=0.0, rise=0.0):
    """A thermal printer's head and stepper motor: a fast train of tiny clicks, with a faint motor whine."""
    n = int(SR * dur); x = np.arange(n) / SR
    f = steps_hz * (1 + rise * x / max(dur, 1e-6))
    phase = np.cumsum(f) / SR
    frac = phase - np.floor(phase)
    pulse = np.exp(-frac / 0.06)
    clicks = band(pulse * (0.6 * rng.standard_normal(n) + 0.4), lo, hi)
    tone = 0.5 * np.sin(2 * np.pi * np.cumsum(f * 4) / SR) + 0.2 * np.sin(2 * np.pi * np.cumsum(f * 8) / SR)
    # The motor's own hum under the clicks, so it has some body.
    hum = lowpass(np.sin(2 * np.pi * phase) + 0.5 * np.sin(4 * np.pi * phase) + 0.3 * np.sin(6 * np.pi * phase), 900) * 0.05
    return lowpass(clicks, 4800) + whine * tone + hum

def printburst(dur, hz=230, am_hz=38.0, whine=0.07, rise=0.04):
    """One burst of printing: the head firing dot rows (a flutter) while the paper steps forward."""
    n = int(SR * dur); x = np.arange(n) / SR
    y = stepper(dur, hz, whine=whine, rise=rise)
    am = 0.72 + 0.28 * np.sin(2 * np.pi * am_hz * x + rng.uniform(0, 2 * np.pi)) if am_hz > 0 else np.ones(n)
    gate = np.clip(np.minimum(x / 0.008, (dur - x) / 0.02), 0, 1)
    return tailfade(y * am * gate, frac=0.1, max_s=0.02)

# printLine: one line printing, "brrt", then the paper feeding on a little.
CURRENT[0] = 'printLine'; S['printLine'] = finish(place([(0.0, printburst(0.24), 1.0),
                                                       (0.26, printburst(0.1, hz=310, am_hz=0, whine=0.03), 0.5)], 0.42),
                                                  wet=0.05, tail=0.05)
# printTotals: the totals, the thank-you and the barcode, row by row, then a longer feed to tear against.
rows = [(0.0, 0.15, 1.0), (0.2, 0.15, 0.95), (0.4, 0.15, 1.0), (0.6, 0.2, 0.95), (0.82, 0.42, 1.0), (1.3, 0.12, 0.9)]
parts = [(at, printburst(d, hz=230 + 12 * i, whine=0.1 if d > 0.3 else 0.07), g) for i, (at, d, g) in enumerate(rows)]
parts.append((1.46, printburst(0.26, hz=320, am_hz=0, whine=0.03), 0.5))
CURRENT[0] = 'printTotals'; S['printTotals'] = finish(place(parts, 1.8), wet=0.05, tail=0.05)
# tear: the paper ripped against the printer's teeth: a fast fibrous rip that comes free with a soft flap.
n = int(SR * 0.3); x = np.linspace(0, 1, n)
rip = crackle(0.3, 900, 900, 7000, gain=1.0, grain=0.0025)
fibre = band(noise(0.3), 2000, 7500) * 0.35
shape = np.minimum(1, x / 0.15) ** 0.7 * np.exp(-np.maximum(0, x - 0.55) / 0.12)
flap = tailfade(lowpass(noise(0.08), 800) * env(int(SR * 0.08), 0.001, 0.015))
CURRENT[0] = 'tear'; S['tear'] = finish(place([(0.0, tailfade((rip + fibre) * shape), 1.0), (0.24, flap, 0.6)], 0.42),
                                        wet=0.07, tail=0.06)

meta = {}
for name, y in S.items():
    tmp = f'{OUT}/{name}.f32'
    y.astype('<f4').tofile(tmp)
    dst = f'{OUT}/{name}.caf'
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'f32le', '-ar', str(SR), '-ac', '1', '-i', tmp,
                    '-c:a', 'alac', '-sample_fmt', 's32p', dst], check=True)
    os.remove(tmp)
    spec = np.abs(np.fft.rfft(y)); freqs = np.fft.rfftfreq(len(y), 1 / SR)
    meta[name] = {'ms': round(len(y) / SR * 1000), 'peak_db': round(20 * np.log10(np.abs(y).max()), 1),
                  'rms_db': round(20 * np.log10(np.sqrt(np.mean(y ** 2))), 1),
                  'centroid_hz': int(np.sum(freqs * spec) / np.sum(spec)),
                  'harsh_2_5k_pct': round(100 * np.sum(spec[(freqs > 2000) & (freqs < 5000)] ** 2) / np.sum(spec ** 2), 1),
                  'dc': round(float(np.mean(y)), 6)}
json.dump(meta, open(f'{OUT}/levels.json', 'w'), indent=1)
for k, v in meta.items(): print(f'{k:11s}', v)

# A preview: every sound in order with a pause between, as a small AAC file.
order = ['tap', 'toggleOn', 'toggleOff', 'add', 'fire', 'serve', 'undo', 'hold', 'void', 'note', 'timerStart',
         'timerDone', 'allDone', 'error', 'spike', 'peel', 'stick', 'crumple', 'lighter', 'burn',
         'printLine', 'printTotals', 'tear']
gap = np.zeros(int(SR * 0.75))
prev = np.concatenate([np.concatenate([S[k], gap]) for k in order])
prev.astype('<f4').tofile(f'{OUT}/preview.f32')
subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'f32le', '-ar', str(SR), '-ac', '1', '-i', f'{OUT}/preview.f32',
                '-c:a', 'aac', '-b:a', '192k', f'{OUT}/preview.m4a'], check=True)
os.remove(f'{OUT}/preview.f32')
print('order:', ', '.join(order))
