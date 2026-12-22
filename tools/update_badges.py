#!/usr/bin/env python3
"""Keeps the numbers in the README badges true.

Reads:
  * each package's version from packages/<name>/pubspec.yaml;
  * the Win / Tie / Loss counts from SCORECARD_DRAFT.md ("**Win N, Tie N, Loss N");
  * each package's passing-test count, from a real `flutter test` run (--run)
    or from the counts saved by the last run (tools/test_counts.json).
Writes the version, test and scorecard badges in README.md and in every
packages/<name>/README.md, and the result table in README.md.

Usage, from the repository root:
  python3 tools/update_badges.py          # use the saved test counts
  python3 tools/update_badges.py --run    # run every package's tests first
  python3 tools/update_badges.py --check  # change nothing; exit 1 if a badge is out of date
A failing test run updates nothing.
"""
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PACKAGES = ['lucia', 'flutter_lucia', 'lucia_router', 'lucia_net',
            'lucia_grpc', 'lucia_paths', 'lucia_test', 'lucia_lint']
COUNTS = os.path.join(ROOT, 'tools', 'test_counts.json')


def read(path):
    with open(os.path.join(ROOT, path)) as f:
        return f.read()


def version(package):
    m = re.search(r'^version:\s*(\S+)', read(f'packages/{package}/pubspec.yaml'), re.M)
    return m.group(1)


def run_tests(package):
    """Passing tests of one package, from `flutter test`; None if any failed."""
    out = subprocess.run(['flutter', 'test'], cwd=os.path.join(ROOT, 'packages', package),
                         capture_output=True, text=True).stdout
    last = [l for l in out.splitlines() if 'All tests passed' in l or 'Some tests failed' in l]
    if not last or 'Some tests failed' in last[-1]:
        return None
    return int(re.search(r'\+(\d+)', last[-1]).group(1))


def scorecard():
    m = re.search(r'\*\*Win (\d+), Tie (\d+), Loss (\d+)', read('SCORECARD_DRAFT.md'))
    return tuple(int(x) for x in m.groups())


def shield_number(n):
    return f'{n:,}'.replace(',', '%2C')


def main():
    check = '--check' in sys.argv
    if '--run' in sys.argv:
        counts = {}
        for p in PACKAGES:
            n = run_tests(p)
            if n is None:
                sys.exit(f'{p}: tests failed, nothing updated')
            counts[p] = n
            print(f'{p}: {n} passing')
        if not check:
            with open(COUNTS, 'w') as f:
                json.dump(counts, f, indent=2)
                f.write('\n')
    else:
        with open(COUNTS) as f:
            counts = json.load(f)

    win, tie, loss = scorecard()
    total = sum(counts.values())
    changes = {}

    readme = read('README.md')
    new = readme
    new = re.sub(r'badge/version-[^-"]+-2F6868" alt="version [^"]+"',
                 f'badge/version-{version("flutter_lucia")}-2F6868" alt="version {version("flutter_lucia")}"', new)
    new = re.sub(r'badge/tests-[^-"]+-2F6868" alt="[^"]+ tests passing"',
                 f'badge/tests-{shield_number(total)}%20passing-2F6868" alt="{total:,} tests passing"', new)
    new = re.sub(r'badge/scorecard-[^-"]+-D3F36B\?labelColor=1C3C3C" alt="[^"]+"',
                 f'badge/scorecard-{win}%20wins%20%C2%B7%20{loss}%20losses-D3F36B?labelColor=1C3C3C" '
                 f'alt="{win} wins, {loss} losses"', new)
    new = re.sub(r'^\| Lucia wins \| \d+ \|$', f'| Lucia wins | {win} |', new, flags=re.M)
    new = re.sub(r'^\| Tie \| \d+ \|$', f'| Tie | {tie} |', new, flags=re.M)
    new = re.sub(r'^\| Lucia loses \| \d+ \|$', f'| Lucia loses | {loss} |', new, flags=re.M)
    if new != readme:
        changes['README.md'] = new

    for p in PACKAGES:
        path = f'packages/{p}/README.md'
        text = read(path)
        v, n = version(p), counts[p]
        new = re.sub(r'badge/version-[^-"]+-2F6868" alt="version [^"]+"',
                     f'badge/version-{v}-2F6868" alt="version {v}"', text)
        new = re.sub(r'badge/tests-[^-"]+-2F6868" alt="[^"]+ tests passing"',
                     f'badge/tests-{shield_number(n)}%20passing-2F6868" alt="{n:,} tests passing"', new)
        if new != text:
            changes[path] = new

    for path in changes:
        print(('out of date: ' if check else 'updated: ') + path)
    if check:
        sys.exit(1 if changes else 0)
    for path, text in changes.items():
        with open(os.path.join(ROOT, path), 'w') as f:
            f.write(text)
    if not changes:
        print('all badges up to date')


if __name__ == '__main__':
    main()
