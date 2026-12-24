#!/bin/bash
# Listy and Listy Admin are separate apps. Fails if anything of the admin's is in Listy: in its source, or, given a
# built app, in the program itself.
#   ./scripts/check-separate.sh ["build/Listy.app"]
cd "$(dirname "$0")/.." || exit 1
bad=0
# Making invites takes a private key, so Listy never has one, not even a throwaway one.
if grep -rnE "Signing\.PrivateKey|import ListySigning|LISTYADMIN1-|local\.listy\.codes|Listy Admin\"" Sources Widget --include='*.swift'; then
    echo "::error::The lines above belong in listy-admin, not in Listy."; bad=1
fi
if grep -nE "ListyAdmin|ListySigning|Admin/" project.yml || grep -nE 'name: "(ListyAdmin|ListySigning)"|"Admin/' Package.swift; then
    echo "::error::Listy's project files must not build anything from Admin/."; bad=1
fi
if [ -d Admin/Sources ] || git ls-files 2>/dev/null | grep -iE 'listy-?admin|ListySigning'; then
    echo "::error::Listy Admin's code has a private repository of its own, listy-admin. Keep it out of this one."; bad=1
fi
if [ -n "${1:-}" ]; then
    exe="$1/Contents/MacOS/Listy"
    [ -f "$exe" ] || { echo "::error::No Listy in $1"; exit 1; }
    # (LISTY1- is how an invite starts, so it has to be there: that shows the program's words can be read at all.)
    words="$(LC_ALL=C grep -aoE "LISTYADMIN|ListyAdmin|ListySigning|Listy Admin|Listy Codes|admin-pass|signing-key|Admin sign-in|Open Listy as admin|Curve25519O7SigningO10PrivateKey|Paste it in a message" "$exe" | sort -u)"
    if [ -n "$words" ]; then echo "$words"; echo "::error::The words above are the admin's, and they're inside Listy."; bad=1; fi
    if find "$1" -iname '*admin*' | grep .; then echo "::error::The files above are the admin's, and they're inside Listy."; bad=1; fi
fi
[ $bad = 0 ] && echo "Nothing of the admin's is in Listy."
exit $bad
