#!/usr/bin/env python3
"""FR-37 report: code size of each app (from source) plus the device
measurements in build/scale_<app>.json, written to RESULTS.md."""
import json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPS = {'lucia': 'Lucia', 'bloc': 'BLoC'}


def code_size(folder):
    lines = classes = 0
    for name in sorted(os.listdir(folder)):
        text = open(os.path.join(folder, name)).read()
        text = re.sub(r'/\*.*?\*/', '', text, flags=re.S)
        for line in text.splitlines():
            s = line.strip()
            if not s or s.startswith('//') or s.startswith('import ') or s.startswith('export '):
                continue
            lines += 1
            if re.match(r'^(abstract |sealed |final |base )*(class|mixin|enum) ', s):
                classes += 1
            elif re.match(r'^typedef \w+ = \(', s):
                classes += 1  # a record type stands in for a state class
    return lines, classes


def frames(data, key):
    f = data.get(key) or {}
    return (f.get('average_frame_build_time_millis'), f.get('90th_percentile_frame_build_time_millis'),
            f.get('average_frame_rasterizer_time_millis'), f.get('missed_frame_build_budget_count'))


def main():
    rows = {}
    for app, label in APPS.items():
        lines, classes = code_size(os.path.join(ROOT, 'lib', f'{app}_app'))
        path = os.path.join(ROOT, 'build', f'scale_{app}.json')
        data = json.load(open(path)) if os.path.exists(path) else None
        rows[label] = (lines, classes, data)
    print(json.dumps({k: {'lines': v[0], 'classes': v[1], 'device': v[2] is not None} for k, v in rows.items()}, indent=1))
    return rows


if __name__ == '__main__':
    main()
