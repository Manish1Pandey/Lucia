// Micro-experiment: what makes a one-listener "set" cost more in wasm?
import 'dart:convert';
import 'dart:js_interop';

@JS('performance.now')
external double _now();

int calls = 0;
void tick() => calls++;

// Provider-shaped: int field, no generics.
class IntNotifier {
  int value = 0;
  void Function()? listener;
  void set(int v) {
    value = v;
    listener?.call();
  }
}

// Lucia-shaped fast path, generic value, with the `is int` trick and a version.
class GenCell<T> {
  T v;
  int bits = 0;
  void Function()? listener;
  GenCell(this.v);
  void set(T x) {
    final p = v;
    if (p is int && x is int) {
      if (p == x) return;
    } else if (p == x) {
      return;
    }
    v = x;
    bits += 64;
    listener?.call();
  }
}

// Same without the is-int branch.
class GenCellPlainEq<T> {
  T v;
  int bits = 0;
  void Function()? listener;
  GenCellPlainEq(this.v);
  void set(T x) {
    if (v == x) return;
    v = x;
    bits += 64;
    listener?.call();
  }
}

// Generic value, no equality check at all.
class GenCellNoEq<T> {
  T v;
  int bits = 0;
  void Function()? listener;
  GenCellNoEq(this.v);
  void set(T x) {
    v = x;
    bits += 64;
    listener?.call();
  }
}

class GenIdent<T> {
  T v;
  int bits = 0;
  void Function()? listener;
  GenIdent(this.v);
  void set(T x) {
    final p = v;
    if (identical(p, x)) return;
    if (p == x) return;
    v = x;
    bits += 64;
    listener?.call();
  }
}

class GenIsNum<T> {
  T v;
  int bits = 0;
  void Function()? listener;
  GenIsNum(this.v);
  void set(T x) {
    final p = v;
    final Object? po = p, xo = x;
    if (po is int) {
      if (xo is int && po == xo) return;
    } else if (po == xo) {
      return;
    }
    v = x;
    bits += 64;
    listener?.call();
  }
}

// Equality supplied as a function chosen once at construction.
class GenEqFn<T> {
  T v;
  int bits = 0;
  final bool Function(T, T) same;
  void Function()? listener;
  GenEqFn(this.v, this.same);
  void set(T x) {
    if (same(v, x)) return;
    v = x;
    bits += 64;
    listener?.call();
  }
}

bool intSame(int a, int b) => a == b;

// Unboxed int slot, boxed lazily when `state` is read.
class LazyInt {
  int iv = 0;
  Object? boxed = 0;
  bool dirty = false;
  int bits = 0;
  void Function()? listener;
  void set(int x) {
    if (iv == x) return;
    iv = x;
    dirty = true;
    bits += 64;
    listener?.call();
  }

  Object? get state {
    if (dirty) {
      boxed = iv;
      dirty = false;
    }
    return boxed;
  }
}

// compare unboxed shadow, but still store the boxed value every set.
class ShadowStoreBoxed<T> {
  T v;
  int iv = 0;
  int bits = 0;
  void Function()? listener;
  ShadowStoreBoxed(this.v);
  void setInt(int x) {
    if (iv == x) return;
    iv = x;
    v = x as T;
    bits += 64;
    listener?.call();
  }
}

// keep boxed value, but only allocate when value read (dirty), compare via shadow.
class ShadowLazy<T> {
  T v;
  int iv = 0;
  bool dirty = false;
  int bits = 0;
  void Function()? listener;
  ShadowLazy(this.v);
  void setInt(int x) {
    if (iv == x) return;
    iv = x;
    dirty = true;
    bits += 64;
    listener?.call();
  }
  T get state { if (dirty) { v = iv as T; dirty = false; } return v; }
}

class BaseCell<T> {
  T v;
  int bits = 0;
  void Function()? listener;
  BaseCell(this.v);
  void set(T x) {
    if (v == x) return;
    v = x;
    bits += 64;
    listener?.call();
  }
  T get state => v;
}

class IntSubCell extends BaseCell<int> {
  int iv = 0;
  bool dirty = false;
  IntSubCell() : super(0);
  @override
  void set(int x) {
    if (iv == x) return;
    iv = x;
    dirty = true;
    bits += 64;
    listener?.call();
  }
  @override
  int get state { if (dirty) { v = iv; dirty = false; } return v; }
}

BaseCell<int> makeSub(bool sub) => sub ? IntSubCell() : BaseCell<int>(0);

class Clock {
  int now = 0;
}

final clock = Clock();

class GenCellClock<T> {
  T v;
  int bits = 0;
  void Function()? listener;
  GenCellClock(this.v);
  void set(T x) {
    final p = v;
    if (p is int && x is int) {
      if (p == x) return;
    } else if (p == x) {
      return;
    }
    v = x;
    bits += 64;
    clock.now++;
    listener?.call();
  }
}

const n = 20000000;

double time(void Function() f) {
  f();
  var best = 1e9;
  for (var i = 0; i < 5; i++) {
    final t = _now();
    f();
    final d = _now() - t;
    if (d < best) best = d;
  }
  return best * 1e6 / n;
}

void main() {
  final a = IntNotifier()..listener = tick;
  final b = GenCell<int>(0)..listener = tick;
  final c = GenCellPlainEq<int>(0)..listener = tick;
  final d = GenCellNoEq<int>(0)..listener = tick;
  final e = GenCellClock<int>(0)..listener = tick;
  final f = GenIdent<int>(0)..listener = tick;
  final g = GenIsNum<int>(0)..listener = tick;
  final h = GenEqFn<int>(0, intSame)..listener = tick;
  final lz = LazyInt()..listener = tick;
  final pre = GenCell<int>(0)..listener = tick;
  final boxes = List<int>.generate(1024, (i) => i + 1);
  final sb = ShadowStoreBoxed<int>(0)..listener = tick;
  final sl = ShadowLazy<int>(0)..listener = tick;
  final BaseCell<int> sc = makeSub(int.parse('1') == 1)..listener = tick;
  var x = 0;
  final r = {
    'int_field_no_generics': time(() { for (var i = 0; i < n; i++) { a.set(++x); } }),
    'generic_is_int_version': time(() { for (var i = 0; i < n; i++) { b.set(++x); } }),
    'generic_plain_eq': time(() { for (var i = 0; i < n; i++) { c.set(++x); } }),
    'generic_no_eq': time(() { for (var i = 0; i < n; i++) { d.set(++x); } }),
    'generic_is_int_version_clock': time(() { for (var i = 0; i < n; i++) { e.set(++x); } }),
    'generic_identical_first': time(() { for (var i = 0; i < n; i++) { f.set(++x); } }),
    'generic_object_is_int': time(() { for (var i = 0; i < n; i++) { g.set(++x); } }),
    'generic_eq_function': time(() { for (var i = 0; i < n; i++) { h.set(++x); } }),
    'lazy_unboxed_slot': time(() { for (var i = 0; i < n; i++) { lz.set(++x); } }),
    'generic_prealloc_boxes_no_alloc': time(() { for (var i = 0; i < n; i++) { pre.set(boxes[i & 1023] + ((i >> 10) & 1) * 0); } }),
    'shadow_compare_store_boxed': time(() { for (var i = 0; i < n; i++) { sb.setInt(++x); } }),
    'shadow_lazy_generic_class': time(() { for (var i = 0; i < n; i++) { sl.setInt(++x); } }),
    'subclass_override_via_base_type': time(() { for (var i = 0; i < n; i++) { sc.set(++x); } }),
    'calls': calls,
    'sink': '${sc.state}${sb.v}${d.v}${sl.state}',
  };
  // ignore: avoid_print
  print('BENCH_RESULT ${jsonEncode(r)}');
}
