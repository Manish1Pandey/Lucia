// A: field written in a static fn reached only via `if (param != null)` with param always null.
Object? _table;
void _use(Object src, Function f) { _table = Expando<Function>('t'); (_table as Expando<Function>)[src] = f; }
class C {
  C(int v, {bool Function(int, int)? equals}) : value = v { if (equals != null) _use(this, equals); }
  int value;
  void set(int v) {
    if (_table != null) { print('MARK_A_SLOW ${(_table as Expando<Function>)[this]}'); }
    value = v;
  }
}
C make(int v, {bool Function(int, int)? equals}) => C(v, equals: equals);
void main(List<String> a) { final c = make(a.length); c.set(a.length + 1); print(c.value); }
