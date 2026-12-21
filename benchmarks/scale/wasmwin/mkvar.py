#!/usr/bin/env python3
"""mkvar.py <src lib> <dst lib> <edits...>: copy src lib to dst and apply named edits.
Edits: wasmset (Cell.set dispatches to _IntCell._setInt on dart2wasm), inl (wasm:prefer-inline on
_notifyUnbatched/_callListener), eqsw (value is int first), best (eqsw + _slowSet inside the clock)."""
import sys, shutil, os
src, dst, edits = sys.argv[1], sys.argv[2], sys.argv[3:]
if os.path.exists(dst): shutil.rmtree(dst)
shutil.copytree(src, dst)
def ed(rel, old, new):
    p = os.path.join(dst, 'src/core', rel); s = open(p).read()
    assert s.count(old) == 1, (rel, old[:60]); open(p, 'w').write(s.replace(old, new))
for e in edits:
    if e == 'wasmset':
        ed('extras.dart', """  @override
  @pragma('vm:prefer-inline')
  void set(T value) => _set(value, null, 'set');
""", """  @override
  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  void set(T value) {
    if (_isWasm) {
      final Object self = this;
      if (self is _IntCell) {
        self._setInt(value as int);
        return;
      }
    }
    _set(value, null, 'set');
  }
""")
        ed('extras.dart', """  @override
  void set(int value) {
    if (_slowSet""", """  @pragma('wasm:prefer-inline')
  void _setInt(int value) {
    if (_slowSet""")
    elif e == 'inl':
        ed('readable.dart', """  @pragma('vm:prefer-inline')
  void _notifyUnbatched() {""", """  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  void _notifyUnbatched() {""")
        ed('readable.dart', """@pragma('vm:prefer-inline')
void _callListener(""", """@pragma('vm:prefer-inline')
@pragma('wasm:prefer-inline')
void _callListener(""")
    elif e in ('eqsw', 'best'):
        ed('store.dart', "    if (previous is int && value is int) {", "    if (value is int && previous is int) {")
        if e == 'best':
            ed('store.dart', "bool _slowSet = false;", "bool get _slowSet => _changeClock.slow;")
            ed('store.dart', "void _refreshSlowSet() => _slowSet =", "void _refreshSlowSet() => _changeClock.slow =")
            ed('tracking.dart', "final class _ChangeClock {\n", "final class _ChangeClock {\n  /// See `_slowSet`.\n  bool slow = false;\n\n")
    elif e == 'inlnu':
        ed('readable.dart', """  @pragma('vm:prefer-inline')
  void _notifyUnbatched() {""", """  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  void _notifyUnbatched() {""")
    elif e == 'clk':
        ed('tracking.dart', """  int now = 0;
}
""", """  int _nowField = 0;

  /// On dart2wasm the count lives in [_wasmClockNow], a plain global, so
  /// the [_IntCell] fast path bumps it without the lazy-init check that
  /// reading [_changeClock] costs there.
  @pragma('vm:prefer-inline')
  int get now => _isWasm ? _wasmClockNow : _nowField;

  @pragma('vm:prefer-inline')
  set now(int value) {
    if (_isWasm) {
      _wasmClockNow = value;
    } else {
      _nowField = value;
    }
  }
}

/// [_ChangeClock.now] on dart2wasm (unused elsewhere).
int _wasmClockNow = 0;
""")
        ed('extras.dart', """    _bits += _versionStep;
    _clock.now++;
    _notifyUnbatched();
  }

  @override
  void update(int Function(int state) change) {""", """    _bits += _versionStep;
    _wasmClockNow++;
    _notifyUnbatched();
  }

  @override
  void update(int Function(int state) change) {""")
    elif e == 'noni':
        ed('extras.dart', """  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  set value(T value) => set(value);""", """  set value(T value) => set(value);""")
    else: raise SystemExit('unknown edit ' + e)
print(dst, edits)
