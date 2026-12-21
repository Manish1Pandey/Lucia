#!/usr/bin/env python3
"""Rebuild lib/src/core.dart + lib/src/core/*.dart as they were at a given time today.
For each file: the earliest backup taken after T (backup = content just before an edit), else the current file.
usage: reconstruct.py HH:MM:SS outdir"""
import os, sys, re, glob, shutil, datetime
B = os.path.expanduser('~/Desktop/lucia-backups-2026-12-19')
L = os.path.expanduser('~/Desktop/Lucia/packages/lucia/lib/src')
T, out = sys.argv[1], sys.argv[2]
day = datetime.datetime(2026, 12, 19)
h, m, s = map(int, T.split(':'))
tt = (day + datetime.timedelta(hours=h, minutes=m, seconds=s)).timestamp()
names = ['core.dart'] + ['core/' + f for f in sorted(os.listdir(L + '/core')) if f.endswith('.dart')]
os.makedirs(out + '/core', exist_ok=True)
for n in names:
    base = os.path.basename(n)
    cands = glob.glob(f'{B}/{base}.pre_*') + glob.glob(f'{B}/packages_lucia_lib_src_core_{base}.pre_*')
    if n == 'core.dart':
        cands = glob.glob(f'{B}/core.dart.pre_*')
    cands = [c for c in cands if os.path.getmtime(c) > tt]
    if cands:
        src = min(cands, key=os.path.getmtime)
    else:
        src = f'{L}/{n}'
    shutil.copyfile(src, f'{out}/{n}')
    print(f'{n:40s} <- {os.path.basename(src)}')
