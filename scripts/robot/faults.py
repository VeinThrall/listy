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
    """Each stop once, with how often: why it stopped, what was thrown, and the way there. What nobody asked for comes first."""
    said = sys.stdin.read()
    for end in re.findall(r"^Process \d+ exited[^\n]*", said, flags=re.M):
        print(end)
    stacks, first = collections.Counter(), {}
    for stop in re.split(r"(?=^\* thread #)", said, flags=re.M):
        frames = re.findall(r"frame #\d+: 0x[0-9a-f]+ ([^\n]+)", stop)
        if not frames:
            continue
        reason = (re.search(r"stop reason = ([^\n]+)", stop) or [None, "?"])[1]
        thrown = "objc_exception_throw" in frames[0]
        unasked = "breakpoint" not in reason and "SIGSTOP" not in reason
        fault = "_os_log_fault_impl" in frames[0]
        keep = [f"      {f[:170]}" for i, f in enumerate(frames) if i < 30 or thrown or unasked or fault or f.startswith("Listy`")]
        what = (re.search(r"expression -l objc[^\n]*\n(.*?)(?=\n\(lldb\)|\n\* thread|\Z)", stop, flags=re.S) or [None, ""])[1].strip()
        key = "\n".join([f"   {re.sub(r'0x[0-9a-f]+', '0x…', reason)[:200]}"] + ([f"   thrown: {what[:700]}"] if thrown else []) + keep[:110])
        stacks[key] += 1
        first.setdefault(key, (0 if unasked else 1 if thrown else 2 if fault else 3, stop if thrown or unasked else ""))
    for key, n in sorted(stacks.items(), key=lambda kv: (first[kv[0]][0], -kv[1]))[:10]:
        print(f"{n} times:\n{key}")


log(*sys.argv[2:4]) if sys.argv[1] == "log" else debugger()
