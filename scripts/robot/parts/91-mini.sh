# Finding out: how long a window takes to go into the Dock and to come back, for Listy and for an app of Apple's.
case " $PARTS " in *" mini "*) ;; *) return 0 ;; esac
timed() { local t; t=$(python3 -c 'import time; print(time.time())'); "$@" > /dev/null 2>&1; python3 -c "import time; print(round(time.time() - $t, 2), 's')"; }
start --demo-page today
( sleep 1.5; sample "$PID" 3 -mayDie -file "$WORK/mini.txt" > /dev/null 2>&1 ) &
hand key cmd+m; echo "it answers after $(timed hand count "~")"; wait
grep -A70 'Call graph' "$WORK/mini.txt" | cut -c1-170 | head -90
hand key cmd+1; echo "back: it answers after $(timed hand count "~")"
quit
open -a TextEdit; sleep 4; hand --app TextEdit key cmd+n; sleep 1.5
hand --app TextEdit windows | head -5
hand --app TextEdit key cmd+m; echo "TextEdit answers after $(timed hand --app TextEdit count "~")"
pkill -x TextEdit
