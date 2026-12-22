"""Summarise tool/fill_rebuild.sh output: min / median / max µs per rebuild
per contender over the rotations. Usage: python3 tool/rot_summary.py <file>"""
import re, statistics, sys
v = {}
for line in open(sys.argv[1]):
    m = re.match(r'r\d+ ROT (.+) ([\d.]+)$', line.strip())
    if m:
        v.setdefault(m.group(1), []).append(float(m.group(2)))
for k, xs in v.items():
    print(f'{k:28s} n={len(xs):2d} {min(xs):7.2f} / {statistics.median(xs):7.2f} / {max(xs):7.2f}')
