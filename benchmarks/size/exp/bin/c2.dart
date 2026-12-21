// C2: same via an instance method overridden in the mixin.
abstract interface class _OptIn {}
bool? _used;
class Base { Base() { if (this is _OptIn) _optInFlags(); } int v = 0; void _optInFlags() {} void set(int x) { if (_used != null) print('MARK_C2_HOOK'); v = x; } }
mixin P on Base implements _OptIn { @override void _optInFlags() { super._optInFlags(); _used = true; } }
class Plain extends Base {}
class WithP extends Base with P {}
Base make(bool p) => p ? Plain() : Plain();
void main(List<String> a) { final b = make(a.isEmpty); b.set(3); print(b.v); }
