part of '../core.dart';

// DevTools support (FR-33): service extensions the Lucia DevTools panel
// calls. Debug and profile builds only; nothing is registered in release
// builds. Nothing is sent until the panel asks.
//
// Stores keep no registry: a store costs no memory for DevTools. The panel
// finds live stores on the heap through the VM service (`getInstancesAsList`
// for `_StoreCore`, subclasses included), so stores made before DevTools
// connected are listed too, and reads them by invoking
// `_StoreCore.devToolsStores` on that list (`_devToolsStoresJson`).
//
// A VM service that cannot list instances (web apps, served by DWDS) asks
// for `ext.lucia.track` instead: from that call on, and only then, new
// stores are kept as weak references so the panel can list them.

const bool _isProduct = bool.fromEnvironment('dart.vm.product');

/// No DevTools support in this build: release builds, and dart2js and
/// dart2wasm output, which has no VM service for the panel to reach
/// (debug web builds are dartdevc, served by DWDS, and keep it). The
/// extensions, the JSON writers and the log they read are then
/// tree-shaken.
const bool _noDevTools =
    _isProduct ||
    bool.fromEnvironment('dart.tool.dart2js') ||
    bool.fromEnvironment('dart.tool.dart2wasm');

/// Whether a new store must call [_devToolsOnCreate]: until the extensions
/// are registered (by the first store), and while DevTools tracks stores.
/// Read once per store creation; a plain store holds nothing for DevTools.
bool _devToolsHook = true;

bool _extensionsRegistered = false;
TransitionLog? _postingLog;

/// Stores made since DevTools asked for tracking (`ext.lucia.track`), for
/// VM services that cannot list instances. Null until then.
List<WeakReference<_StoreCore<Object?>>>? _trackedStores;
int _sinceCleanup = 0;

/// Store labels (`_StoreCore.label`): only stores given a label have an
/// entry.
final Expando<String> _labels = Expando('lucia.label');

@pragma('vm:never-inline')
void _devToolsOnCreate(_StoreCore<Object?> store) {
  if (!_extensionsRegistered) {
    _extensionsRegistered = true;
    _registerExtensions();
  }
  final tracked = _trackedStores;
  if (tracked != null) {
    tracked.add(WeakReference(store));
    if (++_sinceCleanup >= 256) {
      _sinceCleanup = 0;
      _pruneTracked(tracked);
    }
  }
  _devToolsHook = tracked != null;
}

void _pruneTracked(List<WeakReference<_StoreCore<Object?>>> tracked) =>
    tracked.removeWhere((ref) {
      final store = ref.target;
      return store == null || store._disposed;
    });

void _registerExtensions() {
  void register(
    String name,
    Map<String, Object?> Function(Map<String, String>) handler,
  ) {
    developer.registerExtension('ext.lucia.$name', (method, params) async {
      try {
        return developer.ServiceExtensionResponse.result(
          jsonEncode(handler(params)),
        );
      } catch (error) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.extensionError,
          error.toString(),
        );
      }
    });
  }

  register('track', (_) {
    final tracked = _trackedStores ??= [];
    _devToolsHook = true;
    _pruneTracked(tracked);
    return _storesJson([for (final ref in tracked) ref.target]);
  });
  register('log', (_) => _logJson());
  register('enable', (_) {
    final log = Lucia.log ??= TransitionLog();
    _postFrom(log);
    return _logJson();
  });
  register('jumpTo', (params) {
    final log = Lucia.log;
    if (log == null) throw StateError('No log: call ext.lucia.enable first.');
    log.jumpTo(int.parse(params['index'] ?? ''));
    return _logJson();
  });
  register('resume', (_) {
    Lucia.log?.resume();
    return _logJson();
  });
}

/// Posts a `lucia:changed` event whenever [log] changes.
void _postFrom(TransitionLog log) {
  if (identical(_postingLog, log)) return;
  _postingLog?.removeListener(_postChanged);
  _postingLog = log..addListener(_postChanged);
}

void _postChanged() {
  final log = _postingLog;
  developer.postEvent('lucia:changed', {
    'length': log?.length ?? 0,
    'dropped': log?.dropped ?? 0,
    'traveling': log?.isTraveling ?? false,
  });
}

/// [_StoreCore.devToolsStores]: the live stores among [instances] as JSON
/// text.
String _devToolsStoresJson(List<Object?> instances) =>
    jsonEncode(_storesJson(instances));

/// The live stores among [instances], each with its `id` (the one log
/// entries carry as `storeId`), `type`, `state` and, when it has one,
/// `label`. Sorted by type, then label, then id: instances found on the
/// heap come in no particular order.
Map<String, Object?> _storesJson(Iterable<Object?> instances) {
  final stores = [
    for (final object in instances)
      if (object case final _StoreCore<Object?> store when !store._disposed)
        store,
  ];
  final types = {for (final store in stores) store: '${luciaShownType(store)}'};
  stores.sort((a, b) {
    final byType = types[a]!.compareTo(types[b]!);
    if (byType != 0) return byType;
    final byLabel = (a.label ?? '').compareTo(b.label ?? '');
    if (byLabel != 0) return byLabel;
    return identityHashCode(a).compareTo(identityHashCode(b));
  });
  return {
    'stores': [
      for (final store in stores)
        {
          'id': identityHashCode(store),
          'type': types[store],
          'label': ?store.label,
          'state': _jsonValue(store, store.peek),
        },
    ],
  };
}

Map<String, Object?> _logJson() {
  final log = Lucia.log;
  if (log == null) return {'enabled': false};
  final json = log.toJson();
  for (var i = 0; i < json.length; i++) {
    json[i]['storeId'] = identityHashCode(log._entries[i].store);
  }
  return {
    'enabled': true,
    'traveling': log.isTraveling,
    'position': log.position,
    'dropped': log.dropped,
    'limit': log.limit,
    'entries': json,
  };
}

/// [value] (a state of [store]) as the DevTools panel shows it: JSON when
/// it encodes, else its text, redacted by [Lucia.redact]. For the data
/// libraries' DevTools support (`CachedQuery`, `SyncQueue`); not exported
/// from `lucia.dart`.
Object? devToolsJsonValue(Readable<Object?> store, Object? value) =>
    _jsonValue(store, value);

/// Registers the service extension `ext.lucia.[name]`, answering with
/// [handler]'s JSON; a thrown error becomes an extension error. Debug and
/// profile builds only (callers guard with `dart.vm.product`). For the data
/// libraries' DevTools support; not exported from `lucia.dart`.
void devToolsRegister(
  String name,
  Map<String, Object?> Function(Map<String, String> params) handler,
) {
  developer.registerExtension('ext.lucia.$name', (method, params) async {
    try {
      return developer.ServiceExtensionResponse.result(
        jsonEncode(handler(params)),
      );
    } catch (error) {
      return developer.ServiceExtensionResponse.error(
        developer.ServiceExtensionResponse.extensionError,
        error.toString(),
      );
    }
  });
}
