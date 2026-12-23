#!/bin/bash
# Makes the one-file installer: build/Install Listy.command, with the whole project packed inside.
# Send that single file to anyone with a Mac; they run it with:  bash "Install Listy.command"
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-$(date '+%Y-%m-%d')}"
OUT="build/Install Listy.command"
mkdir -p build
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# Only files git knows about go in, so a stray private file in this folder can't. (Add a new file to git first.)
git ls-files -z > "$TMP/tracked"
# (Listy Admin stays out: this file is for other people's Macs.)
while IFS= read -r -d '' f; do
    case "$f" in Admin/*|*.command|"START HERE.txt"|Support/Sounds/recordings/*|docs/*.jpg) continue ;; esac
    printf '%s\0' "$f"
done < "$TMP/tracked" > "$TMP/files"
[ -s "$TMP/files" ] || { echo "Nothing to pack: run this in Listy's git repository." >&2; exit 1; }
tar --null -czf "$TMP/payload.tgz" -T "$TMP/files"
sed "s/__VERSION__/$VERSION/" scripts/installer-header.sh > "$OUT"
base64 < "$TMP/payload.tgz" | tr -d '\n' >> "$OUT"
echo >> "$OUT"
chmod +x "$OUT"
echo "Done: $OUT"
