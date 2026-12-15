#!/bin/bash
# Double-click this file in Finder to build Animo Deadlines and put it in your Applications folder.
# The first time, macOS may ask: right-click this file, choose Open, then click Open.
# It runs the same steps as the one-file installer: checks, build, install, shortcuts and a DMG.
set -uo pipefail
cd "$(dirname "$0")" || exit 1
chmod +x scripts/*.sh 2>/dev/null
if ! ./scripts/make-installer.sh "from folder" >/dev/null; then
    osascript -e 'display dialog "Couldn'"'"'t prepare the installer from this folder. Use the one-file installer instead." buttons {"OK"} default button 1 with title "Animo Deadlines"' >/dev/null 2>&1
    exit 1
fi
exec bash "build/Install Animo Deadlines.command"
