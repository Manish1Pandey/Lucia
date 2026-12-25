/// Lucia core: pure Dart, no Flutter imports (NFR-02).
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math' show Random;

import 'core/annotations.dart';
import 'hot/inline_reload_stub.dart'
    if (dart.library.io) 'hot/inline_reload_io.dart';
import 'storage/default_storage_stub.dart'
    if (dart.library.io) 'storage/default_storage_io.dart'
    if (dart.library.js_interop) 'storage/default_storage_web.dart';

part 'core/readable.dart';
part 'core/tracking.dart';
part 'core/observer.dart';
part 'core/naming.dart';
part 'core/store.dart';
part 'core/async.dart';
part 'core/derived.dart';
part 'core/effect.dart';
part 'core/extras.dart';
part 'core/persist.dart';
part 'core/persist_async.dart';
part 'core/persist_collections.dart';
part 'core/log.dart';
part 'core/devtools.dart';
part 'core/services.dart';
part 'core/store_ref.dart';
part 'core/collections.dart';
part 'core/streams.dart';
part 'core/async_extras.dart';
part 'core/hooks.dart';
part 'core/reactive_extras.dart';
part 'core/collection_changes.dart';
part 'core/queue_cell.dart';
part 'core/timing.dart';
part 'core/lean.dart';

/// Replaces [store]'s state from a test: listeners are notified, but no
/// undo history, persistence, log entry or observer call is made. Used by
/// `package:lucia_test` (`seed:`, `whenStates`). Not for app code.
void debugReplaceState<T>(Object store, T value) =>
    (store as _StoreCore<T>)._replaceForTest(value);

/// Calls [Store.onReady] once (FR-42). For `flutter_lucia`'s Scope; not
/// exported from `lucia.dart`.
void markStoreReady(Object store) {
  if (store is _StoreCore<Object?>) store._markReady();
}

// The store whose `own` took each resource, for `flutter_lucia`'s
// `StoreTracker`: a resource a store made before a test owns lazily
// (`late final results = own(...)`) belongs to that store, not the test.
final Expando<Object> _ownedBy = Expando<Object>('lucia.ownedBy');

/// The store that took [resource] with [Store.own], or null. For `flutter_lucia`'s test cleanup; not
/// exported from `lucia.dart`.
Object? luciaOwnerOf(Object resource) => _ownedBy[resource];

/// Runs [fn] outside any store run (a `restartable`, `droppable`, ...
/// body), so work it starts, such as an async loop or a timer, does not
/// belong to that run and is not refused when the run is cancelled. Used
/// by the data library (`SyncQueue`, `runOptimistic`); not exported from
/// `lucia.dart`.
R luciaOutsideRun<R>(R Function() fn) => Zone.current[_runKey] == null
    ? fn()
    : runZoned(fn, zoneValues: {_runKey: null});

/// Reports [error] for [store] under [method], like an error of the
/// store's own method (observer, store hooks, logger, crash reporter).
/// Used by the data library; not exported from `lucia.dart`.
void luciaReportStoreError(
  Object store,
  String method,
  Object error,
  StackTrace stackTrace,
) => (store as _StoreCore<Object?>)._reportError(error, stackTrace, method);

/// Recomputes every live [Derived] after a hot reload (debug builds only:
/// the registry is filled inside an `assert`). Called once per reload by
/// `flutter_lucia`; not exported from `lucia.dart`.
void debugReassembleDerived() => Derived._debugReassembleAll();

/// Whether a change to [store] now runs the plain change path: no batch,
/// observer, trace line, breadcrumb, rule or hook makes `set` leave it.
/// For tests that check logging filtered out costs nothing; not exported
/// from `lucia.dart`.
bool debugSetTakesFastPath(Object store) =>
    !_slowSet && (store as _Base<Object?>)._bits & _slowMask == 0;

/// Whether [value] is a Lucia store (a `Store` or a collection cell). For
/// `lucia_test` and `flutter_lucia`; not exported from `lucia.dart`.
bool isLuciaStore(Object? value) => value is _StoreCore<Object?>;

/// How many widgets, effects, derived values and listeners follow [source].
/// For leak tests; not exported from `lucia.dart`.
int debugListenerCount(Readable<Object?> source) => source is _LeanBase
    ? (source as _LeanBase)._listenerCount
    : (source as _Base<Object?>)._listenerCount;

/// Calls [onCancel] when the store task run that the calling code belongs
/// to is cancelled (a restartable or debounced restart, or the store's
/// disposal). Returns a function that removes [onCancel] again, or null,
/// without registering, outside a live run (check [inCancelledRun] for a
/// run already cancelled). `lucia_net` aborts its requests with it; an
/// app stops its own work the same way:
///
/// ```dart
/// Future<void> search(String q) => runTask(search, () async {
///   final client = HttpClient();
///   onRunCancel(() => client.close(force: true)); // superseded: abort
///   results.set(await fetch(client, q));
/// });
/// ```
void Function()? onRunCancel(void Function() onCancel) {
  final run = Zone.current[_runKey];
  if (run is! _Run || run.cancelled) return null;
  (run._onCancel ??= []).add(onCancel);
  return () => run._onCancel?.remove(onCancel);
}

/// Whether the calling code belongs to a cancelled store task run: check
/// it between steps of a long body to stop early once superseded.
bool get inCancelledRun {
  final run = Zone.current[_runKey];
  return run is _Run && run.cancelled;
}

// ---- Beginner checks (debug builds only) ----
//
// Every call below sits inside an `assert`, so profile and release builds
// drop it: no check, no cost.

/// Called (debug builds only) when a store or derived value is read with
/// nothing tracking the read: no `Watch`, `React` or [Derived] around it,
/// and no plain listener on the source (a widget that listens by hand
/// reads it untracked on purpose). Set by `flutter_lucia` to warn about a
/// widget that reads a store in `build` without `Watch`. Not exported
/// from `lucia.dart`.
void Function(Readable<Object?> source)? debugUntrackedReadHook;

/// Called (debug builds only) after a store accepted a change. Set by
/// `flutter_lucia` to warn about a store changed inside `build`. Not
/// exported from `lucia.dart`.
void Function(Readable<Object?> store)? debugChangeHook;

/// Store names already warned about for a change after dispose.
final Set<String> _warnedDisposed = {};

/// Forgets the "changed after it was disposed" warnings already given, so
/// a test sees them again. Not exported from `lucia.dart`.
void debugResetDisposedWarnings() => _warnedDisposed.clear();

/// The label of [source]: its `label` getter, which a store class may
/// override, or the one given to a derived value.
String? _labelOf(Object source) =>
    source is _StoreCore<Object?> ? source.label : _labels[source];

/// A store's type, with its label when it has one: `Cell<int> 'count'`.
String _debugName(_Base<Object?> source) {
  final label = _labelOf(source);
  return label == null
      ? '${luciaShownType(source)}'
      : "${luciaShownType(source)} '$label'";
}

/// For `assert(_current != null || _debugReadUntracked(this))`.
@pragma('vm:prefer-inline')
bool _debugReadUntracked(_Base<Object?> source) {
  final hook = debugUntrackedReadHook;
  if (hook == null) return true;
  final link = source._link;
  final listened =
      source._listener != null || (link is _Many && link.listeners != null);
  if (!listened) hook(source);
  return true;
}

/// For `assert(_debugChanged(this))` on every accepted change.
@pragma('vm:prefer-inline')
bool _debugChanged(_Base<Object?> source) {
  final hook = debugChangeHook;
  if (hook != null && source is _StoreCore<Object?>) hook(source);
  return true;
}

/// For `assert(_debugChangedAfterDispose(this))` where a change to a
/// disposed store is dropped. A Lucia task (`restartable`, `droppable`, ...) is
/// cancelled on purpose when its store is disposed, so its late changes
/// stay silent; anything else (a timer, a stream, a plain `Future`) still
/// running after its screen closed gets one warning per store type.
bool _debugChangedAfterDispose(_Base<Object?> store) {
  if (Zone.current[_runKey] is _Run) return true;
  final name = _debugName(store);
  if (_warnedDisposed.add(name)) {
    Lucia.logger.w(
      'Lucia: $name was changed after it was disposed, so nothing happened. '
      'Usually this means its screen is already closed. '
      'Stop the timer, stream or request that still changes it (cancel it '
      'in dispose, or start it with a store task such as restartable, '
      'which Lucia cancels for you), or check the screen is still open '
      'before changing it.',
    );
  }
  return true;
}
