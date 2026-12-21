// C: opt-in flag written via `if (this is OptIn) _optIn(this)` (static fn) with no OptIn class instantiated.
abstract interface class _OptIn {}
bool? _used;
void _optIn(Base b) { if (b is P) { _used = true; } }
class Base { Base() { if (this is _OptIn) _optIn(this); } int v = 0; void set(int x) { if (_used != null) print('MARK_C_HOOK'); v = x; } }
mixin P on Base implements _OptIn {}
class Plain extends Base {}
class WithP extends Base with P {}
Base make(bool p) => p ? Plain() : Plain();
void main(List<String> a) { final b = make(a.isEmpty); b.set(3); print(b.v); }
