# (For finding out only.) The small program from the skill, as it's written there: does it build, and does it say what the
# skill says it does?
./scripts/usual-mac.sh > /dev/null
sw_vers | tail -2
swiftc -O "$HERE/skill-lab.swift" -o "$WORK/lab" 2> "$WORK/lab-build.txt" || { echo "SKILL didn't build"; head -30 "$WORK/lab-build.txt"; }
if [ -x "$WORK/lab" ]; then
    for v in plain id other; do
        SWIFTUI_PRINT_TREE=1 perl -e 'alarm 30; exec @ARGV' "$WORK/lab" "$v" > "$WORK/tree.txt" 2> "$WORK/lab-err.txt"
        code=$?
        echo "SKILL $v: exit $code, frames $(grep -c '^View 0x' "$WORK/tree.txt"), flattened $(grep -c '(flattened' "$WORK/tree.txt")"
        sleep 1
    done
fi
