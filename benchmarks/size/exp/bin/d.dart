// D: override counter (int static, current scope.dart) vs flow-typed sentinel gate.
class W { const W() : refs = null; const W._o(this.refs); final List<Object>? refs; static W override(List<Object> r) { const rel = bool.fromEnvironment('dart.vm.product'); if (rel) return const W(); return W._o(r); } }
class S {
  S(this.w);
  final W w;
  static int _overrides = 0;
  void init() { if (w.refs != null) _overrides++; }
  Object? find() { if (_overrides != 0) { print('MARK_D_OVERRIDE_PATH'); } return null; }
}
void main(List<String> a) { final s = S(const W())..init(); print(s.find()); }
