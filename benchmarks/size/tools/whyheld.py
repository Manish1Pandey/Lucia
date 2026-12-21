"""Who keeps an element alive in a dart2js --dump-info file.
usage: whyheld.py main.dart.js.info.json NAME [depth=6]
NAME matches 'Class.member' or 'member' (function/field names). Prints reverse 'holding'/'dependencies'
chains up to depth, so you can see the path from always-live code to NAME."""
import json, sys
d = json.load(open(sys.argv[1])); E = d['elements']
want = sys.argv[2]; depth = int(sys.argv[3]) if len(sys.argv) > 3 else 6
def label(ref):
    kind, _, id_ = ref.partition('/')
    e = E.get(kind, {}).get(id_)
    if not e: return ref
    n = e['name']; p = e.get('parent', '')
    pk, _, pid = p.partition('/')
    pe = E.get(pk, {}).get(pid)
    if pe and pk in ('class', 'classType'): n = pe['name'] + '.' + n
    elif pe and pk in ('function', 'closure'): n = pe['name'] + '>' + n
    return f'{n} [{e.get("size",0)}]'
rev = {}
for src, lst in list(d['holding'].items()) + list(d.get('dependencies', {}).items()):
    for x in lst:
        rev.setdefault(x['id'], set()).add(src)
targets = [f'{k}/{i}' for k in ('function', 'field', 'closure') for i, e in E[k].items()
           if label(f'{k}/{i}').split(' [')[0].endswith(want)]
seen = set()
def walk(ref, lvl):
    if lvl > depth: return
    for s in sorted(rev.get(ref, ())):
        print('  ' * lvl + '<- ' + label(s))
        if s not in seen:
            seen.add(s); walk(s, lvl + 1)
for t in targets:
    print(label(t)); walk(t, 1)
