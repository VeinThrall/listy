#!/bin/bash
# Makes the one-file installer: build/Install Animo Deadlines.command, with the whole project packed inside.
# Send that single file to anyone with a Mac; they run it with:  bash "Install Animo Deadlines.command"
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-$(date '+%Y-%m-%d')}"
OUT="build/Install Animo Deadlines.command"
mkdir -p build
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
tar --exclude='./.git' --exclude='.git' --exclude='./.build' --exclude='.build' --exclude='./build' --exclude='build' --exclude='*.command' \
    --exclude='./START HERE.txt' --exclude='START HERE.txt' --exclude='.DS_Store' \
    -czf "$TMP/payload.tgz" .
sed "s/__VERSION__/$VERSION/" scripts/installer-header.sh > "$OUT"
base64 < "$TMP/payload.tgz" | tr -d '\n' >> "$OUT"
echo >> "$OUT"
chmod +x "$OUT"
echo "Done: $OUT"
