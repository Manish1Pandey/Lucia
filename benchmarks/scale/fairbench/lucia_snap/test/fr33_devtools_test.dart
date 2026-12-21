// FR-33: what the DevTools panel uses, over a real VM service connection,
// as the panel does: stores found on the heap (`getInstancesAsList`, then
// `invoke`; the app keeps no store registry) and the `ext.lucia.*` service
// extensions.
@TestOn('vm')
// Starting the app compiles it from source; after a core change, on a busy
// machine, that alone can take longer than the default 30 s.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'dart_exe.dart';

void main() {
  late Process app;
  late Uri service;
  String? isolateId;
  // Every line the app printed, read in order: a line printed before
  // anyone waits for it (READY right after the VM service line) is kept.
  final seen = <String>[];
  var read = 0;
  final lines = StreamController<String>.broadcast();

  Future<String> nextLine(bool Function(String) match) async {
    final deadline = DateTime.now().add(const Duration(minutes: 2));
    while (true) {
      while (read < seen.length) {
        final line = seen[read++];
        if (match(line)) return line;
      }
      await lines.stream.first.timeout(deadline.difference(DateTime.now()));
    }
  }

  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, String> params = const {},
  ]) async {
    final uri = service.replace(
      path: '${service.path}$method',
      queryParameters: {'isolateId': ?isolateId, ...params},
    );
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(uri)).close();
      final body =
          jsonDecode(await response.transform(utf8.decoder).join())
              as Map<String, dynamic>;
      if (body['error'] != null) throw StateError('${body['error']}');
      return body['result'] as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  setUpAll(() async {
    // Under `flutter test` the running executable is the Flutter tester.
    final dart = dartExecutable();
    app = await Process.start(dart, [
      '--enable-vm-service=0',
      '--disable-service-auth-codes',
      'test/fixtures/devtools_app.dart',
    ]);
    app.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((
      line,
    ) {
      seen.add(line);
      lines.add(line);
    });
    app.stderr.transform(utf8.decoder).listen(stderr.write);
    final listening = await nextLine((l) => l.contains('listening on'));
    service = Uri.parse(RegExp(r'http://\S+').firstMatch(listening)![0]!);
    await nextLine((l) => l == 'READY');
    final vm = await call('getVM');
    isolateId = ((vm['isolates'] as List).first as Map)['id'] as String;
  });

  tearDownAll(() async {
    await app.stdin.close();
    app.kill();
  });

  Future<String> state() async {
    app.stdin.writeln('print');
    return nextLine((l) => l.startsWith('STATE'));
  }

  // JSON-RPC over the VM service WebSocket, for calls with list params.
  Future<Map<String, dynamic>> rpc(
    String method,
    Map<String, Object?> params,
  ) async {
    final socket = await WebSocket.connect(
      service.replace(scheme: 'ws', path: '${service.path}ws').toString(),
    );
    try {
      socket.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': '1',
          'method': method,
          'params': {'isolateId': isolateId, ...params},
        }),
      );
      final reply = await socket
          .map((m) => jsonDecode(m as String) as Map<String, dynamic>)
          .firstWhere((m) => m['id'] == '1')
          .timeout(const Duration(seconds: 30));
      if (reply['error'] != null) throw StateError('${reply['error']}');
      return reply['result'] as Map<String, dynamic>;
    } finally {
      await socket.close();
    }
  }

  // The stores as the panel finds them: Lucia's store base class on the
  // heap, then `_StoreCore.devToolsStores` invoked on the instance list.
  Future<List<Map<String, dynamic>>> heapStores() async {
    final isolate = await call('getIsolate');
    final library = (isolate['libraries'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((l) => l['uri'] == 'package:lucia/src/core.dart');
    final classes =
        (await call('getObject', {
              'objectId': library['id'] as String,
            }))['classes']
            as List;
    final base = classes.cast<Map<String, dynamic>>().firstWhere(
      (c) => c['name'] == '_StoreCore',
    );
    final list = await rpc('getInstancesAsList', {
      'objectId': base['id'],
      'includeSubclasses': true,
      'includeImplementers': false,
    });
    var text = await rpc('invoke', {
      'targetId': base['id'],
      'selector': 'devToolsStores',
      'argumentIds': [list['id']],
      'disableBreakpoints': true,
    });
    if (text['valueAsStringIsTruncated'] == true) {
      text = await call('getObject', {'objectId': text['id'] as String});
    }
    final json = jsonDecode(text['valueAsString'] as String) as Map;
    return (json['stores'] as List).cast<Map<String, dynamic>>();
  }

  Future<List<Object?>> types() async =>
      (await heapStores()).map((s) => s['type']).toList();

  test('FR-33 lists every live store found on the heap, made before '
      'DevTools connected, with its state and label', () async {
    final stores = await heapStores();
    expect(stores.map((s) => s['type']), [
      'Cell<int>',
      'CounterStore',
      'ListCell<int>',
      'NameStore',
    ]);
    final byType = {for (final s in stores) s['type']: s};
    expect(byType['CounterStore']!['state'], 0);
    expect(byType['CounterStore']!['id'], isA<int>());
    expect(byType['CounterStore']!.containsKey('label'), isFalse);
    expect(byType['NameStore']!['state'], 'ana');
    expect(byType['NameStore']!['label'], 'name');
    expect(byType['Cell<int>']!['state'], 5);
    expect(byType['Cell<int>']!['label'], 'count');
    expect(byType['ListCell<int>']!['state'], [1]);
    expect(byType['ListCell<int>']!['label'], 'ids');
  });

  test('FR-33 stores made later are listed; disposed stores leave the '
      'list', () async {
    app.stdin.writeln('temp late print');
    await nextLine((l) => l.startsWith('STATE'));
    expect(await types(), containsAll(['TempStore', 'LateStore']));
    app.stdin.writeln('dispose-temp print');
    await nextLine((l) => l.startsWith('STATE'));
    expect(await types(), isNot(contains('TempStore')));
  });

  test('FR-33 a store holds nothing for DevTools: no weak reference per '
      'store', () async {
    Future<int> weakRefs() async {
      final profile = await call('getAllocationProfile', {'gc': 'true'});
      var count = 0;
      for (final member
          in (profile['members'] as List).cast<Map<String, dynamic>>()) {
        if ((member['class'] as Map)['name'] == '_WeakReference') {
          count += (member['instancesCurrent'] as num? ?? 0).toInt();
        }
      }
      return count;
    }

    final before = await weakRefs();
    app.stdin.writeln('many print');
    await nextLine((l) => l.startsWith('STATE'));
    expect(await weakRefs() - before, lessThan(10));
    expect((await types()).where((t) => t == 'Cell<int>'), hasLength(1001));
  });

  test(
    'FR-33 enable starts a log; changes show up with method names',
    () async {
      expect((await call('ext.lucia.log'))['enabled'], isFalse);
      await call('ext.lucia.enable');
      app.stdin.writeln('inc rename inc');
      await state();
      final log = await call('ext.lucia.log');
      final entries = (log['entries'] as List).cast<Map<String, dynamic>>();
      expect(entries.map((e) => '${e['store']}.${e['method']}'), [
        'CounterStore.increment',
        'NameStore.rename',
        'CounterStore.increment',
      ]);
      expect(entries.last['next'], 2);
      expect(entries.first['storeId'], isA<int>());
    },
  );

  test('FR-33 jumping moves the running app; resume returns live', () async {
    await call('ext.lucia.jumpTo', {'index': '0'});
    expect(await state(), 'STATE 1 ana 1');
    expect((await call('ext.lucia.log'))['traveling'], isTrue);
    await call('ext.lucia.resume');
    expect(await state(), 'STATE 2 bo 1');
  });

  test(
    'FR-33 changes are pushed to DevTools as lucia:changed events',
    () async {
      final socket = await WebSocket.connect(
        service.replace(scheme: 'ws', path: '${service.path}ws').toString(),
      );
      addTearDown(socket.close);
      final events = <Map<String, dynamic>>[];
      final changed = Completer<void>();
      socket.listen((message) {
        final json = jsonDecode(message as String) as Map<String, dynamic>;
        final event = (json['params'] as Map?)?['event'] as Map?;
        if (event?['extensionKind'] == 'lucia:changed') {
          final data = (event!['extensionData'] as Map).cast<String, dynamic>();
          events.add(data);
          // The VM service replays earlier events first; wait for this one.
          if (data['length'] == 4 && !changed.isCompleted) changed.complete();
        }
      });
      socket.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': '1',
          'method': 'streamListen',
          'params': {'streamId': 'Extension'},
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      app.stdin.writeln('inc');
      await changed.future.timeout(const Duration(seconds: 10));
      expect(events.last, {'length': 4, 'dropped': 0, 'traveling': false});
      expect(await state(), 'STATE 3 bo 1');
    },
  );

  test('FR-33 a bad request is an error, not a crash', () async {
    expect(
      () => call('ext.lucia.jumpTo', {'index': '99'}),
      throwsA(isA<StateError>()),
    );
    expect(await state(), 'STATE 3 bo 1');
  });

  test('FR-33 a Cell changed from app code is logged as set / update, '
      'not <unknown>', () async {
    final before = ((await call('ext.lucia.log'))['entries'] as List).length;
    app.stdin.writeln('cell-set cell-value cell-update print');
    await nextLine((l) => l.startsWith('STATE'));
    final entries = ((await call('ext.lucia.log'))['entries'] as List)
        .cast<Map<String, dynamic>>()
        .skip(before);
    expect(entries.map((e) => '${e['store']}.${e['method']}'), [
      'Cell<int>.set',
      'Cell<int>.set',
      'Cell<int>.update',
    ]);
    expect(entries.map((e) => e['next']), [6, 7, 14]);
  });

  test('FR-33 ext.lucia.track (for VM services that cannot list instances, '
      'such as web) lists only stores made after it was called', () async {
    expect((await call('ext.lucia.track'))['stores'], isEmpty);
    app.stdin.writeln('temp print');
    await nextLine((l) => l.startsWith('STATE'));
    final stores = ((await call('ext.lucia.track'))['stores'] as List)
        .cast<Map<String, dynamic>>();
    expect(stores.map((s) => s['type']), ['TempStore']);
    expect(stores.single['state'], 7);
    app.stdin.writeln('dispose-temp print');
    await nextLine((l) => l.startsWith('STATE'));
    expect((await call('ext.lucia.track'))['stores'], isEmpty);
  });
}
