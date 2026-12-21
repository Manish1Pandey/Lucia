import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/vm/rpc.dart';
import 'package:lucia_devtools_extension/src/vm/vm_client.dart';

import 'support/fake_vm.dart';

final _uri = Uri.parse('ws://127.0.0.1:8181/abc=/ws');

void main() {
  test('connect checks the VM, listens to Isolate and Extension, picks the main isolate', () async {
    final vm = FakeVm();
    final client = await VmClient.connect(_uri, vm.open);
    expect(vm.listened, ['Isolate', 'Extension']);
    expect(client.mainIsolate?.id, 'isolates/1');
    final result = await client.callServiceExtension('ext.lucia.log');
    expect(result['method'], 'ext.lucia.log');
    expect(vm.calls, ['ext.lucia.log@isolates/1']);
    await client.close();
  });

  test('the main isolate is the one running Lucia, then Flutter, then main()', () async {
    final vm = FakeVm(isolates: {
      'isolates/bg': [],
      'isolates/ui': ['ext.flutter.reassemble'],
      'isolates/app': ['ext.lucia.log'],
    });
    var client = await VmClient.connect(_uri, vm.open);
    expect(client.mainIsolate?.id, 'isolates/app');
    await client.close();

    final flutter = FakeVm(isolates: {'isolates/bg': [], 'isolates/ui': ['ext.flutter.reassemble']});
    client = await VmClient.connect(_uri, flutter.open);
    expect(client.mainIsolate?.id, 'isolates/ui');
    await client.close();

    final dart = FakeVm(isolates: {'isolates/bg': [], 'isolates/m': []})
      ..names['isolates/m'] = 'app.dart:main()';
    client = await VmClient.connect(_uri, dart.open);
    expect(client.mainIsolate?.id, 'isolates/m');
    await client.close();
  });

  test('extension arguments are passed with the isolate id', () async {
    final vm = FakeVm();
    Map<String, Object?>? seen;
    vm.onExtension = (method, params) {
      seen = params;
      return {'enabled': true};
    };
    final client = await VmClient.connect(_uri, vm.open);
    await client.callServiceExtension('ext.lucia.jumpTo', args: {'index': '2'});
    expect(seen, {'index': '2', 'isolateId': 'isolates/1'});
    await client.close();
  });

  test('a hot restart: calls wait for the new isolate and go to it', () async {
    final vm = FakeVm();
    final client = await VmClient.connect(_uri, vm.open);
    final changes = <VmChange>[];
    client.changes.listen(changes.add);
    final t = vm.transport!;

    vm.isolates.remove('isolates/1');
    t.event('Isolate', {'kind': 'IsolateExit', 'isolate': isolateRef('isolates/1')});
    await pumpEventQueue();
    expect(client.mainIsolate, isNull);

    final call = client.callServiceExtension('ext.lucia.log');
    vm.isolates['isolates/2'] = ['ext.lucia.log'];
    t
      ..event('Isolate', {'kind': 'IsolateStart', 'isolate': isolateRef('isolates/2')})
      ..event('Isolate', {
        'kind': 'ServiceExtensionAdded',
        'extensionRPC': 'ext.lucia.log',
        'isolate': isolateRef('isolates/2'),
      });
    await call;
    expect(vm.calls, ['ext.lucia.log@isolates/2']);
    await pumpEventQueue();
    expect(changes, [VmChange.isolate, VmChange.extensionsAdded]);
    await client.close();
  });

  test('Lucia registering in another isolate makes that isolate the main one', () async {
    final vm = FakeVm(isolates: {'isolates/ui': ['ext.flutter.reassemble']});
    final client = await VmClient.connect(_uri, vm.open);
    expect(client.mainIsolate?.id, 'isolates/ui');
    vm.isolates['isolates/ui']!.add('ext.lucia.log');
    vm.transport!.event('Isolate', {
      'kind': 'ServiceExtensionAdded',
      'extensionRPC': 'ext.lucia.log',
      'isolate': isolateRef('isolates/ui'),
    });
    await pumpEventQueue();
    expect(client.mainIsolate?.id, 'isolates/ui');
    await client.close();
  });

  test('lucia:changed events from the main isolate are reported, others not', () async {
    final vm = FakeVm();
    final client = await VmClient.connect(_uri, vm.open);
    final changes = <VmChange>[];
    client.changes.listen(changes.add);
    vm.transport!
      ..event('Extension', {'kind': 'Extension', 'extensionKind': 'lucia:changed', 'isolate': isolateRef('isolates/1')})
      ..event('Extension', {'kind': 'Extension', 'extensionKind': 'lucia:changed', 'isolate': isolateRef('isolates/other')})
      ..event('Extension', {'kind': 'Extension', 'extensionKind': 'Flutter.Frame', 'isolate': isolateRef('isolates/1')});
    await pumpEventQueue();
    expect(changes, [VmChange.luciaChanged]);
    await client.close();
  });

  test('lucia:queries and lucia:sync events from the main isolate are data changes', () async {
    final vm = FakeVm();
    final client = await VmClient.connect(_uri, vm.open);
    final changes = <VmChange>[];
    client.changes.listen(changes.add);
    vm.transport!
      ..event('Extension', {'kind': 'Extension', 'extensionKind': 'lucia:queries', 'isolate': isolateRef('isolates/1')})
      ..event('Extension', {'kind': 'Extension', 'extensionKind': 'lucia:sync', 'isolate': isolateRef('isolates/1')})
      ..event('Extension', {'kind': 'Extension', 'extensionKind': 'lucia:queries', 'isolate': isolateRef('isolates/other')});
    await pumpEventQueue();
    expect(changes, [VmChange.dataChanged, VmChange.dataChanged]);
    await client.close();
  });

  test('errors: unknown extension, collected isolate, no isolate at all', () async {
    final vm = FakeVm(isolates: {'isolates/1': ['ext.flutter.reassemble']});
    final client = await VmClient.connect(_uri, vm.open);
    await expectLater(
      client.callServiceExtension('ext.lucia.log'),
      throwsA(isA<RpcError>().having((e) => e.code, 'code', RpcError.methodNotFound)),
    );

    vm.isolates.clear(); // collected without an exit event yet
    await expectLater(client.callServiceExtension('ext.flutter.reassemble'), throwsA(isA<SentinelError>()));

    await expectLater(
      client.callServiceExtension('ext.lucia.log', wait: const Duration(milliseconds: 10)),
      throwsA(isA<StateError>()),
    );
    await client.close();
  });

  test('a VM that does not answer getVersion is not connected', () async {
    final vm = FakeVm();
    Future<RpcTransport> open(Uri uri) async {
      final t = await vm.open(uri) as FakeTransport;
      t.onRequest = (method, params) => throw FakeRpcError(-32603, 'broken');
      return t;
    }

    await expectLater(VmClient.connect(_uri, open), throwsA(isA<RpcError>()));
    await vm.transport!.done;
  });

  test('done completes and changes close when the app goes away', () async {
    final vm = FakeVm();
    final client = await VmClient.connect(_uri, vm.open);
    final closed = Completer<void>();
    client.changes.listen(null, onDone: closed.complete);
    vm.transport!.drop();
    await client.done;
    await closed.future;
    expect(client.isClosed, isTrue);
  });
}
