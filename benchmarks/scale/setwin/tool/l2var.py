#!/usr/bin/env python3
"""l2var.py <variant> <edit>...: v/l2base -> v/<variant> with named edits to IntListCell (lean2)."""
import sys, shutil, os
H = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
v, edits = sys.argv[1], sys.argv[2:]
dst = os.path.join(H, 'v', v)
if os.path.exists(dst): shutil.rmtree(dst)
shutil.copytree(os.path.join(H, 'v', 'l2base'), dst)
def ed(rel, old, new, count=1):
    p = os.path.join(dst, 'lib/src/core', rel); s = open(p).read()
    assert s.count(old) == count, (rel, s.count(old), old[:70]); open(p, 'w').write(s.replace(old, new))
ADD = """  void add(int element) {
    if (_slowSet || _bits & (_disposedFlag | _hookFlag) != 0) {
      _addSlow(element);
      return;
    }
    _ints.add(element);
    _bits += _versionStep;
    _clock.now++;
    _notifyUnbatched();
  }"""
for e in edits:
    if e == 'noclock':   # proof only
        ed('collections.dart', ADD, ADD.replace("    _bits += _versionStep;\n    _clock.now++;\n", ""))
    elif e == 'nocheck':  # proof only
        ed('collections.dart', ADD, ADD.replace("_slowSet || _bits & (_disposedFlag | _hookFlag) != 0", "false"))
    elif e == 'direct':   # proof only: no try/catch
        ed('collections.dart', ADD, ADD.replace("    _notifyUnbatched();\n", "    final l = _listener;\n    if (_link == null && l != null) { l(); } else { _notifyUnbatched(); }\n"))
    elif e == 'notrack':  # proof only
        ed('collections.dart', """  int get length {
    _track();
    return _ints.length;""", """  int get length {
    return _ints.length;""")
    elif e == 'nonotify':  # proof only
        ed('collections.dart', ADD, ADD.replace("    _notifyUnbatched();\n", ""))
    elif e == 'inl':  # listener called in add itself, same try/catch as _callListener
        ed('collections.dart', ADD, ADD.replace("    _notifyUnbatched();\n", '''    final listener = _listener;
    if (listener != null && _link == null) {
      assert(_debugChanged(this));
      final saved = _current;
      try {
        listener();
      } catch (error, stackTrace) {
        _unwindTo(saved);
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    } else {
      _notifyUnbatched();
    }
'''))
    elif e == 'clk':  # the change clock cached in a field of the cell
        ed('collections.dart', "  final List<int> _ints;\n", "  final List<int> _ints;\n\n  final _ChangeClock _clk = _changeClock;\n")
        ed('collections.dart', "    _ints.add(element);\n    _bits += _versionStep;\n    _clock.now++;\n", "    _ints.add(element);\n    _bits += _versionStep;\n    _clk.now++;\n")
    elif e == 'pre':  # version + clock before the list add (one _bits load)
        ed('collections.dart', ADD, '''  void add(int element) {
    final bits = _bits;
    if (_slowSet || bits & (_disposedFlag | _hookFlag) != 0) {
      _addSlow(element);
      return;
    }
    _bits = bits + _versionStep;
    _clock.now++;
    _ints.add(element);
    _notifyUnbatched();
  }''')
    elif e == 'leaninl':  # lean fast path: same try/catch as _callListener, inline
        ed('lean.dart', '''    final listener = _listener;
    if (listener != null) _callListener(listener);
  }''', '''    final listener = _listener;
    if (listener != null) {
      final saved = _current;
      try {
        listener();
      } catch (error, stackTrace) {
        _unwindTo(saved);
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }
  }''')
    elif e == 'out':  # fast path tail out of line, listener guarded there
        ed('collections.dart', ADD, '''  void add(int element) {
    if (_slowSet || _bits & (_disposedFlag | _hookFlag) != 0) {
      _addSlow(element);
      return;
    }
    _ints.add(element);
    _addedFast();
  }

  @pragma('vm:never-inline')
  void _addedFast() {
    _bits += _versionStep;
    _clock.now++;
    final listener = _listener;
    if (listener != null && _link == null) {
      assert(_debugChanged(this));
      final saved = _current;
      try {
        listener();
      } catch (error, stackTrace) {
        _unwindTo(saved);
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    } else {
      _notifyUnbatched();
    }
  }''')
    elif e == 'clkpre':  # clock field + version and clock before the add
        ed('collections.dart', "  final List<int> _ints;\n", "  final List<int> _ints;\n\n  final _ChangeClock _clk = _changeClock;\n")
        ed('collections.dart', ADD, '''  void add(int element) {
    final bits = _bits;
    if (_slowSet || bits & (_disposedFlag | _hookFlag) != 0) {
      _addSlow(element);
      return;
    }
    _bits = bits + _versionStep;
    _clk.now++;
    _ints.add(element);
    _notifyUnbatched();
  }''')
    elif e == 'clkout':  # clock field + tail out of line
        ed('collections.dart', "  final List<int> _ints;\n", "  final List<int> _ints;\n\n  final _ChangeClock _clk = _changeClock;\n")
        ed('collections.dart', ADD, '''  void add(int element) {
    if (_slowSet || _bits & (_disposedFlag | _hookFlag) != 0) {
      _addSlow(element);
      return;
    }
    _ints.add(element);
    _addedFast();
  }

  @pragma('vm:never-inline')
  void _addedFast() {
    _bits += _versionStep;
    _clk.now++;
    final listener = _listener;
    if (listener != null && _link == null) {
      assert(_debugChanged(this));
      final saved = _current;
      try {
        listener();
      } catch (error, stackTrace) {
        _unwindTo(saved);
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    } else {
      _notifyUnbatched();
    }
  }''')
    elif e == 'clkord':  # clock field + cell flags tested before the global flag
        ed('collections.dart', "  final List<int> _ints;\n", "  final List<int> _ints;\n\n  final _ChangeClock _clk = _changeClock;\n")
        ed('collections.dart', ADD, ADD.replace("_slowSet || _bits & (_disposedFlag | _hookFlag) != 0", "_bits & (_disposedFlag | _hookFlag) != 0 || _slowSet").replace("_clock.now++", "_clk.now++"))
    else: raise SystemExit('unknown edit ' + e)
