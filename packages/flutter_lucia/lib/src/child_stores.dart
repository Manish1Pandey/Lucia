// Internal, not exported: lets test cleanup (`StoreTracker`) tell apart
// the inner cells that a long-lived owner (a `TextCell` or `FormCells`)
// makes lazily from stores a test made itself.

int _serial = 0;
final Expando<int> _bornAt = Expando<int>('lucia.ownerBornAt');
final Expando<Object> _ownerOf = Expando<Object>('lucia.childStoreOwner');

/// Stamps [owner] with its creation order. Call it in the owner's
/// constructor, before it can make any child store.
void noteChildStoreOwner(Object owner) => _bornAt[owner] = ++_serial;

/// The current creation stamp, taken by `StoreTracker.start`.
int childStoreOwnerSerial() => _serial;

/// Records that [owner] made [child] (lazily) and disposes it itself.
T markChildStore<T extends Object>(T child, Object owner) {
  _ownerOf[child] = owner;
  return child;
}

/// The owner [markChildStore] recorded for [child], or null.
Object? childStoreOwner(Object child) => _ownerOf[child];

/// Whether [store] is a child store whose owner was made at or before
/// [serial] (so the owner, not the tracker started at [serial], owns it).
bool isChildOfOwnerBornBy(Object store, int serial) {
  final owner = _ownerOf[store];
  if (owner == null) return false;
  final born = _bornAt[owner];
  return born == null || born <= serial;
}
