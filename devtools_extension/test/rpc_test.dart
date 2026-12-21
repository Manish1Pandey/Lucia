import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/vm/rpc.dart';

import 'support/fake_vm.dart';

void main() {
  late FakeTransport transport;
  late RpcClient client;

  setUp(() {
    transport = FakeTransport();
    client = RpcClient(transport);
  });

  tearDown(() => client.close());

  test('sends JSON-RPC 2.0 requests with unique ids', () {
    client.call('getVM').ignore();
    client.call('streamListen', {'streamId': 'Isolate'}).ignore();
    expect(transport.sent, [
      {'jsonrpc': '2.0', 'id': '0', 'method': 'getVM', 'params': <String, Object?>{}},
      {'jsonrpc': '2.0', 'id': '1', 'method': 'streamListen', 'params': {'streamId': 'Isolate'}},
    ]);
  });

  test('matches responses to requests by id, in any order', () async {
    final a = client.call('a');
    final b = client.call('b');
    transport
      ..reply('1', result: {'type': 'B'})
      ..reply('0', result: {'type': 'A'});
    expect(await b, {'type': 'B'});
    expect(await a, {'type': 'A'});
  });

  test('an error response becomes an RpcError with code, message, details', () async {
    final call = client.call('ext.lucia.jumpTo');
    transport.reply('0', error: {
      'code': -32000,
      'message': 'Server error',
      'data': {'details': 'Bad state: No log: call ext.lucia.enable first.'},
    });
    final error = await call.then<Object?>((_) => null, onError: (Object e) => e);
    expect(error, isA<RpcError>()
        .having((e) => e.code, 'code', RpcError.extensionError)
        .having((e) => e.method, 'method', 'ext.lucia.jumpTo')
        .having((e) => e.details, 'details', 'Bad state: No log: call ext.lucia.enable first.'));
    expect('$error', contains('No log'));
  });

  test('an error without details falls back to the message', () async {
    final call = client.call('ext.lucia.log');
    transport.reply('0', error: {'code': -32601, 'message': 'Method not found'});
    await expectLater(call, throwsA(isA<RpcError>()
        .having((e) => e.code, 'code', RpcError.methodNotFound)
        .having((e) => e.details, 'details', 'Method not found')));
  });

  test('a Sentinel result becomes a SentinelError', () async {
    final call = client.call('getIsolate', {'isolateId': 'isolates/9'});
    transport.reply('0', result: {'type': 'Sentinel', 'kind': 'Collected', 'valueAsString': '<collected>'});
    await expectLater(call, throwsA(isA<SentinelError>().having((e) => e.kind, 'kind', 'Collected')));
  });

  test('a response without a result object is an error', () async {
    final call = client.call('getVM');
    transport.push({'jsonrpc': '2.0', 'id': '0', 'result': 'nope'});
    await expectLater(call, throwsA(isA<RpcError>()));
  });

  test('streamNotify messages arrive as events; junk and unknown ids are ignored', () async {
    final events = <VmEvent>[];
    client.events.listen(events.add);
    transport
      ..raw('not json')
      ..raw('[1,2]')
      ..reply('99', result: {'type': 'Success'})
      ..event('Extension', {
        'kind': 'Extension',
        'extensionKind': 'lucia:changed',
        'extensionData': {'length': 3},
        'isolate': isolateRef('isolates/1'),
      })
      ..event('Isolate', {'kind': 'ServiceExtensionAdded', 'extensionRPC': 'ext.lucia.log', 'isolate': isolateRef('isolates/1')});
    await pumpEventQueue();
    expect(events, hasLength(2));
    expect(events[0].streamId, 'Extension');
    expect(events[0].extensionKind, 'lucia:changed');
    expect(events[0].extensionData, {'length': 3});
    expect(events[0].isolate?.id, 'isolates/1');
    expect(events[1].kind, 'ServiceExtensionAdded');
    expect(events[1].extensionRPC, 'ext.lucia.log');
  });

  test('pending calls fail with ConnectionClosed when the connection drops', () async {
    final call = client.call('getVM');
    transport.drop();
    await expectLater(call, throwsA(isA<ConnectionClosed>()));
    await client.done;
    expect(client.isClosed, isTrue);
    await expectLater(client.call('getVM'), throwsA(isA<ConnectionClosed>()));
  });

  test('close fails pending calls and closes the transport', () async {
    final call = expectLater(client.call('getVM'), throwsA(isA<ConnectionClosed>()));
    await client.close();
    await call;
    await transport.done;
  });
}
