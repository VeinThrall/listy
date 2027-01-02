#!/usr/bin/env python3
"""Listy stops opening when it can't get a signed update notice, so nothing goes out before the notice is up.
Fails unless the address in Info.plist answers, without signing in, with a notice that the admin's key signed and
that lets this version open. Needs OpenSSL 3 (GitHub's Linux machines have it).
    python3 scripts/check-notice.py [another address, or a file]"""
import base64, json, pathlib, plistlib, re, subprocess, sys, tempfile, urllib.request

root = pathlib.Path(__file__).resolve().parent.parent
info = plistlib.loads((root / "Support/Info.plist").read_bytes())
where = sys.argv[1] if len(sys.argv) > 1 else info.get("ListyStatusURL")
if not where:
    print("This Listy doesn't use an update notice.")
    sys.exit(0)


def stop(why):
    sys.exit(f"::error::{where}: {why}")


def order(release):
    """1.2.0-alpha.1 comes before 1.2.0-beta.1, and both come before 1.2.0."""
    number, _, stage = release.partition("-")
    return ([int(n) for n in number.split(".")], stage == "",
            [(not p.isdigit(), int(p) if p.isdigit() else 0, p) for p in stage.split(".")])


try:
    if where.startswith("https://"):
        with urllib.request.urlopen(where, timeout=30) as answer:
            data = answer.read(1_000_000)
    else:
        data = pathlib.Path(where).read_bytes()
except OSError as why:
    stop(f"no notice there ({why})")

try:
    envelope = json.loads(data)
    said = base64.b64decode(envelope["status"], validate=True)
    signature = base64.b64decode(envelope["sig"], validate=True)
except (ValueError, KeyError, TypeError):
    stop("that isn't a Listy notice")

key = base64.b64decode((root / "Support/access-public-key.txt").read_text().strip())
with tempfile.TemporaryDirectory() as folder:
    files = {"key": bytes.fromhex("302a300506032b6570032100") + key, "said": said, "signature": signature}
    for name, content in files.items():
        pathlib.Path(folder, name).write_bytes(content)
    checked = subprocess.run(["openssl", "pkeyutl", "-verify", "-pubin", "-keyform", "DER", "-inkey", "key", "-rawin",
                              "-in", "said", "-sigfile", "signature"], cwd=folder, capture_output=True, text=True)
if checked.returncode != 0:
    stop("the admin's key didn't sign that notice " + re.sub(r"\s+", " ", checked.stdout + checked.stderr))

notice = json.loads(said)
if order(info["ListyRelease"]) < order(notice["minimum"]):
    stop(f"it only lets {notice['minimum']} and newer open, and this is {info['ListyRelease']}")
print(f"The update notice is up and signed: newest {notice['latest']}, oldest allowed {notice['minimum']}, "
      f"{len(notice['revoked'])} invites switched off.")
