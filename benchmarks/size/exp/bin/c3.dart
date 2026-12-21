// C3: opt-in flag via static fn, but the flag value flows from the narrowed store (store.runtimeType).
abstract interface class _OptIn {}
Object? _used;
void _optIn(Base b) { if (b is P) { _used ??= b.runtimeType; } }
class Base { Base() { if (this is _OptIn) _optIn(this); } int v = 0; void set(int x) { if (_used != null) print('MARK_C3_HOOK'); v = x; } }
mixin P on Base implements _OptIn {}
class Plain extends Base {}
class WithP extends Base with P {}
Base make(bool p) => p ? Plain() : Plain();
void main(List<String> a) { final b = make(a.isEmpty); b.set(3); print(b.v); }
