"""Listy's sounds: real recordings, trimmed, layered and levelled. Nothing here is synthesized.

Every sound is put together from the short pieces of free recordings in Support/Sounds/recordings (a pencil on paper,
a receipt printer, a counter bell, a sticker peeling, cards, a pot…; who recorded each one is in
Support/Sounds/CREDITS.md). A sound you hear often has two or three takes, `tap.caf`, `tap-2.caf`…, and the app picks
a different one each time, the way a real pencil never makes the same tick twice.

    python3 scripts/make-sounds.py            writes Support/Sounds/*.caf and prints how loud each one is
    python3 scripts/make-sounds.py OUT        writes them to OUT instead, with preview.m4a, every sound in a row

Needs ffmpeg, numpy and scipy."""
import json, os, subprocess, sys
from fractions import Fraction

import numpy as np
from scipy.signal import butter, resample_poly, sosfilt

SR = 48000
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PIECES = os.path.join(ROOT, "Support/Sounds/recordings")
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "Support/Sounds")
_cache = {}


def recording(name):
    if name not in _cache:
        raw = subprocess.run(["ffmpeg", "-v", "error", "-i", f"{PIECES}/{name}.flac", "-ac", "1", "-ar", str(SR),
                              "-f", "f32le", "-"], capture_output=True, check=True).stdout
        _cache[name] = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    return _cache[name]


def filtered(y, lo=None, hi=None, order=2):
    if lo: y = sosfilt(butter(order, lo, "highpass", fs=SR, output="sos"), y)
    if hi: y = sosfilt(butter(order, min(hi, SR * 0.46), "lowpass", fs=SR, output="sos"), y)
    return y


def ramp(n):
    return 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, max(1, n)))


def cut(name, start=0.0, end=None, *, at=0.0, db=0.0, speed=1.0, lo=None, hi=None, fin=0.002, fout=0.012):
    """One piece of a recording: where it starts and ends in the recording, when it plays, how loud and how fast."""
    y = recording(name)
    # A little room before and after, so the filters have settled by the time the piece starts.
    lead = min(start, 0.02)
    y = y[int((start - lead) * SR): None if end is None else int(end * SR)].copy()
    y = filtered(y - y.mean(), lo, hi)[int(lead * SR):]
    if speed != 1.0:
        r = Fraction(1 / speed).limit_denominator(200)
        y = resample_poly(y, r.numerator, r.denominator)
    a, b = min(len(y), int(fin * SR)), min(len(y), int(fout * SR))
    if a: y[:a] *= ramp(a)
    if b: y[-b:] *= ramp(b)[::-1]
    return at, y * 10 ** (db / 20)


def mix(*parts):
    out = np.zeros(max(int(at * SR) + len(y) for at, y in parts))
    for at, y in parts:
        i = int(at * SR)
        out[i:i + len(y)] += y
    return out


def dying(y, hold, fade):
    """Rings on for `hold` seconds, then dies away over `fade`, so a long bell doesn't outstay its welcome."""
    x = np.arange(len(y)) / SR
    y = y * np.exp(-np.maximum(0, x - hold) / fade)
    return y[: int((hold + fade * 5) * SR)]


# Loudness the way ears hear it (ITU-R BS.1770 weighting), at the sound's loudest twentieth of a second.
K1 = np.array([[1.53512485958697, -2.69169618940638, 1.19839281085285, 1.0, -1.69065929318241, 0.73248077421585]])
K2 = np.array([[1.0, -2.0, 1.0, 1.0, -1.99004745483398, 0.99007225036621]])


def loudness(y, window=0.05):
    k = sosfilt(K2, sosfilt(K1, np.concatenate([y, np.zeros(int(SR * window))])))
    n = int(SR * window)
    return 10 * np.log10(np.convolve(k * k, np.ones(n) / n).max() + 1e-15)


def tamed(y, over=17.0):
    """Paper crackles have needle-sharp peaks. A gentle look-ahead limiter rounds off the few that stick out, so the
    sound can be heard at a low volume without a snap."""
    level = 10 ** ((loudness(y) + over) / 20)
    need = np.minimum(1.0, level / (np.abs(y) + 1e-12))
    n = int(SR * 0.0015)
    held = np.array([need[max(0, i - n): i + n + 1].min() for i in range(len(need))]) if len(y) < SR * 0.4 else \
        -maximum(-need, 2 * n + 1)
    smooth = np.convolve(np.pad(held, n, mode="edge"), np.hanning(2 * n + 1) / np.hanning(2 * n + 1).sum(), "valid")
    return y * smooth


def maximum(x, size):
    from scipy.ndimage import maximum_filter1d
    return maximum_filter1d(x, size)


def finish(y, loud, lo=70, hi=14000, peak=-4.0):
    """The same last steps for every sound: no rumble, no hiss, no snap, no click at the end, and its own loudness."""
    y = filtered(np.concatenate([y, np.zeros(int(SR * 0.03))]), lo, hi)
    y = tamed(y)
    y *= 10 ** ((loud - loudness(y)) / 20)
    y *= min(1.0, 10 ** (peak / 20) / np.abs(y).max())
    last = np.nonzero(np.abs(y) > np.abs(y).max() * 10 ** (-60 / 20))[0][-1] + int(SR * 0.005)
    y = y[:last]
    a, b = int(SR * 0.0008), min(len(y) // 4, int(SR * 0.015))
    y[:a] *= ramp(a)
    y[-b:] *= ramp(b)[::-1]
    return y


# --- The sounds. ---

def takes():
    s = {}

    # tap: a step ticked off with a pencil: a short stroke down and a longer one up.
    s["tap"] = [
        finish(mix(cut("pencil-4", 0.15, 0.33, speed=1.75, lo=150, fin=0.006, fout=0.02),
                   cut("pencil-4", 0.36, 0.60, at=0.096, db=1.5, speed=1.5, lo=150, fin=0.008, fout=0.03)), -27.5),
        finish(mix(cut("pencil-2", 0.03, 0.20, speed=1.7, lo=150, fin=0.006, fout=0.02),
                   cut("pencil-2", 0.22, 0.42, at=0.094, db=2.5, speed=1.35, lo=150, fin=0.008, fout=0.03)), -27.5),
        finish(mix(cut("pencil-1", 0.09, 0.25, speed=1.6, lo=150, fin=0.006, fout=0.02),
                   cut("pencil-1", 0.27, 0.50, at=0.096, db=1.5, speed=1.45, lo=150, fin=0.008, fout=0.03)), -27.5),
    ]
    # toggleOn, toggleOff: a small push switch, in and out.
    s["toggleOn"] = [finish(cut("switch", 0.048, 0.16, lo=180, fout=0.04)[1], -26)]
    s["toggleOff"] = [finish(cut("switch", 0.632, 0.73, speed=0.92, lo=180, fout=0.04)[1], -27.5)]
    # notch: one tooth of a ratchet: the rail catching each time there's room for one more ticket.
    s["notch"] = [finish(cut("ratchet", 0.196, 0.262, speed=0.86, lo=220, hi=8000, fout=0.03)[1], -28),
                  finish(cut("ratchet", 0.418, 0.462, speed=0.84, lo=220, hi=8000, fout=0.02)[1], -28)]
    # add: a new ticket slid up under the rail until it catches.
    s["add"] = [finish(mix(cut("card-slide", 0.06, 0.34, speed=1.15, lo=110, fin=0.03, fout=0.06),
                           cut("switch", 0.048, 0.14, at=0.118, db=-9, speed=0.8, lo=300, hi=7000, fout=0.04)), -22)]
    # fire: a pot set down on the stove, and the burner catching under it.
    s["fire"] = [finish(mix(cut("pot", 0.0, 0.19, db=-2, speed=0.96, lo=120, hi=6500, fout=0.07),
                            cut("whoosh", 0.02, 0.32, at=0.10, db=-3, speed=0.8, lo=90, hi=2400, fin=0.03, fout=0.12)), -21.5)]
    # serve: order up: the counter bell, once.
    s["serve"] = [finish(dying(cut("bell", 0.004, 2.6, lo=300, hi=9500, fin=0.0008, fout=0.3)[1], 0.12, 0.42), -18.5, lo=200)]
    # undo: the page turned back.
    s["undo"] = [finish(cut("page-1", 0.02, 0.62, speed=1.5, lo=110, fin=0.05, fout=0.08)[1], -25)]
    # hold: a ticket set down on the counter for later.
    s["hold"] = [finish(cut("card-2", 0.03, 0.25, lo=90, hi=11000, fin=0.01, fout=0.05)[1], -23.5)]
    # void: a ticket pulled off the rail.
    s["void"] = [finish(cut("card-pull", 0.03, 0.44, speed=1.25, lo=110, fin=0.03, fout=0.06)[1], -24.5)]
    # peel: a sticky note, or its tape, coming off.
    s["peel"] = [
        finish(mix(cut("card-open", 0.10, 0.36, lo=200, fin=0.03, fout=0.08),
                   cut("sticker-1", 0.03, 0.22, at=0.01, db=-15, speed=1.1, lo=300, hi=9000, fout=0.03)), -27),
        finish(mix(cut("paper-tear", 0.05, 0.45, db=-3, speed=1.5, lo=300, hi=8000, fin=0.06, fout=0.10),
                   cut("crumple", 0.75, 1.05, db=-4, lo=200, fin=0.03, fout=0.08)), -27),
        finish(mix(cut("page-3", 0.05, 0.40, speed=1.2, lo=200, fin=0.03, fout=0.08),
                   cut("sticker-2", 0.02, 0.22, at=0.03, db=-19, lo=300, hi=9000, fout=0.03)), -27),
    ]
    # stick: paper pressed onto the board.
    s["stick"] = [
        finish(mix(cut("softcover-1", 0.0, 0.16, db=1, lo=80, hi=2400, fin=0.0, fout=0.06),
                   cut("card-1", 0.100, 0.20, db=-4, lo=300, fin=0.002, fout=0.05)), -24.5),
        finish(mix(cut("softcover-2", 0.0, 0.16, db=-7, lo=80, hi=2400, fin=0.0, fout=0.06),
                   cut("card-3", 0.092, 0.20, db=-4, lo=300, fin=0.002, fout=0.05)), -24.5),
        finish(mix(cut("softcover-1", 0.0, 0.16, db=1, speed=0.93, lo=80, hi=2400, fin=0.0, fout=0.06),
                   cut("card-2", 0.110, 0.24, db=-4, lo=300, fin=0.002, fout=0.05)), -24.5),
    ]
    # note: a new sticky note pulled off its pad and pressed on.
    s["note"] = [finish(mix(cut("page-3", 0.03, 0.30, db=2, speed=1.5, lo=200, fin=0.02, fout=0.06),
                            cut("sticker-3", 0.02, 0.18, at=0.0, db=-20, speed=1.1, lo=300, hi=9000, fout=0.03),
                            cut("card-3", 0.075, 0.20, at=0.19, db=-3, lo=110, fin=0.004, fout=0.05)), -26)]
    # timerStart: the kitchen timer wound up.
    s["timerStart"] = [finish(cut("ratchet", 0.19, 0.90, speed=1.15, lo=130, hi=11000, fin=0.001, fout=0.08)[1], -24)]
    # timerDone: the kitchen timer's bell.
    s["timerDone"] = [finish(cut("timer-bell", 0.005, 1.10, speed=0.74, lo=200, hi=8500, fin=0.001, fout=0.45)[1], -17, lo=200)]
    # allDone: everything's paid for: the till.
    s["allDone"] = [finish(dying(cut("till", 0.0, 2.3, lo=140, hi=10500, fout=0.3)[1], 0.55, 0.45), -18)]
    # error: two dull knocks on a board. No buzzer.
    s["error"] = [finish(mix(cut("hardcover-1", 0.0, 0.20, speed=1.12, lo=90, hi=2600, fin=0.0, fout=0.08),
                             cut("hardcover-2", 0.0, 0.20, at=0.135, db=-3, speed=1.0, lo=90, hi=2200, fin=0.0, fout=0.09)), -22.5)]
    # spike: the ticket punched, pushed down onto the pile, and the steel ringing a little.
    s["spike"] = [
        finish(mix(cut("card-open", 0.14, 0.32, db=2, speed=1.5, lo=250, fin=0.002, fout=0.04),
                   cut("rip-1", 0.0, 0.13, db=3, speed=1.4, lo=250, fin=0.0005, fout=0.03),
                   cut("book", 0.028, 0.24, at=0.085, db=-8, lo=80, hi=7000, fin=0.002, fout=0.08),
                   cut("knife", 0.0, 0.60, at=0.02, db=-31, speed=0.92, lo=900, hi=9000, fin=0.002, fout=0.3)), -21.5),
        finish(mix(cut("paper-tear", 0.20, 0.42, db=-8, speed=2.0, lo=250, fin=0.004, fout=0.04),
                   cut("rip-2", 0.028, 0.15, db=1, speed=1.3, lo=250, fin=0.001, fout=0.03),
                   cut("book", 0.028, 0.24, at=0.09, db=-8, speed=0.95, lo=80, hi=7000, fin=0.002, fout=0.08),
                   cut("knife", 0.0, 0.60, at=0.02, db=-32, speed=0.97, lo=900, hi=9000, fin=0.002, fout=0.3)), -21.5),
    ]
    # crumple: a finished note scrunched up.
    s["crumple"] = [
        finish(cut("crumple", 0.10, 0.92, speed=1.3, lo=150, fin=0.03, fout=0.18)[1], -25),
        finish(cut("crumple", 0.78, 1.62, speed=1.3, lo=150, fin=0.01, fout=0.2)[1], -25),
    ]
    # lighter: the lid, the flint wheel, and the flame catching.
    s["lighter"] = [finish(mix(cut("latch", 0.0, 0.18, db=-14, lo=200, fin=0.001, fout=0.05),
                               cut("flint", 0.09, 0.36, at=0.12, db=0, lo=150, fin=0.01, fout=0.08),
                               cut("whoosh", 0.02, 0.32, at=0.28, db=-7, speed=0.7, lo=60, hi=3000, fin=0.04, fout=0.2)), -23.5)]
    # burn: paper burning.
    s["burn"] = [finish(mix(cut("hearth", 0.0, 2.72, lo=200, fin=0.22, fout=0.95),
                            cut("cardboard-fire", 0.0, 1.96, db=10, speed=0.75, lo=300, fin=0.3, fout=0.9)), -26.5, lo=150)]
    # printLine: one line on a kitchen ticket printer: the head runs across, twice, and the paper moves up.
    s["printLine"] = [finish(cut("printer", a, b, lo=80, hi=13000, fin=0.004, fout=0.03)[1], -27)
                      for a, b in ((0.56, 0.99), (0.83, 1.24), (0.29, 0.74))]
    # printTotals: the whole receipt: eight lines and then the last long feed, just as the printer did it. The paper on
    # screen moves in time with it (Printer.swift, `PrinterLayout.beats`).
    s["printTotals"] = [finish(cut("printer", 0.80, 2.70, lo=80, hi=13000, fin=0.02, fout=0.09)[1], -26)]
    # tear: a receipt ripped off against the printer's teeth.
    s["tear"] = [
        finish(mix(cut("card-open", 0.0, 0.62, speed=1.5, lo=90, fin=0.01, fout=0.06),
                   cut("receipt", 1.20, 1.42, at=0.10, db=5, lo=90, fin=0.01, fout=0.06)), -23.5),
        finish(mix(cut("card-open", 0.06, 0.66, speed=1.65, lo=90, fin=0.01, fout=0.06),
                   cut("paper-tear", 0.10, 0.50, db=-9, speed=1.4, lo=200, fin=0.05, fout=0.06),
                   cut("receipt", 1.20, 1.42, at=0.08, db=3, speed=0.94, lo=90, fin=0.01, fout=0.06)), -23.5),
    ]
    return s


ORDER = ["tap", "toggleOn", "toggleOff", "notch", "add", "fire", "serve", "undo", "hold", "void", "note", "peel", "stick",
         "crumple", "spike", "lighter", "burn", "printLine", "printTotals", "tear", "timerStart", "timerDone", "allDone", "error"]


def write(path, y, *codec):
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f64le", "-ar", str(SR), "-ac", "1", "-i", "-", "-map_metadata", "-1",
                    "-fflags", "+bitexact", *codec, path], input=y.astype("<f8").tobytes(), check=True)


def main():
    os.makedirs(OUT, exist_ok=True)
    sounds = takes()
    assert sorted(sounds) == sorted(ORDER), "every sound belongs in ORDER"
    for f in os.listdir(OUT):
        if f.endswith(".caf"): os.remove(os.path.join(OUT, f))
    levels, reel, gap = {}, [], np.zeros(int(SR * 0.45))
    for name in ORDER:
        for i, y in enumerate(sounds[name]):
            file = name if i == 0 else f"{name}-{i + 1}"
            write(f"{OUT}/{file}.caf", y, "-c:a", "alac", "-sample_fmt", "s32p")
            levels[file] = {"ms": round(len(y) / SR * 1000), "peak_db": round(20 * np.log10(np.abs(y).max()), 1),
                            "loudness": round(loudness(y), 1), "dc": round(float(y.mean()), 6)}
            print(f"{file:13s} {levels[file]}")
            reel += [y, gap]
        reel.append(gap)
    if len(sys.argv) > 1:
        json.dump(levels, open(f"{OUT}/levels.json", "w"), indent=1)
        write(f"{OUT}/preview.m4a", np.concatenate(reel), "-c:a", "aac", "-b:a", "160k")


if __name__ == "__main__":
    main()
