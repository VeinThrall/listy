# (For finding out only.) Small pieces of SwiftUI, each in a window of its own, changed in the middle of a motion: which of
# them macOS draws with RenderBox (a "drawing" in what SwiftUI writes down), and which of them stop the program on this Mac.
./scripts/usual-mac.sh > /dev/null
sw_vers | tail -2
swiftc -O "$HERE/lab.swift" -o "$WORK/lab" 2> "$WORK/lab-build.txt" || { echo "LAB didn't build"; head -30 "$WORK/lab-build.txt"; }
if [ -x "$WORK/lab" ]; then
    for v in $("$WORK/lab" list); do
        SWIFTUI_PRINT_TREE=1 perl -e 'alarm 30; exec @ARGV' "$WORK/lab" "$v" > "$WORK/lab.txt" 2> "$WORK/lab-err.txt"
        code=$?
        if [ "$code" -eq 0 ]; then how=fine; else how="STOPPED ($code)"; fi
        echo "LAB $v: $how, frames $(grep -c '^View 0x' "$WORK/lab.txt"), drawings $(grep -c '(drawing' "$WORK/lab.txt"), with offset $(grep -c '(drawing #:offset' "$WORK/lab.txt"), flattened $(grep -c '(flattened' "$WORK/lab.txt"), texts $(grep -c '(text ' "$WORK/lab.txt")"
        grep -m 1 '(drawing' "$WORK/lab.txt" | sed 's/^ */LAB    first drawing: /' | cut -c1-160
        grep -m 1 '(flattened' "$WORK/lab.txt" | sed 's/^ */LAB    first flattened: /' | cut -c1-160
        case "$v" in glide-*)
            # How many places the big symbol was drawn at: two means it jumped, many means it glided.
            sed -n 's/.*(frame (\([-0-9.]*\) [-0-9.]*; \([0-9.]*\) \([0-9.]*\)).*/\2x\3 \1/p' "$WORK/lab.txt" | sort -u | awk '{n[$1]++} END {for (k in n) printf "LAB    size %s at %d places\n", k, n[k]}' ;;
        esac
        [ "$code" -eq 0 ] || grep -m 3 -i 'error\|fail\|abort' "$WORK/lab-err.txt" | sed 's/^/LAB    said: /' | cut -c1-200
        sleep 1
    done
fi
