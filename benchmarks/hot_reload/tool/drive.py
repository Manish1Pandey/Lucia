#!/usr/bin/env python3
"""Row 19: edit inline Derived formulas in lib/main.dart, hot reload through
`flutter run --machine`, and check the new formulas show with the state kept.

Usage: python3 tool/drive.py <device id>   (e.g. macos, or a simulator id)
Writes results/<device>.json. lib/main.dart is restored at the end.
"""
import json, os, queue, subprocess, sys, threading, time

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MAIN = os.path.join(HERE, 'lib', 'main.dart')


def main():
    device = sys.argv[1]
    original = open(MAIN).read()
    proc = subprocess.Popen(['flutter', 'run', '--machine', '-d', device], cwd=HERE,
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
    events = queue.Queue()

    def reader():
        for line in proc.stdout:
            line = line.strip()
            if line.startswith('[{') and line.endswith('}]'):
                try:
                    events.put(json.loads(line)[0])
                except ValueError:
                    pass
    threading.Thread(target=reader, daemon=True).start()

    values, app_id, replies = [], None, {}

    def pump(until, timeout):
        nonlocal app_id
        end = time.time() + timeout
        while time.time() < end:
            if until():
                return True
            try:
                e = events.get(timeout=0.2)
            except queue.Empty:
                continue
            if e.get('event') == 'app.started':
                app_id = e['params']['appId']
            elif e.get('event') == 'app.log':
                text = e['params'].get('log', '')
                if text.startswith('VALUES '):
                    values.append(text[7:].strip())
            elif 'id' in e and 'event' not in e:
                replies[e['id']] = e
        return until()

    results = {'device': device, 'steps': []}

    def reload(n, edit, expected):
        src = open(MAIN).read()
        open(MAIN, 'w').write(edit(src))
        seen_before = len(values)
        t0 = time.time()
        proc.stdin.write(json.dumps([{'id': n, 'method': 'app.restart',
                                      'params': {'appId': app_id, 'fullRestart': False, 'pause': False}}]) + '\n')
        proc.stdin.flush()
        pump(lambda: n in replies, 120)
        ok = pump(lambda: values and values[-1] == expected, 30)
        step = {'expected': expected, 'shown': values[-1] if values else None,
                'after_reload': values[seen_before:], 'ok': bool(ok),
                'seconds': round(time.time() - t0, 2), 'reply': replies.get(n)}
        results['steps'].append(step)
        print(('PASS' if ok else 'FAIL'), f'expected {expected}, shown {step["shown"]}, in {step["seconds"]} s')
        return ok

    try:
        if not pump(lambda: app_id and values, 600):
            print('FAIL app did not start'); results['error'] = 'no start'; return 1
        results['start'] = values[-1]
        print('start', values[-1])
        ok1 = reload(1, lambda s: s.replace('count.state * 2', 'count.state * 3')
                     .replace('state * 10', 'state * 20')
                     .replace('final count = Cell(5);', '// added line\nfinal count = Cell(5);'),
                     '15 60 5')
        ok2 = reload(2, lambda s: s.replace('count.state * 3', 'count.state * 4'), '20 60 5')
        results['pass'] = bool(ok1 and ok2)
        return 0 if results['pass'] else 1
    finally:
        open(MAIN, 'w').write(original)
        try:
            proc.stdin.write(json.dumps([{'id': 99, 'method': 'app.stop', 'params': {'appId': app_id}}]) + '\n')
            proc.stdin.flush()
            proc.wait(timeout=30)
        except Exception:
            proc.kill()
        os.makedirs(os.path.join(HERE, 'results'), exist_ok=True)
        with open(os.path.join(HERE, 'results', f'{device}.json'), 'w') as f:
            json.dump(results, f, indent=1)


if __name__ == '__main__':
    sys.exit(main())
