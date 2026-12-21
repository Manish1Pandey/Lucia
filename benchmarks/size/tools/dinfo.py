"""dart2js --dump-info attribution.
usage: dinfo.py main.dart.js.info.json [filter=lucia] [top=60]
       dinfo.py --diff old.info.json new.info.json [filter=lucia]
Prints bytes per library (canonicalUri containing filter), then the biggest functions/fields/classes
in those libraries, keyed library|class|member. Sizes are dart2js's own (bytes of emitted JS).
Note: constants, type metadata (rti) and holders are counted outside the libraries.
"""
import json, sys, collections

def load(p):
    d = json.load(open(p))
    E = d['elements']
    def name_of(kind, id_):
        return E[kind][id_]['name']
    rows = {}
    libs = {}
    for lid, l in E['library'].items():
        libs['library/' + lid] = l.get('canonicalUri', l['name'])
    def owner(ref):
        # walk up parents to the library; return (libUri, classname or '')
        kind, _, id_ = ref.partition('/')
        cls = ''
        while kind != 'library':
            e = E[kind][id_]
            if kind in ('class', 'classType'):
                cls = e['name'] if not cls else cls
            ref = e.get('parent')
            if not ref: return ('?', cls)
            kind, _, id_ = ref.partition('/')
        return (libs['library/' + id_], cls)
    for kind in ('function', 'field', 'closure'):
        for id_, e in E.get(kind, {}).items():
            if kind == 'closure':
                continue  # closures are inside their function's size
            parent = e.get('parent', '')
            lib, cls = owner(parent) if parent else ('?', '')
            if kind == 'function' and parent.startswith('function/'):
                continue  # nested local functions counted in parent
            k = (lib, cls, e['name'] + ('' if kind == 'function' else ' (field)'))
            rows[k] = rows.get(k, 0) + e.get('size', 0)
    # class-level own size (class definitions, prototypes) beyond members
    clsz = {}
    for id_, e in E['class'].items():
        lib, _ = owner(e['parent'])
        clsz[(lib, e['name'])] = e.get('size', 0)
    libsize = {libs['library/' + lid]: l.get('size', 0) for lid, l in E['library'].items()}
    prog = d.get('program', {}).get('size', 0)
    return rows, clsz, libsize, prog

def main():
    a = sys.argv[1:]
    if a and a[0] == '--diff':
        flt = a[3] if len(a) > 3 else 'lucia'
        r1, c1, l1, p1 = load(a[1]); r2, c2, l2, p2 = load(a[2])
        print('program', p1, '->', p2, f'({p2-p1:+})')
        print('--- libraries')
        for k in sorted(set(l1) | set(l2), key=lambda k: -(abs(l2.get(k, 0) - l1.get(k, 0)))):
            dlt = l2.get(k, 0) - l1.get(k, 0)
            if dlt: print(f'{dlt:+7} {l1.get(k,0):7} -> {l2.get(k,0):7} {k}')
        print('--- members (filter %s)' % flt)
        ks = set(r1) | set(r2)
        ch = [(r2.get(k, 0) - r1.get(k, 0), k) for k in ks if flt in k[0]]
        for dlt, k in sorted(ch, key=lambda x: -abs(x[0])):
            if dlt: print(f'{dlt:+6} {r1.get(k,0):6} -> {r2.get(k,0):6} {k[0].split("/")[-1]} {k[1]}.{k[2]}')
        return
    p = a[0]; flt = a[1] if len(a) > 1 else 'lucia'; top = int(a[2]) if len(a) > 2 else 60
    rows, clsz, libsize, prog = load(p)
    print('program size', prog)
    tot = 0
    for k, v in sorted(libsize.items(), key=lambda x: -x[1]):
        if flt in k and v: print(f'{v:7} {k}'); tot += v
    print(f'{tot:7} TOTAL libraries matching {flt}')
    print('--- classes (own size incl. members)')
    for (lib, c), v in sorted(clsz.items(), key=lambda x: -x[1])[:400]:
        if flt in lib and v: print(f'{v:7} {lib.split("/")[-1]} {c}')
    print('--- top members')
    for (lib, c, m), v in sorted(rows.items(), key=lambda x: -x[1]):
        if flt in lib and v and top > 0:
            print(f'{v:6} {lib.split("/")[-1]} {c}.{m}'); top -= 1

main()
