// A2: same, but the written value is the param itself (type flows from call sites).
Function? _first;
void _use(Object src, Function f) { _first ??= f; }
class C {
  C(int v, {bool Function(int, int)? equals}) : value = v { if (equals != null) _use(this, equals); }
  int value;
  void set(int v) {
    if (_first != null) { print('MARK_A2_SLOW'); }
    value = v;
  }
}
C make(int v, {bool Function(int, int)? equals}) => C(v, equals: equals);
void main(List<String> a) { final c = make(a.length); c.set(a.length + 1); print(c.value); }
