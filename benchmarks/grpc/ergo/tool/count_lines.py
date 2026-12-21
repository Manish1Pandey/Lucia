#!/usr/bin/env python3
# Lines of app code per screen (non-blank, non-comment, no import lines),
# after `dart format`. Generated protoc files are not counted; Lucia's
# hand-written client class is (lucia_grpc has no stub generator).
import json, os, re
os.chdir(os.path.join(os.path.dirname(__file__), '..'))
files = {
    'lucia_grpc + flutter_lucia': 'lib/screens/lucia_screen.dart',
    'package:grpc + Riverpod': 'lib/screens/riverpod_screen.dart',
    'package:grpc + BLoC': 'lib/screens/bloc_screen.dart',
}
res = {}
for name, f in files.items():
    lines = 0
    for l in open(f):
        s = l.strip()
        if not s or s.startswith('//') or s.startswith(('import ', 'export ')):
            continue
        lines += 1
    res[name] = lines
json.dump(res, open('lines.json', 'w'), indent=2)
for k, v in res.items():
    print(f'{k:28} {v:3} lines')
