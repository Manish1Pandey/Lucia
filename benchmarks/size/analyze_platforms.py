"""Per-platform size table from sizes/<lib>/sizes.txt (written by size_all.sh on the bench Mac).

usage: python3 analyze_platforms.py   (run collect first: newest results/*_lucia-size_* copied to sizes/)
Brotli (-q 11) of the web payloads is computed here from the copied files (brotli CLI on the work Mac).
"""
import os, subprocess, glob, shutil

R = os.path.expanduser('~/Desktop/Lucia/benchmarks/size')
RES = os.path.expanduser('~/Desktop/Lucia/tools/remote/results')
names = ['baseline', 'lucia', 'getx', 'provider', 'riverpod', 'bloc', 'mobx', 'signals', 'redux']

# collect: newest results copy of each lib wins
for d in sorted(glob.glob(f'{RES}/*_lucia-size_*/sizes/*')):
    lib = os.path.basename(d)
    dst = f'{R}/sizes/{lib}'
    os.makedirs(dst, exist_ok=True)
    for f in os.listdir(d):
        shutil.copy2(f'{d}/{f}', f'{dst}/{f}')


def br(path):
    if not os.path.exists(path):
        return None
    out = subprocess.run(['brotli', '-q', '11', '-c', path], capture_output=True).stdout
    return len(out)


rows = {}
for n in names:
    p = f'{R}/sizes/{n}/sizes.txt'
    if not os.path.exists(p):
        continue
    d = {}
    for line in open(p):
        k, _, v = line.strip().partition('=')
        if v.isdigit():
            d[k] = int(v)
    for f, k in [('main.dart.js', 'web_js_br'), ('main.dart.wasm', 'wasm_wasm_br'), ('main.dart.mjs', 'wasm_mjs_br')]:
        b = br(f'{R}/sizes/{n}/{f}')
        if b:
            d[k] = b
    rows[n] = d

cols = [
    ('apk_arm64-v8a', 'APK arm64-v8a'),
    ('apk_arm64-v8a_libapp', 'libapp.so arm64'),
    ('apk_armeabi-v7a', 'APK armeabi-v7a'),
    ('apk_x86_64', 'APK x86_64'),
    ('aab', 'AAB file'),
    ('ios_runner_app', 'iOS Runner.app'),
    ('ios_app_binary', 'iOS App.framework/App (Dart AOT)'),
    ('ios_runner_app_zip', 'iOS Runner.app zip -9'),
    ('macos_app', 'macOS .app'),
    ('macos_app_binary', 'macOS App.framework/App (Dart AOT)'),
    ('web_js', 'web main.dart.js'),
    ('web_js_gz', 'web main.dart.js gzip'),
    ('web_js_br', 'web main.dart.js brotli'),
    ('wasm_wasm', 'wasm main.dart.wasm'),
    ('wasm_wasm_gz', 'wasm .wasm gzip'),
    ('wasm_wasm_br', 'wasm .wasm brotli'),
    ('wasm_mjs', 'wasm main.dart.mjs'),
    ('wasm_mjs_gz', 'wasm .mjs gzip'),
]
b = rows.get('baseline', {})
libs = [n for n in names if n != 'baseline' and n in rows]
print('| Measure (delta over baseline, bytes) | baseline total | ' + ' | '.join(libs) + ' | Lucia rank |')
print('|---|---:|' + '---:|' * len(libs) + '---|')
for k, label in cols:
    if k not in b:
        continue
    deltas = {n: rows[n][k] - b[k] for n in libs if k in rows[n]}
    order = sorted(deltas, key=deltas.get)
    rank = f"{order.index('lucia') + 1} of {len(order)}" if 'lucia' in deltas else '-'
    cells = []
    for n in libs:
        v = deltas.get(n)
        cells.append('-' if v is None else (f'**{v:+,}**' if n == order[0] else f'{v:+,}'))
    print(f'| {label} | {b[k]:,} | ' + ' | '.join(cells) + f' | {rank} |')
