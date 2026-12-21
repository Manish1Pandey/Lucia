#!/usr/bin/env python3
"""mkvar.py <variant> <edits...>: v/base/lib -> v/<variant>/lib with named edits.
w1: every Cell on dart2wasm is one generic class (_IntCell<T>) with an unboxed int slot,
    so `Cell<int>.set` has one target (TFA devirtualises) and the int never gets boxed.
c1: the change clock is bumped only for sources a tracker has read (flag bit in _bits)."""
import sys, shutil, os, re
H = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
v, edits = sys.argv[1], sys.argv[2:]
dst = os.path.join(H, 'v', v)
if os.path.exists(dst): shutil.rmtree(dst)
shutil.copytree(os.path.join(H, 'v', 'base'), dst)
def ed(rel, old, new, count=1):
    p = os.path.join(dst, 'lib/src/core', rel); s = open(p).read()
    assert s.count(old) == count, (rel, s.count(old), old[:70]); open(p, 'w').write(s.replace(old, new))
def edre(rel, pat, new):
    p = os.path.join(dst, 'lib/src/core', rel); s = open(p).read()
    s2, n = re.subn(pat, new, s, flags=re.S); assert n == 1, (rel, pat[:60], n); open(p, 'w').write(s2)
for e in edits:
    if e in ('w1', 'ws'):
        ed('extras.dart', """    if (_isWasm && equals == null && initial is int && T == int) {
      return _IntCell(initial, label: label) as Cell<T>;
    }
    return Cell<T>._(initial, label: label, equals: equals);
""", """    // A conditional expression, not `if`: the whole-program analysis then
    // sees only one of the two classes made, so `cell.set(v)` has one
    // target on dart2wasm (a direct, inlined call).
    return _isWasm
        ? _IntCell<T>(initial, label: label, equals: equals)
        : Cell<T>._(initial, label: label, equals: equals);
""")
        edre('extras.dart', r"/// What `Cell<int>\(\.\.\.\)` makes on dart2wasm\..*?(?=/// A \[Cell\] whose value is saved)", open(os.path.join(H, 'tool', 'intcell_w1.dart' if e == 'w1' else 'intcell_s.dart')).read())
    elif e == 'c1':
        ed('readable.dart', "const int _flagBits = 4;\nconst int _flagMask = (1 << _flagBits) - 1;\n",
           """/// Set, once, on a source the first time a tracker reads it. A change
/// bumps the shared [_ChangeClock] only on such a source: a [Derived]
/// can depend only on sources some tracker has read, so a change to any
/// other store cannot make a verified Derived stale.
const int _readFlag = 16;
const int _flagBits = 5;
const int _flagMask = (1 << _flagBits) - 1;

/// The flags that send a store change to its slow path.
const int _slowMask = _disposedFlag | _persistFlag | _undoFlag | _hookFlag;
""")
        ed('store.dart', """    if (_slowSet || _bits & _flagMask != 0) {
      _setSlow(value, name, fallback);""", """    if (_slowSet || _bits & _slowMask != 0) {
      _setSlow(value, name, fallback);""")
        ed('store.dart', """    _value = value;
    _bits += _versionStep;
    _clock.now++;
    _notifyUnbatched();""", """    _value = value;
    _bits += _versionStep;
    if (_bits & _readFlag != 0) _clock.now++;
    _notifyUnbatched();""")
        ed('collections.dart', """    _value.add(element);
    _bits += _versionStep;
    _clock.now++;
    _notifyUnbatched();""", """    _value.add(element);
    _bits += _versionStep;
    if (_bits & _readFlag != 0) _clock.now++;
    _notifyUnbatched();""")
        ed('collections.dart', """    _value[index] = value;
    _bits += _versionStep;
    _clock.now++;
    _notifyUnbatched();""", """    _value[index] = value;
    _bits += _versionStep;
    if (_bits & _readFlag != 0) _clock.now++;
    _notifyUnbatched();""")
        ed('collections.dart', """      _value.removeLast();
      _bits += _versionStep;
      _clock.now++;
      _notifyUnbatched();""", """      _value.removeLast();
      _bits += _versionStep;
      if (_bits & _readFlag != 0) _clock.now++;
      _notifyUnbatched();""")
        ed('tracking.dart', "    final dep = _Dep(this, source, source._version);\n",
           "    if (source._bits & _readFlag == 0) source._bits += _readFlag;\n    final dep = _Dep(this, source, source._version);\n")
        p = os.path.join(dst, 'lib/src/core/extras.dart'); s = open(p).read()
        s = s.replace("_bits & _flagMask != 0", "_bits & _slowMask != 0")
        s = s.replace("    _wasmClockNow++; // `_clock.now++` without reading `_changeClock`", "    // `_clock.now++` without reading `_changeClock`.\n    if (_bits & _readFlag != 0) _wasmClockNow++;")
        open(p, 'w').write(s)
    elif e == 'inl':
        ed('readable.dart', "@pragma('vm:prefer-inline')\nvoid _callListener(", "@pragma('vm:prefer-inline')\n@pragma('wasm:prefer-inline')\nvoid _callListener(")
    elif e == 'nt':  # PROOF ONLY: reads do not track (breaks auto-tracking)
        ed('store.dart', "    _current?._read(this);\n    return _value;", "    return _value;")
        ed('collections.dart', "    if (_current != null) _subscribe();\n", "")
    else: raise SystemExit('unknown edit ' + e)
print(dst, edits)
