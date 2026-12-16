#!/usr/bin/env python3
"""Prints the newest Listy crash report in a readable form: why it stopped and the crashed thread's calls.
Used by the Mac checks so a crash on any Mac can be fixed from the build log."""
import glob, json, os, sys

# Which program's report: Listy by default; "xctest" for a unit-test crash.
names = sys.argv[1:] or ['Listy']
paths = []
for d in [os.path.expanduser('~/Library/Logs/DiagnosticReports'), '/Library/Logs/DiagnosticReports']:
    for n in names:
        paths += glob.glob(os.path.join(d, n + '*'))
if not paths:
    print('CRASH no crash report found'); sys.exit(0)
newest = max(paths, key=os.path.getmtime)
print('CRASH report:', os.path.basename(newest))
text = open(newest, errors='replace').read()
try:
    head, body = text.split('\n', 1)
    r = json.loads(body)
except Exception:
    print('\n'.join('CRASH ' + l for l in text.splitlines()[:150])); sys.exit(0)
print('CRASH os:', r.get('osVersion', {}).get('train'), r.get('osVersion', {}).get('build'), 'cpu:', r.get('cpuType'))
print('CRASH exception:', json.dumps(r.get('exception')))
print('CRASH termination:', json.dumps(r.get('termination'))[:600])
for k in ('asi', 'lastExceptionBacktrace'):
    if k in r: print('CRASH', k, json.dumps(r[k])[:1500])
images = r.get('usedImages', [])
threads = r.get('threads', [])
crashed = next((t for t in threads if t.get('triggered')), threads[0] if threads else {})
print('CRASH thread:', crashed.get('name') or crashed.get('queue') or '')
for f in crashed.get('frames', [])[:60]:
    img = images[f['imageIndex']]['name'] if 'imageIndex' in f and f['imageIndex'] < len(images) else '?'
    print('CRASH   ', img, f.get('symbol', hex(f.get('imageOffset', 0))), f.get('sourceFile', ''), f.get('sourceLine', ''))
