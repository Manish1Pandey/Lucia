import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/connection.dart';
import 'package:lucia_devtools_extension/src/host/host.dart';
import 'package:lucia_devtools_extension/src/model.dart';
import 'package:lucia_devtools_extension/src/service_connection.dart';

import 'host_test.dart' show FakeWindow;
import 'support/fake_vm.dart';

const _ws = 'ws://127.0.0.1:8181/abc=/ws';

Map<String, Object?> _lucia(String method, Map<String, Object?> params) => switch (method) {
  'ext.lucia.track' => {
    'stores': [
      {'id': 9, 'type': 'LateStore', 'state': 3},
    ],
  },
  'ext.lucia.jumpTo' => {'enabled': true, 'traveling': true, 'position': int.parse(params['index']! as String), 'entries': <Object?>[]},
  _ => {'enabled': method == 'ext.lucia.enable'},
};

void main() {
  late FakeWindow window;
  late DevToolsHost host;
  late FakeVm vm;
  late ServiceConnection connection;

  setUp(() {
    window = FakeWindow();
    host = DevToolsHost(window)..start();
    vm = FakeVm()
      ..onExtension = _lucia
      ..heapStores = () => {
            'stores': [
              {'id': 7, 'type': 'Cell<int>', 'state': 1, 'label': 'count'},
            ],
          };
    connection = ServiceConnection(host, vm.open, retryDelays: const [Duration(milliseconds: 5), Duration(milliseconds: 5)]);
  });

  tearDown(() async {
    await connection.dispose();
    host.dispose();
  });

  Future<void> devToolsSends(String? uri) async {
    window.receive({'type': 'vmServiceConnection', 'data': {'uri': uri}});
    await pumpEventQueue();
  }

  test('waits for DevTools, then connects, lists stores from the heap and calls ext.lucia.*', () async {
    expect(connection.status.value.state, LinkState.waiting);
    await expectLater(connection.stores(), throwsA(isA<StateError>()));
    final changes = <void>[];
    connection.changes.listen(changes.add);

    await devToolsSends(_ws);
    expect(connection.status.value, LinkStatus.connected);
    expect(changes, hasLength(1)); // the panel refreshes on connect
    expect(window.location.queryParameters['uri'], _ws);

    final stores = await connection.stores();
    expect(stores.complete, isTrue);
    expect(stores.stores.single.type, 'Cell<int>');
    expect(stores.stores.single.label, 'count');
    expect(stores.stores.single.id, 7);
    expect(vm.heapCalls, [
      'getIsolate@isolates/1', // during connect: the isolate's extensions
      'getIsolate@isolates/1',
      'getObject:libraries/@7@isolates/1',
      'getInstancesAsList@isolates/1',
      'invoke@isolates/1',
    ]);
    // The store class is looked up once per isolate.
    vm.heapCalls.clear();
    await connection.stores();
    expect(vm.heapCalls, ['getInstancesAsList@isolates/1', 'invoke@isolates/1']);
    expect((await connection.enable()).enabled, isTrue);
    expect((await connection.jumpTo(3)).position, 3);
    expect((await connection.resume()).enabled, isFalse);
    expect(vm.calls, [
      'ext.lucia.enable@isolates/1',
      'ext.lucia.jumpTo@isolates/1',
      'ext.lucia.resume@isolates/1',
    ]);
  });

  test('a long stores text truncated in the reply is read in full', () async {
    vm.heapStores = () => {
          'stores': [
            for (var i = 0; i < 20; i++) {'id': i, 'type': 'Cell<int>', 'state': i},
          ],
        };
    await devToolsSends(_ws);
    final stores = await connection.stores();
    expect(stores.stores, hasLength(20));
    expect(stores.stores.last.state, 19);
    expect(vm.heapCalls, contains('getObject:objects/text@isolates/1'));
  });

  test('no Lucia in the app: no stores; Lucia not started for the log', () async {
    vm
      ..luciaLoaded = false
      ..isolates['isolates/1'] = ['ext.flutter.reassemble'];
    await devToolsSends(_ws);
    expect((await connection.stores()).stores, isEmpty);
    expect(vm.heapCalls, isNot(contains('getInstancesAsList@isolates/1')));
    await expectLater(connection.log(), throwsA(isA<LuciaNotStarted>()));
  });

  test('a VM service that cannot list instances (web) uses ext.lucia.track; '
      'the list says it may miss stores', () async {
    vm.heapListable = false;
    await devToolsSends(_ws);
    final stores = await connection.stores();
    expect(stores.complete, isFalse);
    expect(stores.stores.single.type, 'LateStore');
    expect(vm.calls, ['ext.lucia.track@isolates/1']);
    // Not asked again on this connection.
    vm.heapCalls.clear();
    await connection.stores();
    expect(vm.heapCalls, isNot(contains('getInstancesAsList@isolates/1')));
  });

  test('a failed store read is a readable error', () async {
    vm.invokeResult = {'type': '@Error', 'kind': 'UnhandledException', 'message': 'NoSuchMethodError: devToolsStores'};
    await devToolsSends(_ws);
    await expectLater(
      connection.stores(),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('NoSuchMethodError'))),
    );
  });

  test('a hot restart (new isolate) looks the store class up again', () async {
    await devToolsSends(_ws);
    await connection.stores();
    vm.isolates
      ..remove('isolates/1')
      ..['isolates/2'] = ['ext.lucia.log'];
    vm.transport!.event('Isolate', {'kind': 'IsolateExit', 'isolate': isolateRef('isolates/1')});
    vm.transport!.event('Isolate', {'kind': 'IsolateStart', 'isolate': isolateRef('isolates/2')});
    await pumpEventQueue();
    vm.heapCalls.clear();
    expect((await connection.stores()).stores.single.type, 'Cell<int>');
    expect(vm.heapCalls, [
      'getIsolate@isolates/2',
      'getObject:libraries/@7@isolates/2',
      'getInstancesAsList@isolates/2',
      'invoke@isolates/2',
    ]);
  });

  test('lucia:changed reaches the panel', () async {
    await devToolsSends(_ws);
    final changes = <void>[];
    connection.changes.listen(changes.add);
    vm.transport!.event('Extension', {'kind': 'Extension', 'extensionKind': 'lucia:changed', 'isolate': isolateRef('isolates/1')});
    await pumpEventQueue();
    expect(changes, hasLength(1));
  });

  test('errors are mapped to readable messages', () async {
    vm.isolates['isolates/1'] = ['ext.flutter.reassemble']; // Lucia not started
    await devToolsSends(_ws);
    await expectLater(connection.log(), throwsA(isA<LuciaNotStarted>()));
    expect('${const LuciaNotStarted()}', contains('first store'));

    vm.isolates['isolates/1'] = ['ext.lucia.jumpTo'];
    vm.onExtension = (method, params) => throw FakeRpcError(-32000, 'Server error', {'details': 'Bad state: No log'});
    await expectLater(
      connection.jumpTo(0),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'ext.lucia.jumpTo: Bad state: No log')),
    );
  });

  test('queries: none before the app makes a CachedQuery; then the list, '
      'and actions send their ids', () async {
    await devToolsSends(_ws);
    // ext.lucia.* is there (stores), but not ext.lucia.queries yet.
    vm.onExtension = (method, params) => switch (method) {
          'ext.lucia.queries' || 'ext.lucia.syncQueues' => throw FakeRpcError(-32601, 'Method not found'),
          _ => _lucia(method, params),
        };
    final none = await connection.queries();
    expect(none.available, isFalse);
    expect((await connection.syncQueues()).available, isFalse);

    final sent = <Map<String, Object?>>[];
    final queries = {
      'queries': [
        {
          'id': 5,
          'type': 'CachedQuery<int, String>',
          'label': 'user',
          'staleAfterMs': 30000,
          'keepForMs': null,
          'cells': [
            {'id': 9, 'key': '1', 'status': 'fresh', 'hasData': true, 'data': 'ana', 'ageMs': 1200, 'listeners': 2, 'lastFetchMs': 180.5, 'fetches': 1, 'failures': 0},
            {'id': 10, 'key': '2', 'status': 'error', 'hasData': false, 'error': 'gone', 'listeners': 0, 'fetches': 1, 'failures': 1},
          ],
        },
      ],
    };
    vm.onExtension = (method, params) {
      sent.add({'method': method, ...params}..remove('isolateId'));
      return switch (method) {
        'ext.lucia.queries' || 'ext.lucia.queryAction' => queries,
        'ext.lucia.syncQueues' || 'ext.lucia.syncAction' => {
            'queues': [
              {
                'id': 3,
                'key': 'lucia.syncQueue',
                'label': 'outbox',
                'syncing': true,
                'online': false,
                'retryWaiting': true,
                'maxAttempts': 8,
                'pending': [
                  {'id': 'a', 'name': 'like', 'data': '"p1"', 'attempts': 2, 'lastError': 'timeout'},
                ],
                'failed': <Object?>[],
              },
            ],
          },
        _ => _lucia(method, params),
      };
    };
    final list = await connection.queries();
    expect(list.available, isTrue);
    expect(list.cellCount, 2);
    final query = list.queries.single;
    expect(query.name, 'user');
    expect(query.staleAfterMs, 30000);
    expect(query.keepForMs, isNull);
    expect(query.refetchEveryMs, isNull);
    final one = query.cells.first;
    expect(one.status, QueryStatus.fresh);
    expect(one.data, 'ana');
    expect(one.ageMs, 1200);
    expect(one.listeners, 2);
    expect(one.lastFetchMs, 180.5);
    expect(query.cells.last.status, QueryStatus.error);
    expect(query.cells.last.error, 'gone');
    expect(query.cells.last.failures, 1);

    await connection.queryAction(QueryAction.invalidate, query: 5, cell: 9);
    await connection.queryAction(QueryAction.remove, query: 5);
    await connection.queryAction(QueryAction.refetchStale);
    expect(sent.skip(1), [
      {'method': 'ext.lucia.queryAction', 'action': 'invalidate', 'query': '5', 'cell': '9'},
      {'method': 'ext.lucia.queryAction', 'action': 'remove', 'query': '5'},
      {'method': 'ext.lucia.queryAction', 'action': 'refetchStale'},
    ]);

    final sync = await connection.syncQueues();
    final queue = sync.queues.single;
    expect(queue.name, 'outbox');
    expect(queue.syncing, isTrue);
    expect(queue.online, isFalse);
    expect(queue.retryWaiting, isTrue);
    expect(queue.pending.single.attempts, 2);
    expect(queue.pending.single.lastError, 'timeout');
    sent.clear();
    await connection.syncAction(SyncAction.retryFailed, 3);
    expect(sent, [
      {'method': 'ext.lucia.syncAction', 'action': 'retryFailed', 'queue': '3'},
    ]);
  });

  test('a failed query action is a readable error', () async {
    await devToolsSends(_ws);
    vm.onExtension = (method, params) =>
        throw FakeRpcError(-32000, 'Server error', {'details': 'Invalid argument(s): That key of user is no longer cached.'});
    await expectLater(
      connection.queryAction(QueryAction.refetch, query: 1, cell: 2),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('no longer cached'))),
    );
  });

  test('lucia:queries and lucia:sync reach the panel', () async {
    await devToolsSends(_ws);
    final changes = <void>[];
    connection.changes.listen(changes.add);
    vm.transport!
      ..event('Extension', {'kind': 'Extension', 'extensionKind': 'lucia:queries', 'isolate': isolateRef('isolates/1')})
      ..event('Extension', {'kind': 'Extension', 'extensionKind': 'lucia:sync', 'isolate': isolateRef('isolates/1')});
    await pumpEventQueue();
    expect(changes, hasLength(2));
  });

  test('null from DevTools disconnects; a new URI reconnects', () async {
    await devToolsSends(_ws);
    final first = vm.transport!;
    await devToolsSends(null);
    expect(connection.status.value.state, LinkState.waiting);
    await first.done;
    await devToolsSends(_ws);
    expect(connection.status.value, LinkStatus.connected);
    expect(vm.transport, isNot(same(first)));
  });

  test('a dropped connection is retried', () async {
    await devToolsSends(_ws);
    final first = vm.transport!;
    first.drop();
    await pumpEventQueue();
    expect(connection.status.value.state, LinkState.failed);
    expect(connection.status.value.message, contains('lost'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(connection.status.value, LinkStatus.connected);
    expect(vm.transport, isNot(same(first)));
  });

  test('a failed connect notifies DevTools, retries, then gives up', () async {
    var opens = 0;
    final failing = ServiceConnection(host, (uri) async {
      opens++;
      throw StateError('refused');
    }, retryDelays: const [Duration(milliseconds: 1), Duration(milliseconds: 1)]);
    await devToolsSends(_ws);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(opens, 2);
    expect(failing.status.value.state, LinkState.failed);
    expect(failing.status.value.message, contains('refused'));
    final notes = window.posted.where((p) => p.message['type'] == 'showNotification');
    expect(notes, hasLength(1));
    await failing.dispose();
  });

  test('requests in flight when the app goes fail cleanly', () async {
    await devToolsSends(_ws);
    vm.transport!.onRequest = (method, params) => null; // never answers
    final call = expectLater(connection.log(), throwsA(isA<StateError>()));
    vm.transport!.drop();
    await call;
  });
}
