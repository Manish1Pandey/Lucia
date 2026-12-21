#!/usr/bin/env python3
"""FR-43: lines and tokens per task, Lucia vs GetX. Imports, comments and
blank lines are not counted. A string literal counts as one token, its
interpolations included, on both sides. Writes SCORECARD.md."""
import os, re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TASKS = [
    ('t1_counter', 'Counter'),
    ('t2_load', 'Async load: loading / error / empty / data'),
    ('t3_search', 'Debounced search, latest answer wins'),
    ('t4_scoped', 'Screen-scoped object, cleaned up when gone'),
    ('t5_submit', 'One-off submit with status'),
    ('t6', 'Unit test of the load'),
    ('t7_api', 'API call: typed JSON, auth header, loading / error / data'),
    ('t8_routing', 'Routing: sign-in guard, typed screen with a result, two tabs'),
]
TOKEN = re.compile(r"'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|[A-Za-z_$][\w$]*|\d+(?:\.\d+)?|=>|\?\?|\?\.|\.\.\.|\.\.|[<>=!]=|&&|\|\||\+\+|--|\S")


def measure(path):
    src = re.sub(r'/\*.*?\*/', '', open(path).read(), flags=re.S)
    lines = tokens = 0
    for line in src.splitlines():
        s = re.sub(r'//.*$', '', line).strip()
        if not s or s.startswith(('import ', 'export ', 'library')):
            continue
        lines += 1
        tokens += len(TOKEN.findall(s))
    return lines, tokens


# Dart, Flutter and test names (and the shared Api): not library concepts.
COMMON = set("""
abstract async await bool catch class const dynamic else extends false final
for Function get if implements in int is late new null num Object on
override required return set static String super this throw true try var void
switch case default with List Map Future Duration Timer periodic seconds
milliseconds Widget BuildContext Text GestureDetector Column children child
onTap join isEmpty build test expect isTrue main delayed StatelessWidget key
then cancel field Api api User fromJson name Exception as orders fetchOrders search pay failPay
tap MaterialApp routerConfig Row Expanded IndexedStack ValueNotifier ValueListenableBuilder
valueListenable RouteSettings identical parse index
""".split())


def _code(path):
    src = re.sub(r'/\*.*?\*/', '', open(path).read(), flags=re.S)
    return '\n'.join(re.sub(r'//.*$', '', l) for l in src.splitlines()
                     if not l.strip().startswith(('import ', 'export ')))


def _declared(code):
    d = set(re.findall(r'(?:class|typedef)\s+(\w+)', code))
    # fields and locals: [late] [final|var] [Type] name = / ;
    d |= set(re.findall(r'^\s*(?:late\s+)?(?:final\s+|var\s+)?(?:[A-Za-z_][\w<>?, ]*\s+)?(\w+)\s*(?:=(?!=|>)|;)', code, flags=re.M))
    # functions, methods, constructors: at indent 0-2
    d |= set(re.findall(r'^ {0,2}(?!return\b)(?:[\w<>?]+\s+)*?(\w+)\s*\(', code, flags=re.M))
    # parameters: (a) =>, (a, b), (Type a), {Key? key}
    for params in re.findall(r'\(([^()]*)\)\s*(?:async\s*)?(?:=>|\{)', code):
        d |= {p.split()[-1].strip('?{}') for p in params.split(',') if p.split() and not p.strip().startswith(':')}
    # an override of a library method is a library concept, not the code's own
    d -= set(re.findall(r'@override\s+(?:[\w<>?]+\s+)*?(\w+)\s*[({=]', code))
    return d


def _all_declared():
    names = set()
    for side in ('lucia', 'getx'):
        for t, _ in TASKS:
            names |= _declared(_code(path(side, t)))
    names |= _declared(_code(path('go_router', 't8_routing')))
    return names


def concepts(path):
    code = _code(path)
    code = re.sub(r"'(?:\\.|[^'\\])*'",
                  lambda m: ' '.join(re.findall(r'\$\{([^}]*)\}|\$(\w+)', m.group(0)) and
                                     [x or y for x, y in re.findall(r'\$\{([^}]*)\}|\$(\w+)', m.group(0))]),
                  code)
    code = re.sub(r'\bas:', 'as_ ', code)  # Lucia's `as:` parameter, not the cast
    words = set(re.findall(r'[A-Za-z_]\w*', code))
    own = _declared(code) | _all_declared()
    return sorted(w for w in words - own - COMMON if w != '_')


def path(side, task):
    if task == 't6':
        return os.path.join(ROOT, 'test', 'scorecard', f'{side}_t6_test.dart')
    return os.path.join(ROOT, 'lib', 'scorecard', side, f'{task}.dart')


rows, tot = [], {'lucia': [0, 0], 'getx': [0, 0]}
learn = {'lucia': set(), 'getx': set()}
crows = []
for task, label in TASKS:
    (ll, lt), (gl, gt) = measure(path('lucia', task)), measure(path('getx', task))
    for k, (a, b) in (('lucia', (ll, lt)), ('getx', (gl, gt))):
        tot[k][0] += a; tot[k][1] += b
    lc, gc = concepts(path('lucia', task)), concepts(path('getx', task))
    learn['lucia'] |= set(lc); learn['getx'] |= set(gc)
    crows.append(f"| {label} | {len(lc)}: {', '.join(lc)} | {len(gc)}: {', '.join(gc)} |")
    win = 'Lucia' if lt < gt else ('GetX' if gt < lt else 'tie')
    rows.append(f'| {label} | {ll} | {gl} | {lt} | {gt} | {round(100 * (gt - lt) / gt)}% | {win} |')
L, G = tot['lucia'], tot['getx']
rows.append(f'| **Total** | **{L[0]}** | **{G[0]}** | **{L[1]}** | **{G[1]}** | **{round(100 * (G[1] - L[1]) / G[1])}%** | |')
table = '\n'.join(['| Task | Lucia lines | GetX lines | Lucia tokens | GetX tokens | Fewer tokens | Shorter |',
                   '|---|---:|---:|---:|---:|---:|---|', *rows])
crows.append(f"| **All tasks (distinct)** | **{len(learn['lucia'])}** | **{len(learn['getx'])}** |")
ctable = '\n'.join(['| Task | Lucia: library names to know | GetX: library names to know |', '|---|---|---|', *crows])
print(table); print(); print(ctable)

# Routing (FR-69): the same task 8 in Lucia, go_router and GetX.
SIDES = (('lucia', 'Lucia (lucia_router)'), ('go_router', 'go_router 18.2.1'), ('getx', 'GetX 4.7.3'))
rrows = []
for side, label in SIDES:
    l, t = measure(path(side, 't8_routing'))
    c = concepts(path(side, 't8_routing'))
    rrows.append(f"| {label} | {l} | {t} | {len(c)}: {', '.join(c)} |")
rtable = '\n'.join(['| Library | Lines | Tokens | Library names to know |', '|---|---:|---:|---|', *rrows])
print(); print(rtable)
open(os.path.join(ROOT, 'SCORECARD.md'), 'w').write(f"""# Ease scorecard: Lucia vs GetX (FR-43)

The same eight tasks written in Lucia 0.6 and GetX 4.7.3. The GetX side follows GetX's own README
(`.obs`, `Get.put`, `Obx`, `GetX<C>(init:)`, `StateMixin` + `obx`, `debounce` worker,
`onInit` / `onClose`, `GetConnect`), with the type annotations this project's lints
require. Both sides are formatted with `dart format`.
Both sides pass the same behaviour tests (`test/scorecard/behaviour_test.dart` and
`api_behaviour_test.dart`, `routing_behaviour_test.dart`, 23 tests:
the same text on screen, the debounce, latest answer wins, timer stopped, paid / declined;
task 7 against a real local HTTP server, `test/scorecard/api_behaviour_test.dart`).

Counted: code lines and tokens, without imports, comments and blank lines. A string
literal is one token. Run `python3 tool/scorecard.py` to recount.

{table}

## Learning curve: library names you must know

Every name the code uses from the library (classes, methods, getters, named
parameters), counted per task and once over all tasks. Dart and Flutter names
(`Text`, `Future`, ...) and names the code declares itself are not counted.

{ctable}

## Routing: Lucia vs go_router vs GetX (FR-69)

Task 8 also written with go_router: start signed out, a guard sends you to sign-in,
signing in goes home, open product 7 (typed `int` id) and get "bought" back, two tabs
that keep their state, signing out from the Account tab returns to sign-in. All three
pass `test/scorecard/routing_behaviour_test.dart`. go_router's typed routes need code
generation, so its side uses its string paths; GetX has no stateful tabs or guards that
follow the state, so its side switches tabs by hand and navigates after sign in / out.

{rtable}

Code: `lib/scorecard/lucia/`, `lib/scorecard/getx/`, `lib/scorecard/go_router/`, task 6 in
`test/scorecard/`.
""")
