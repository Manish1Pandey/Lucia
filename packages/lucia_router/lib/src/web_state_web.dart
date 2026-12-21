import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// The router state saved in the current browser history entry, or null.
///
/// On a refresh Flutter hands the router only the URL; the entry still
/// holds the state Lucia saved (wrapped by the engine as
/// `{serialCount, state}`), so the whole stack can come back (FR-57). When
/// the format is not recognised the router simply uses the URL.
Object? initialHistoryState() {
  try {
    final history = globalContext['history'] as JSObject?;
    final saved = history?['state']?.dartify();
    if (saved is! Map) return null;
    final inner = saved['state'];
    if (inner is Map && inner['lucia'] == 1) return inner;
    if (saved['lucia'] == 1) return saved;
  } on Object {
    return null;
  }
  return null;
}
