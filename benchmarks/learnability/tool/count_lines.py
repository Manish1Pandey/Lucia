"""Rows 36/38 counter (fill 2026-12-21): `dart format` a copy of each file
(default 80 columns), then count non-blank lines that are not comments
(`//`, `///`); imports count. App = lib/*.dart, tests = test/*.dart, both
without generated files (*.g.dart) and backups (*.pre_*).
App types = class / enum / mixin / extension type / typedef declarations
in lib (generated files excluded).
Usage: python3 tool/count_lines.py <app dir>..."""
import glob, os, re, shutil, subprocess, sys, tempfile

DECL = re.compile(r'^\s*(abstract |final |base |sealed |interface |mixin )*(class|enum|mixin|typedef|extension type) ')


def count(paths):
    lines = types = 0
    with tempfile.TemporaryDirectory() as d:
        copies = []
        for i, p in enumerate(paths):
            c = os.path.join(d, f'{i}.dart'); shutil.copy(p, c); copies.append(c)
        if copies:
            subprocess.run(['dart', 'format', *copies], capture_output=True)
        for c in copies:
            for raw in open(c):
                s = raw.strip()
                if not s or s.startswith('//'):
                    continue
                lines += 1
                if DECL.match(raw):
                    types += 1
    return lines, types


def files(app, sub):
    return sorted(p for p in glob.glob(os.path.join(app, sub, '**', '*.dart'), recursive=True)
                  if not p.endswith('.g.dart') and '.pre_' not in p)


for app in sys.argv[1:]:
    a, t = count(files(app, 'lib'))
    b, _ = count(files(app, 'test'))
    print(f'{os.path.basename(app.rstrip("/"))}: app lines {a}, app types {t}, test lines {b}')
