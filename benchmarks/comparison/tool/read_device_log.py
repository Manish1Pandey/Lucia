"""Reads the per-library LUCIA_BENCH lines from a device log and prints
medians per library and metric (the latest round's samples)."""
import json, sys

def latest(path):
    out = {}
    for l in open(path).read().splitlines():
        if 'LUCIA_BENCH ' not in l:
            continue
        try:
            d = json.loads(l.split('LUCIA_BENCH ', 1)[1])
        except json.JSONDecodeError:
            continue
        if 'lib' in d:
            out[d['lib']] = (d['round'], d['samples'])
    return out

if __name__ == '__main__':
    keys = ['us_build_median', 'us_raster_median', 'us_per_add_wall', 'ns_plain', 'ns_derived', 'ns_collection']
    print('lib'.ljust(13), 'rounds', *[k.rjust(17) for k in keys])
    for lib, (rnd, m) in latest(sys.argv[1]).items():
        def med(v):
            v = sorted(v); return v[len(v) // 2]
        print(lib.ljust(13), str(rnd + 1).rjust(6), *[(str(round(med(m[k]), 1)) if k in m else '-').rjust(17) for k in keys])
