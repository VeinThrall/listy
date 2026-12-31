"""Reads what macOS's `sample` wrote about a program and says where its main thread's time went: Listy's own parts (with
everything they set off), everyone's, and what was running at that very moment. Used by scripts/speed.sh."""
import re
import sys

line_of = re.compile(r"^(?P<lead>[ +!:|]*?)(?P<count>\d+) (?P<name>.+?)(?:  \(in (?P<where>[^)]+)\).*)?$")
lines = sys.stdin.read().splitlines()
start = next((i for i, l in enumerate(lines) if l.startswith("Call graph:")), None)
if start is None:
    sys.exit("nothing was written down")

everyone, listy, total, idle, stack, main = {}, {}, 0, 0, [], False
for raw in lines[start + 1:]:
    if raw.startswith("Total number in stack") or raw.startswith("Sort by top"):
        break
    m = line_of.match(raw)
    if not m:
        continue
    column, count, name, where = len(m["lead"]), int(m["count"]), m["name"].strip(), m["where"]
    if where is None and name.startswith("Thread_"):
        main = "main-thread" in name or "Main Thread" in name
        stack = []
        total += count if main else 0
        continue
    if not main:
        continue
    while stack and stack[-1][0] >= column:
        stack.pop()
    above = {n for _, n in stack}
    if name not in above:
        everyone[(name, where)] = everyone.get((name, where), 0) + count
        if where == "Listy":
            listy[name] = listy.get(name, 0) + count
    # (Held at the very start until sample was looking.)
    if where == "Listy" and "DemoSpeed.hold" in name:
        idle += count
        del listy[name]
    if name in ("mach_msg", "mach_msg2_trap", "mach_msg_trap") and "__CFRunLoopServiceMachPort" in above:
        idle += count if not above & {"mach_msg", "mach_msg2_trap", "mach_msg_trap"} else 0
    stack.append((column, name))

busy = max(1, total - idle)
print(f"main thread: busy in {busy} of {total} samples")
print("-- Listy's own, with all they set off")
for name, n in sorted(listy.items(), key=lambda x: -x[1])[:45]:
    if n * 100 >= busy:
        print(f"{100 * n / busy:5.1f}%  {name[:170]}")
print("-- everyone's")
dull = re.compile(r"^(start|main|NSApplicationMain|\?\?\?|-\[NSApplication|__CFRunLoop|_?CFRunLoop|RunCurrentEvent|ReceiveNextEvent|_BlockUntil|_DPSNextEvent)")
shown = 0
for (name, where), n in sorted(everyone.items(), key=lambda x: -x[1]):
    if where == "Listy" or dull.match(name) or n * 50 < busy:
        continue
    print(f"{100 * n / busy:5.1f}%  {name[:130]}  ({where})")
    shown += 1
    if shown >= 45:
        break
print("-- running at that moment, on every thread")
top = next((i for i, l in enumerate(lines) if l.startswith("Sort by top")), None)
if top is not None:
    for l in lines[top + 1:top + 31]:
        if not l.strip():
            break
        print("  " + l.strip()[:150])
