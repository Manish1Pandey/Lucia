/// Finds the app's live Lucia stores on the heap through the VM service, so
/// the app keeps no store registry: a store costs no memory for DevTools,
/// and stores made before the panel connected are found too.
///
/// `getInstancesAsList` lists the instances of Lucia's store base class
/// (`_StoreCore`, subclasses included); invoking the base class's static
/// `devToolsStores` on that list returns the stores JSON (`id`, `type`,
/// `state`, `label`), read in the app by `package:lucia` itself.
library;

import 'dart:convert';

import 'rpc.dart';
import 'vm_client.dart';

/// The VM service cannot list instances (web apps, served by DWDS).
final class HeapNotListable implements Exception {
  const HeapNotListable();

  @override
  String toString() => 'The VM service cannot list instances.';
}

/// Reads the stores JSON from the main isolate's heap.
final class StoreFinder {
  StoreFinder(this._client);

  /// The library declaring Lucia's store base class.
  static const library = 'package:lucia/src/core.dart';

  /// Lucia's store base class: every store extends it.
  static const baseClass = '_StoreCore';

  /// The base class's static method that turns a list of instances into
  /// the stores JSON.
  static const reader = 'devToolsStores';

  final VmClient _client;

  // The base class, looked up once per isolate (a hot restart starts a new
  // isolate; a hot reload keeps class ids).
  String? _isolateId;
  String? _classId;

  /// The stores JSON, or null when Lucia is not loaded in the main isolate.
  /// Throws [HeapNotListable] when the VM service cannot list instances.
  Future<Map<String, Object?>?> find() async {
    for (var attempt = 0; ; attempt++) {
      final isolate = await _client.waitForMainIsolate();
      try {
        return await _find(isolate.id);
      } on SentinelError {
        // An id expired or the isolate is gone (hot restart): look the
        // class up again, once.
        _classId = null;
        if (attempt > 0) rethrow;
      }
    }
  }

  Future<Map<String, Object?>?> _find(String isolateId) async {
    var classId = _isolateId == isolateId ? _classId : null;
    if (classId == null) {
      classId = await _lookUpClass(isolateId);
      if (classId == null) return null;
      _isolateId = isolateId;
      _classId = classId;
    }
    final Map<String, Object?> list;
    try {
      list = await _client.call('getInstancesAsList', {
        'isolateId': isolateId,
        'objectId': classId,
        'includeSubclasses': true,
        'includeImplementers': false,
      });
    } on RpcError catch (e) {
      if (e.code == RpcError.methodNotFound) throw const HeapNotListable();
      rethrow;
    }
    var text = await _client.call('invoke', {
      'isolateId': isolateId,
      'targetId': classId,
      'selector': reader,
      'argumentIds': [list['id']],
      'disableBreakpoints': true,
    });
    if (text['type'] == '@Error' || text['type'] == 'Error') {
      throw StateError(
        'Reading the stores failed: ${text['message'] ?? 'unknown error'}',
      );
    }
    if (text['kind'] != 'String') {
      throw StateError('Reading the stores returned ${text['kind']}, not text.');
    }
    if (text['valueAsStringIsTruncated'] == true) {
      text = await _client.call('getObject', {
        'isolateId': isolateId,
        'objectId': text['id'],
      });
    }
    final json = jsonDecode(text['valueAsString']! as String);
    return (json as Map).cast<String, Object?>();
  }

  /// The id of [baseClass] in [isolateId], or null when [library] is not
  /// loaded there.
  Future<String?> _lookUpClass(String isolateId) async {
    final isolate = await _client.call('getIsolate', {'isolateId': isolateId});
    String? libraryId;
    for (final ref in isolate['libraries'] as List<Object?>? ?? const []) {
      if (ref is Map && ref['uri'] == library) {
        libraryId = ref['id'] as String?;
        break;
      }
    }
    if (libraryId == null) return null;
    final lib = await _client.call('getObject', {
      'isolateId': isolateId,
      'objectId': libraryId,
    });
    for (final ref in lib['classes'] as List<Object?>? ?? const []) {
      if (ref is Map && ref['name'] == baseClass) return ref['id'] as String?;
    }
    throw StateError(
      'This version of package:lucia has no $baseClass class; update '
      'package:lucia to match the DevTools extension.',
    );
  }
}
