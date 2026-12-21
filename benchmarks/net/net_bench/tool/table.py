#!/usr/bin/env python3
"""Prints the markdown table for results/net_bench.json (medians over the
rounds; min in brackets for timings)."""
import json, os, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
clients = ['lucia_net', 'lucia_net_before', 'http', 'dio', 'raw']
rows = [
    ('seq', 'ops_per_s', 'Sequential GET, req/s', True),
    ('seq', 'cpu_us_per_op', 'Sequential CPU, µs/request', False),
    ('par16', 'ops_per_s', '16 concurrent, req/s', True),
    ('par16', 'cpu_us_per_op', '16 concurrent CPU, µs/request', False),
    ('par64', 'ops_per_s', '64 concurrent, req/s', True),
    ('par64', 'cpu_us_per_op', '64 concurrent CPU, µs/request', False),
    ('download', 'ms', '5 MiB download, ms', False),
    ('json', 'ms', 'JSON 4.6 MB → 20,000 models, ms', False),
    ('json', 'cpu_ms_per_op', 'JSON CPU, ms', False),
    ('json_slow', 'ms', 'JSON over a ~32 MB/s link (~145 ms transfer), ms', False),
    ('upload', 'ms', '10 MiB upload, ms', False),
    ('upload', 'cpu_ms_per_op', '10 MiB upload CPU, ms', False),
    ('mem_download', 'peak_rss_growth_mb', 'Peak RSS growth, 5× 5 MiB download, MB', False),
    ('mem_json', 'peak_rss_growth_mb', 'Peak RSS growth, 5× JSON decode, MB', False),
    ('mem_upload', 'peak_rss_growth_mb', 'Peak RSS growth, 5× 10 MiB upload, MB', False),
    ('cancel', 'fail_ms', 'Cancel → call fails, ms', False),
    ('cancel', 'server_close_ms', 'Cancel → server sees close, ms', False),
    ('retry', 'overhead_ms', 'Retry 503,503,200 (waits 150 ms): overhead, ms', False),
    ('timeout', 'late_ms', '100 ms timeout fires late by, ms', False),
    ('timeout', 'server_close_late_ms', 'Timeout → socket closed, late by, ms', False),
]
def fmt(v):
    return f'{v:,.0f}' if abs(v) >= 100 else (f'{v:.1f}' if abs(v) >= 10 else f'{v:.2f}' if abs(v) >= 1 else f'{v:.3f}')
if __name__ == '__main__':
    data = json.load(open(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'results', 'net_bench.json')))['summary']
    print('| Row | ' + ' | '.join(clients) + ' | lucia_net vs best other |')
    print('|---|' + '---:|' * len(clients) + '---|')
    for sc, key, label, higher in rows:
        per = data.get(sc, {})
        vals = {c: per[c][key]['median'] for c in clients if c in per and key in per[c]}
        cells = [fmt(vals[c]) if c in vals else 'n/a' for c in clients]
        others = {c: v for c, v in vals.items() if c in ('http', 'dio')}
        verdict = ''
        if 'lucia_net' in vals and others:
            best_c = (max if higher else min)(others, key=others.get)
            l, b = vals['lucia_net'], others[best_c]
            if b != 0 and l != 0:
                ratio = (l / b) if higher else (b / l)
                verdict = f"{'win' if ratio > 1.05 else 'loss' if ratio < 0.95 else 'tie'} ×{ratio:.2f} vs {best_c}"
        print(f'| {label} | ' + ' | '.join(cells) + f' | {verdict} |')
