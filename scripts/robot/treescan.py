#!/usr/bin/env python3
"""(For finding out only.) Reads what SwiftUI wrote down for every frame (SWIFTUI_PRINT_TREE) and lists what was redrawn by
RenderBox in the middle of a motion: a word or a symbol that changed in place."""
import re, sys
head = re.compile(r"^View (0x[0-9a-f]+) at Time\(seconds: ([0-9.]+)\):")
word = re.compile(r'\(text "((?:[^"\\]|\\.)*)"')
prev, seen, found, frames = {}, set(), 0, 0
flat, flat_at = 0, []
dumped = set()

def above(ls, i):
    k = i - 1
    while k >= 0 and "(frame" not in ls[k]: k -= 1
    return ls[k].strip() if k >= 0 else ""

def texts(ls, i, span):
    out = []
    for j in range(max(0, i - span), min(len(ls), i + span)):
        m = word.search(ls[j])
        if m: out.append("%+d %s" % (j - i, m.group(1)[:36]))
    return out

def done(win, at, ls):
    global found, flat
    # (A symbol that turned into another one in a motion: the one thing that stops Listy on GitHub's macOS 15.)
    where = [i for i, l in enumerate(ls) if "(flattened" in l]
    if where:
        flat += 1
        if len(flat_at) < 6: flat_at.append("%.2f near %s" % (at, " | ".join(texts(ls, where[0], 14)[:6]) or above(ls, where[0])))
        i = where[0]; key = above(ls, i)
        if key not in dumped and len(dumped) < 4:
            dumped.add(key)
            up, k, lim = [], i - 1, len(ls[i]) - len(ls[i].lstrip())
            while k >= 0 and len(up) < 14:
                d = len(ls[k]) - len(ls[k].lstrip())
                if d < lim and ls[k].strip(): up.append(ls[k].strip()[:120]); lim = d
                k -= 1
            print("FLATTREE %s %.2f, %d lines in this window, its words: %s" % (win[-6:], at, len(ls), " | ".join(m.group(1)[:24] for m in (word.search(x) for x in ls) if m)[:400]))
            for u in up: print("FLATTREE   above: " + u)
            for j in range(i, min(len(ls), i + 30)): print("FLATTREE   " + ls[j][:180])
    old = prev.get(win)
    prev[win] = ls
    if old is None: return
    before = set((old[i].strip(), above(old, i)) for i, l in enumerate(old) if "(flattened" in l or "(drawing" in l)
    for i, l in enumerate(ls):
        if "(flattened" not in l and "(drawing" not in l: continue
        if (l.strip(), above(ls, i)) in before: continue
        was = [old[j].strip()[:70] for j in range(max(0, i - 2), min(len(old), i + 3)) if re.search(r"\((text|image|drawing|flattened)", old[j])]
        strong = "(flattened" in l or "#:offset" in l or any(w.startswith("(text") for w in was)
        if not strong: continue
        near = texts(old, i, 45)
        key = (l.strip().split(" #:")[0], tuple(w for w in was if w.startswith("(text")), tuple(near[:5]))
        if key in seen: continue
        seen.add(key); found += 1
        if found > 40: continue
        print("TREE %s %.2f: %s | %s" % (win[-6:], at, l.strip()[:50], above(ls, i)[:44]))
        print("TREE    was: " + " ; ".join(was)[:300])
        print("TREE    near: " + " | ".join(near[:10])[:420])

win = at = None; ls = []
with open(sys.argv[1], errors="replace") as f:
    for l in f:
        m = head.match(l)
        if m:
            if win is not None: done(win, at, ls); frames += 1
            win, at, ls = m.group(1), float(m.group(2)), []
        else: ls.append(l.rstrip("\n"))
if win is not None: done(win, at, ls); frames += 1
print("TREE %d places redrawn in the middle of a motion, in %d frames" % (found, frames))
print("FLAT %d of %d frames have a symbol turning into another one%s" % (flat, frames, "".join("\nFLAT    at " + a for a in flat_at)))
