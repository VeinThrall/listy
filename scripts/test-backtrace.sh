#!/bin/bash
# Runs the unit tests once in the debugger and prints where they stopped.
# Used by the GitHub checks when `swift test` crashes without saying why.
BUNDLE="$(find .build -maxdepth 5 -name 'ListyPackageTests.xctest' -type d | head -1)"
[ -n "$BUNDLE" ] || { echo "No test bundle found"; exit 0; }
BIN="$BUNDLE/Contents/MacOS/ListyPackageTests"
HELPER="$(dirname "$(xcrun --find swift)")/../libexec/swift/pm/swiftpm-testing-helper"
echo "== Running the tests in the debugger: $BUNDLE"
if [ -x "$HELPER" ] && [ -f "$BIN" ]; then
    # The tests use Swift Testing, which `swift test` runs through this helper.
    lldb --batch -o "run" -o "bt 30" -o "quit" -- "$HELPER" --test-bundle-path "$BIN" "$BIN" --testing-library swift-testing 2>&1 | tail -70
else
    lldb --batch -o "run" -o "bt 30" -o "quit" -- "$(xcrun --find xctest)" "$BUNDLE" 2>&1 | tail -70
fi
exit 0
