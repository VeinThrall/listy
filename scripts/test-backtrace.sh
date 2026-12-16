#!/bin/bash
# Runs the unit tests once in the debugger and prints where they stopped.
# Used by the GitHub checks when `swift test` crashes without saying why.
BUNDLE="$(find .build -maxdepth 4 -name 'ListyPackageTests.xctest' | head -1)"
[ -n "$BUNDLE" ] || { echo "No test bundle found"; exit 0; }
echo "== Running the tests in the debugger: $BUNDLE"
lldb --batch -o "run" -o "bt 30" -o "quit" -- "$(xcrun --find xctest)" "$BUNDLE" 2>&1 | tail -70
exit 0
