# Counts code lines (non-blank, non-comment) and classes per client.
# Generated *.g.dart / *.chopper.dart files are excluded (and not opened).
import re, sys, json, os
os.chdir(os.path.join(os.path.dirname(__file__), '..'))
files = {
  'lucia_net': ['lib/clients/lucia_net_client.dart'],
  'http': ['lib/clients/http_client.dart'],
  'dio': ['lib/clients/dio_client.dart', 'lib/clients/dio_shared.dart'],
  'chopper': ['lib/clients/chopper_client.dart'],
  'retrofit': ['lib/clients/retrofit_client.dart', 'lib/clients/dio_shared.dart'],
  'GetConnect': ['lib/clients/getconnect_client.dart'],
}
res = {}
for name, fs in files.items():
    lines = classes = 0
    for f in fs:
        for l in open(f):
            s = l.strip()
            if not s or s.startswith('//'): continue
            if s.startswith(('import ', 'part ')): continue
            lines += 1
            if re.match(r'^(abstract |final |sealed |base )*class ', s): classes += 1
    res[name] = {'lines': lines, 'classes': classes}
json.dump(res, open('results/lines.json', 'w'), indent=2)
for k, v in res.items(): print(f"{k:12} {v['lines']:4} lines {v['classes']} classes")
