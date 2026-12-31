# For measuring only (with "waits"): the real app with a school term in the Mac's calendar and your own tasks, which sample data
# never goes through. How long do the calendars take, and does the window wait for them?
if [ -n "$WAITS" ]; then
    . "$HERE/real.sh"
    make_real; wipe
    calendars term 8 | tail -3
    echo "How long Listy's questions take in a program of its own:"; calendars time
    answer "$ID" yes
    fresh
    new_task "Robot homework tomorrow 5pm"
    hand menu Go Connections; sleep 1.2
    [ "$(setting appleEnabled)" = true ] || hand press --role checkbox "Show calendar events"
    sleep 1; hand press "Options"; sleep 0.8; hand press --role checkbox --nth 2 "0|1"; sleep 0.8
    echo "calendars on: $(setting appleEnabled), editing: $(setting appleWriteEnabled)"
    hand key cmd+3; sleep 2; shot term-calendar
    quit
    # A hundred tasks of your own, made from the one that was typed.
    python3 - "$DATA" <<'P'
import datetime as d, json, os, sys, uuid
at = os.path.join(sys.argv[1], "manual-tasks.json")
one = json.load(open(at))[0]
print("a task looks like this:", {k: v for k, v in one.items()})
now = d.datetime.now(d.timezone.utc).replace(microsecond=0, minute=0, second=0)
many = []
for n in range(100):
    t = dict(one, id=one["id"][:one["id"].rfind(":") + 1] + str(uuid.uuid4()).upper(), title="Robot task %d" % n)
    t["due"] = (now + d.timedelta(days=n % 40 - (0 if n < 60 else 12), hours=n % 10)).strftime("%Y-%m-%dT%H:%M:%SZ")
    many.append(t)
json.dump(many, open(at, "w"))
P
    # again: Listy as it opens on any other day.   heard NAME: what it said while it did that.
    again() { waits; heard=0; : > "$EVENTS"; real ${WAITS} ${also}; sleep 4; }
    step() { local what="$1"; shift; "$@" >/dev/null 2>&1; sleep "${pause:-1.6}"; say "  did  $what"; }
    # Four rounds: the calendars are read on the main thread in the first and the third, and in the background in the others.
    for round in 1 2 3 4; do
        also=""; [ $((round % 2)) = 1 ] && also="--demo-try here"
        again; say "  did  opening it, round $round ${also:+(read on the main thread)}"
        [ $round = 1 ] && shot term-open
        for n in 2 3 4 5 1; do step "page $n" hand key "cmd+$n"; done
        pause=3 step "Refresh" hand key cmd+r
        step "the calendar" hand key cmd+3
        for n in 1 2 3 4 5 6 7 8 9 10; do step "a week further ($n)" hand press "Forward"; done
        step "a month" hand press "Month"
        for n in 1 2 3; do step "a month further ($n)" hand press "Forward"; done
        [ $round = 1 ] && shot term-far
        step "today" hand press --role button "Today"
        step "a week again" hand press "Week"
        hand key cmd+1; sleep 1.5; waits
        step "a new task" hand key cmd+n
        hand type "Robot essay in 3 days 5pm"; sleep 0.6; waits
        pause=2.5 step "saved" hand key return
        hand key cmd+2; sleep 1.5; waits
        for n in 1 2 3; do pause=3 step "Robot task $((n + 3 * round)) is done" hand press --by "~Robot task $((n + 3 * round))" --role button "Done"; done
        [ $round = 1 ] && shot term-done
        step "Settings" hand key cmd+,
        step "General" hand press --role button "General"
        hand key cmd+w; sleep 3; say "  did  Settings closed"
    done
    offline
fi
