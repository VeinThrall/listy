"""Reads what macOS's `sample` wrote about a program and says where its main thread's processor time went: Listy's own parts
(with everything they set off), everyone's, what was running at that very moment, and the way there. Time spent waiting for
somebody else (the screen, another thread) is counted apart. Used by scripts/speed.sh."""
import re
import sys

line_of = re.compile(r"^(?P<lead>[ +!:|]*?)(?P<count>\d+) (?P<name>.+?)(?:  \(in (?P<where>[^)]+)\).*)?$")
waits = re.compile(r"^(mach_msg\w*trap|semaphore_\w*trap|__psynch_\w+|__ulock_wait\w*|__workq_kernreturn|kevent\w*|__semwait_signal\w*|swtch_pri|__select|poll|__wait4|usleep)$")
dull = re.compile(r"^(start|main|Listy_main|NSApplicationMain|\?\?\?|-\[NSApplication|__CFRunLoop|_?CFRunLoop|RunCurrentEvent|ReceiveNextEvent|_BlockUntil|_DPSNextEvent|_DPSBlock|"
                  r"specialized thunk|partial apply|thunk for|closure #|<deduplicated)")


class Node:
    def __init__(self, column, count, name, where):
        self.column, self.count, self.name, self.where, self.under, self.busy = column, count, name, where, [], 0


def read(lines):
    """The main thread's calls, as a tree."""
    start = next((i for i, l in enumerate(lines) if l.startswith("Call graph:")), None)
    if start is None:
        sys.exit("nothing was written down")
    threads, stack, main = [], [], False
    for raw in lines[start + 1:]:
        if raw.startswith("Total number in stack") or raw.startswith("Sort by top"):
            break
        m = line_of.match(raw)
        if not m:
            continue
        n = Node(len(m["lead"]), int(m["count"]), m["name"].strip(), m["where"])
        if n.where is None and n.name.startswith("Thread_"):
            main = "main-thread" in n.name or "Main Thread" in n.name
            stack = [n]
            if main:
                threads.append(n)
            continue
        if not main:
            continue
        while len(stack) > 1 and stack[-1].column >= n.column:
            stack.pop()
        stack[-1].under.append(n)
        stack.append(n)
    return threads


idle, waiting, ways, everyone, moment = 0, {}, {}, {}, {}


def count(n, above):
    """How much of a call was work, not waiting. Each name counts once per way down."""
    global idle
    own = n.count - sum(c.count for c in n.under)
    n.busy = 0
    if own > 0:
        held = any("DemoSpeed.hold" in name for name, _ in above)
        if waits.match(n.name) or held:
            if held or any(name == "__CFRunLoopServiceMachPort" for name, _ in above):
                idle += own
            else:
                # (What was asked for: the last call before the system's own.)
                asked = next((name for name, where in reversed(above) if where not in ("libsystem_kernel.dylib", "libsystem_pthread.dylib", "libdispatch.dylib")
                              and not name.startswith("mach_msg")), n.name)
                waiting[asked] = waiting.get(asked, 0) + own
                there = tuple(name for name, _ in above if not dull.match(name))
                ways[there] = ways.get(there, 0) + own
        else:
            n.busy = own
            moment[(n.name, n.where)] = moment.get((n.name, n.where), 0) + own
    here = (n.name, n.where)
    first = here not in above
    above.append(here)
    n.busy += sum(count(c, above) for c in n.under)
    above.pop()
    if first and n.busy:
        everyone[here] = everyone.get(here, 0) + n.busy
    return n.busy


def way(n, busy, depth=0, room=[170]):
    """The way there: only what takes at least a fiftieth, and no line for a call that only passes it on."""
    for c in sorted(n.under, key=lambda c: -c.busy):
        if c.busy * 50 < busy or room[0] <= 0:
            continue
        passes = any(d.busy >= c.busy * 0.97 for d in c.under)
        shown = not dull.match(c.name) and (not passes or c.where == "Listy")
        if shown:
            room[0] -= 1
            print(f"{'  ' * min(depth, 40)}{100 * c.busy / busy:.0f}% {c.name[:120]}{'' if c.where != 'Listy' else '  <- Listy'}")
        way(c, busy, depth + (1 if shown else 0), room)


sys.setrecursionlimit(20000)
lines = sys.stdin.read().splitlines()
threads = read(lines)
total = sum(t.count for t in threads)
busy = max(1, sum(count(t, []) for t in threads))
print(f"main thread: worked in {busy} of {total} samples, waited for others in {sum(waiting.values())}, rested in {idle}")
for name, n in sorted(waiting.items(), key=lambda x: -x[1])[:6]:
    if n * 50 >= total:
        print(f"   waited {100 * n / total:4.1f}%  {name[:150]}")
for there, n in sorted(ways.items(), key=lambda x: -x[1])[:4]:
    if n * 100 >= total:
        print(f"-- the way to {n} of the waits (the first and the last calls)")
        for name in (there if len(there) <= 60 else there[:14] + ("...",) + there[-46:]):
            print(f"      {name[:150]}")
print("-- Listy's own, with all they set off")
own = [(name, n) for (name, where), n in everyone.items() if where == "Listy"]
for name, n in sorted(own, key=lambda x: -x[1])[:45]:
    if n * 100 >= busy:
        print(f"{100 * n / busy:5.1f}%  {name[:170]}")
print("-- everyone's")
shown = 0
for (name, where), n in sorted(everyone.items(), key=lambda x: -x[1]):
    if where in ("Listy", None) or dull.match(name) or n * 50 < busy:
        continue
    print(f"{100 * n / busy:5.1f}%  {name[:130]}  ({where})")
    shown += 1
    if shown >= 60:
        break
print("-- running at that moment")
for (name, where), n in sorted(moment.items(), key=lambda x: -x[1])[:25]:
    print(f"{100 * n / busy:5.1f}%  {name[:130]}  ({where})")
print("-- the way there")
for t in threads:
    way(t, busy)
