import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/vm/rpc.dart';

/// An in-memory transport: records what is sent, lets the test answer.
class FakeTransport implements RpcTransport {
  final sent = <Map<String, Object?>>[];
  final _messages = StreamController<String>();
  final _done = Completer<void>();

  /// Called for every request; return a result map, throw [FakeRpcError]
  /// for an error response, or return null to leave it unanswered.
  Map<String, Object?>? Function(String method, Map<String, Object?> params)? onRequest;

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void send(String message) {
    if (_done.isCompleted) throw StateError('closed');
    final json = (jsonDecode(message) as Map).cast<String, Object?>();
    sent.add(json);
    final handler = onRequest;
    if (handler == null) return;
    final method = json['method']! as String;
    final params = (json['params']! as Map).cast<String, Object?>();
    scheduleMicrotask(() {
      if (_done.isCompleted) return;
      try {
        final result = handler(method, params);
        if (result != null) reply(json['id']!, result: result);
      } on FakeRpcError catch (e) {
        reply(json['id']!, error: {'code': e.code, 'message': e.message, 'data': ?e.data});
      }
    });
  }

  void reply(Object id, {Map<String, Object?>? result, Map<String, Object?>? error}) =>
      push({'jsonrpc': '2.0', 'id': id, 'result': ?result, 'error': ?error});

  void push(Map<String, Object?> message) => _messages.add(jsonEncode(message));

  void raw(String text) => _messages.add(text);

  void event(String streamId, Map<String, Object?> event) => push({
    'jsonrpc': '2.0',
    'method': 'streamNotify',
    'params': {'streamId': streamId, 'event': {'type': 'Event', ...event}},
  });

  /// The connection drops (app stopped).
  void drop() {
    if (_done.isCompleted) return;
    _done.complete();
    unawaited(_messages.close());
  }

  @override
  Future<void> close() async => drop();
}

class FakeRpcError implements Exception {
  FakeRpcError(this.code, this.message, [this.data]);
  final int code;
  final String message;
  final Object? data;
}

Map<String, Object?> isolateRef(String id, {String name = 'main', bool system = false}) => {
  'type': '@Isolate',
  'id': id,
  'name': name,
  'number': id,
  'isSystemIsolate': system,
};

/// A VM with isolates and their extensions, and Lucia's handlers.
///
/// The heap holds Lucia's stores the way the real VM service shows them:
/// `package:lucia/src/core.dart` among the isolate's libraries, its
/// `_StoreCore` class, `getInstancesAsList` for it, and `invoke` of
/// `devToolsStores` on that list returning the stores JSON as a string
/// (truncated to 128 characters in the reference, as the VM does).
class FakeVm {
  FakeVm({Map<String, List<String>>? isolates})
      : isolates = isolates ?? {'isolates/1': ['ext.flutter.reassemble', 'ext.lucia.log']};

  /// Isolate id -> registered extensions.
  final Map<String, List<String>> isolates;
  final names = <String, String>{};
  final calls = <String>[];

  /// Heap requests, as `method@isolateId`.
  final heapCalls = <String>[];

  /// Whether `package:lucia` is loaded in the app.
  bool luciaLoaded = true;

  /// False for a VM service that cannot list instances (DWDS, web).
  bool heapListable = true;

  /// The stores on the heap, as `devToolsStores` reports them.
  Map<String, Object?> Function() heapStores = () => {'stores': <Object?>[]};

  /// What `invoke` returns instead of the stores text, when set.
  Map<String, Object?>? invokeResult;

  int _lists = 0;
  String? _storesText;
  final listened = <String>[];
  Map<String, Object?> Function(String method, Map<String, Object?> params)? onExtension;
  FakeTransport? transport;

  Future<RpcTransport> open(Uri uri) async {
    final t = FakeTransport()..onRequest = _handle;
    transport = t;
    return t;
  }

  Map<String, Object?>? _handle(String method, Map<String, Object?> params) {
    switch (method) {
      case 'getVersion':
        return {'type': 'Version', 'major': 4, 'minor': 20};
      case 'streamListen':
        listened.add(params['streamId']! as String);
        return {'type': 'Success'};
      case 'getVM':
        return {
          'type': 'VM',
          'isolates': [
            for (final id in isolates.keys) isolateRef(id, name: names[id] ?? 'main'),
          ],
          'systemIsolates': [isolateRef('isolates/sys', name: 'vm-service', system: true)],
        };
      case 'getIsolate':
        final id = params['isolateId']! as String;
        final ext = isolates[id];
        if (ext == null) return {'type': 'Sentinel', 'kind': 'Collected', 'valueAsString': '<collected>'};
        heapCalls.add('getIsolate@$id');
        return {
          'type': 'Isolate',
          'id': id,
          'name': names[id] ?? 'main',
          'extensionRPCs': ext,
          'libraries': [
            {'type': '@Library', 'id': 'libraries/@0', 'uri': 'dart:core'},
            if (luciaLoaded) {'type': '@Library', 'id': 'libraries/@7', 'uri': 'package:lucia/src/core.dart'},
          ],
        };
      case 'getObject':
        final id = params['isolateId']! as String;
        final objectId = params['objectId']! as String;
        heapCalls.add('getObject:$objectId@$id');
        if (objectId == 'libraries/@7') {
          return {
            'type': 'Library',
            'id': objectId,
            'uri': 'package:lucia/src/core.dart',
            'classes': [
              {'type': '@Class', 'id': 'classes/20', 'name': 'Store'},
              {'type': '@Class', 'id': 'classes/21', 'name': '_StoreCore'},
            ],
          };
        }
        if (objectId == 'objects/text' && _storesText != null) {
          return {'type': 'Instance', 'kind': 'String', 'id': objectId, 'length': _storesText!.length, 'valueAsString': _storesText};
        }
        return {'type': 'Sentinel', 'kind': 'Expired', 'valueAsString': '<expired>'};
      case 'getInstancesAsList':
        final id = params['isolateId']! as String;
        heapCalls.add('getInstancesAsList@$id');
        if (!heapListable) throw FakeRpcError(-32601, 'getInstancesAsList: Not supported on web devices');
        expect(params, containsPair('objectId', 'classes/21'));
        expect(params, containsPair('includeSubclasses', true));
        return {'type': '@Instance', 'kind': 'List', 'id': 'objects/list${++_lists}', 'length': 0};
      case 'invoke':
        final id = params['isolateId']! as String;
        heapCalls.add('invoke@$id');
        expect(params, containsPair('targetId', 'classes/21'));
        expect(params, containsPair('selector', 'devToolsStores'));
        expect(params['argumentIds'], ['objects/list$_lists']);
        if (invokeResult != null) return invokeResult;
        final text = _storesText = jsonEncode(heapStores());
        final truncated = text.length > 128;
        return {
          'type': '@Instance',
          'kind': 'String',
          'id': 'objects/text',
          'length': text.length,
          'valueAsString': truncated ? text.substring(0, 128) : text,
          'valueAsStringIsTruncated': ?(truncated ? true : null),
        };
    }
    if (method.startsWith('ext.')) {
      final id = params['isolateId'] as String?;
      calls.add('$method@$id');
      final ext = isolates[id];
      if (ext == null) return {'type': 'Sentinel', 'kind': 'Collected'};
      if (!ext.contains(method) && !(method.startsWith('ext.lucia.') && ext.any((e) => e.startsWith('ext.lucia.')))) {
        throw FakeRpcError(-32601, 'Method not found');
      }
      return onExtension?.call(method, params) ?? {'type': '_extensionType', 'method': method};
    }
    throw FakeRpcError(-32601, 'Method not found');
  }
}
