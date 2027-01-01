"""Who made SwiftUI complain: the steps of a walk just before each complaint, and Listy's own functions in it.

   faults.py log WALK PROGRAM < (log show --style ndjson --backtrace …)
   faults.py debugger < what lldb said, with "bt" at each stop
"""
import collections, json, re, subprocess, sys

WHAT = ("publishing changes", "modifying state", "cycle", "occurs multiple times", "unsatisfiable", "layoutsubtree")


def names(program, uuid, frames):
    """Listy's functions among the frames. Their places are counted from where the program begins."""
    own = [f["imageOffset"] for f in frames if f.get("imageUUID", "").upper() == uuid]
    if not own:
        return []
    said = subprocess.run(["atos", "-o", program, "-l", "0x100000000"] + [hex(0x100000000 + o) for o in own], capture_output=True, text=True)
    return [re.sub(r" \(in Listy\)", "", s) for s in said.stdout.splitlines() if s]


def log(walk, program):
    said = subprocess.run(["dwarfdump", "--uuid", program], capture_output=True, text=True).stdout
    uuid = (re.search(r"UUID: ([0-9A-F-]+)", said) or [None, ""])[1]
    steps = [l.rstrip("\n").split(" ", 1) for l in open(walk, encoding="utf-8", errors="replace") if re.match(r"\d\d:\d\d:\d\d ", l)]
    seen = collections.OrderedDict()
    for line in sys.stdin:
        try:
            e = json.loads(line)
        except ValueError:
            continue
        text = e.get("eventMessage") or ""
        if not any(w in text.lower() for w in WHAT):
            continue
        frames = (e.get("backtrace") or {}).get("frames") or []
        at = e.get("timestamp", "")[11:19]
        before = [s for s in steps if s[0] <= at][-3:]
        key = (text[:90], tuple(f"{a} {b}" for a, b in before))
        seen.setdefault(key, [0, at, len(frames), names(program, uuid, frames) if key not in seen else []])[0] += 1
    for (text, before), (n, at, deep, own) in list(seen.items())[:12]:
        print(f"{n} times from {at}: {text}")
        for b in before:
            print("   after " + b[:200])
        print(f"   {deep} frames, Listy's own:" + ("" if own else " none"))
        for o in own[:25]:
            print("      " + o[:200])


def debugger():
    stacks = collections.Counter()
    for stop in re.split(r"(?=^\* thread #)", sys.stdin.read(), flags=re.M):
        frames = re.findall(r"frame #\d+: 0x[0-9a-f]+ ([^\n]+)", stop)
        if frames:
            stacks["\n".join([f"      {f[:170]}" for i, f in enumerate(frames) if i < 9 or f.startswith("Listy`")][:45])] += 1
    for stack, n in stacks.most_common(8):
        print(f"{n} times:\n{stack}")


log(*sys.argv[2:4]) if sys.argv[1] == "log" else debugger()
