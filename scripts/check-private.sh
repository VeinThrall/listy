#!/bin/bash
# Fails if a file that could hold someone's data, or anything that looks like a sign-in or a key, is in the repository.
# Runs first in every GitHub build. Listy's data belongs on people's own Macs.
cd "$(dirname "$0")/.." || exit 1
bad=0
while IFS= read -r -d '' f; do
    case "$(basename "$f")" in
        completed.json|tickets.json|manual-tasks.json|notes.json|sources-cache.json|receipt.json|config.json|*.json.kept*|\
        issued.json|admin-pass.txt|"Listy signing key"*|signing-key.sealed*|\
        *.ics|*.ical|*.token|*.cookies|.env|.env.*|"Prep sheet.md"|*.p12|*.pem|*.key|*.cer|*.keychain*|*.mobileprovision)
            echo "::error::This shouldn't be in the repository: $f"; bad=1 ;;
    esac
done < <(git ls-files -z)
# Google client secrets and API keys, GitHub and Canvas tokens, private keys, and signed invites (and admin passes from early builds).
LOOKS='GOCSPX-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{35}|gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|[0-9]{4,5}~[A-Za-z0-9]{40,}|LISTYKEY1-[A-Za-z0-9+/=]{40,}|LISTY(ADMIN)?1-[A-Za-z0-9_-]{40,}\.[A-Za-z0-9_-]{80,}'
if git grep -lIE "$LOOKS" -- . ':!scripts/check-private.sh'; then
    echo "::error::The files above have something in them that looks like a sign-in or a key."; bad=1
fi
[ $bad = 0 ] && echo "No data files, sign-ins or keys in the repository."
exit $bad
