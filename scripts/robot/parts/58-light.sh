# How much Listy uses while nobody touches it: the processor time it takes in a minute.
seconds() { ps -o time= -p "$PID" | awk -F'[:.]' '{ print ($1 * 60 + $2) * 100 + $3 }'; }
for how in "--demo-page today" "--demo-page orders --demo-tasks-view both" "--demo-page today --demo-desk --demo-desk-view both --demo-printer --demo-desk-only"; do
    # shellcheck disable=SC2086
    start $how
    sleep 12
    a="$(seconds)"; sleep 60; b="$(seconds)"
    try 144 "left alone for a minute ($how): $((b - a)) hundredths of a second" test $((b - a)) -lt 120
    ps -o rss= -p "$PID" | awk '{ print "  memory: " int($1 / 1024) " MB" }'
done
