"""Best-effort reconstruction of packages/lucia + flutter_lucia lib/ at a past time from
~/Desktop/lucia-backups-2026-12-19/*.pre_* (each backup = the file just before an edit).
usage: reconstruct.py HH:MM outdir   -> outdir/{lucia,flutter_lucia}/{lib,pubspec.yaml}
For each current file: earliest backup taken at/after the cutoff wins, else the current file.
Files whose first version is newer than the cutoff are dropped if no backup predates... (kept; unused libs cost 0).
"""
import os, sys, shutil, glob, time, datetime
cut, out = sys.argv[1], sys.argv[2]
B = os.path.expanduser('~/Desktop/lucia-backups-2026-12-19')
P = os.path.expanduser('~/Desktop/Lucia/packages')
day = datetime.datetime(2026, 12, 19, *map(int, cut.split(':'))).timestamp()
backs = {}
for f in os.listdir(B):
    if '.pre_' not in f: continue
    base = f.split('.pre_')[0]
    backs.setdefault(base, []).append((os.path.getmtime(f'{B}/{f}'), f'{B}/{f}'))
log = []
for pkg in ('lucia', 'flutter_lucia'):
    src = f'{P}/{pkg}'; dst = f'{out}/{pkg}'
    shutil.rmtree(dst, ignore_errors=True)
    shutil.copytree(f'{src}/lib', f'{dst}/lib'); shutil.copy(f'{src}/pubspec.yaml', f'{dst}/pubspec.yaml')
    for root, _, files in os.walk(f'{dst}/lib'):
        for fn in files:
            if not fn.endswith('.dart'): continue
            cur = os.path.join(root, fn)
            rel = os.path.relpath(cur, dst)
            if os.path.getmtime(f'{src}/{rel}') < day: continue  # unchanged since cutoff
            cands = backs.get(f'{pkg}_{fn}', []) + backs.get(fn, [])
            ispart = open(cur).read().lstrip().startswith('part of')
            ok = []
            for t, p in cands:
                if t < day: continue
                if fn in ('services.dart', 'annotations.dart', 'file_storage.dart'):
                    if open(p).read().lstrip().startswith('part of') != ispart: continue
                ok.append((t, p))
            if ok:
                t, p = min(ok); shutil.copy(p, cur); log.append(f'{rel}: {os.path.basename(p)} ({time.strftime("%H:%M", time.localtime(t))})')
            else:
                log.append(f'{rel}: NO BACKUP after cutoff, current kept')
print('\n'.join(log))
