import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/host/host.dart';
import 'package:lucia_devtools_extension/src/host/protocol.dart';

const _origin = 'http://127.0.0.1:9100';

class FakeWindow implements HostWindow {
  FakeWindow([String url = '$_origin/devtools/lucia/']) : location = Uri.parse(url);

  @override
  Uri location;

  @override
  String get origin => _origin;

  final posted = <({Map<String, Object?> message, String target})>[];
  final _messages = StreamController<WindowMessage>.broadcast(sync: true);
  int reloads = 0;

  @override
  Stream<WindowMessage> get messages => _messages.stream;

  @override
  void postToParent(Map<String, Object?> message, String targetOrigin) =>
      posted.add((message: message, target: targetOrigin));

  @override
  void replaceLocation(Uri uri) => location = uri;

  @override
  void reload() => reloads++;

  void receive(Object? data, {String origin = _origin, bool fromParent = true}) =>
      _messages.add(WindowMessage(data: data, origin: origin, fromParent: fromParent));
}

void main() {
  group('HostEvent', () {
    test('parses DevTools messages', () {
      final event = HostEvent.tryParse({
        'type': 'vmServiceConnection',
        'data': {'uri': 'ws://127.0.0.1:1/x=/ws'},
      })!;
      expect(event.type, HostEventType.vmServiceConnection);
      expect(event.data, {'uri': 'ws://127.0.0.1:1/x=/ws'});
      expect(event.source, isNull);
      expect(HostEvent.tryParse({'type': 'ping'})!.type, HostEventType.ping);
      expect(HostEvent.tryParse({'type': 'brandNew'})!.type, HostEventType.unknown);
      expect(HostEvent.tryParse({'type': 'ping', 'source': 'ExtensionManager'})!.source, 'ExtensionManager');
    });

    test('rejects what is not a host event', () {
      expect(HostEvent.tryParse(null), isNull);
      expect(HostEvent.tryParse('ping'), isNull);
      expect(HostEvent.tryParse({'data': <String, Object?>{}}), isNull);
      expect(HostEvent.tryParse({'type': 3}), isNull);
      expect(HostEvent.tryParse({'type': 'ping', 'data': 'x'}), isNull);
    });

    test('messages to DevTools have the formats DevTools reads', () {
      expect(HostEvent.pong.toMessage(), {'type': 'pong', 'source': 'ExtensionManager'});
      expect(HostEvent.requestVmService.toMessage(), {'type': 'vmServiceConnection', 'source': 'ExtensionManager'});
      expect(HostEvent.notification('hi').toMessage(), {
        'type': 'showNotification',
        'data': {'message': 'hi'},
        'source': 'ExtensionManager',
      });
      expect(
        HostEvent.banner(id: 'k', type: 'warning', message: 'm', extensionName: 'lucia').toMessage(),
        {
          'type': 'showBannerMessage',
          'data': {
            'id': 'k',
            'bannerMessageType': 'warning',
            'message': 'm',
            'extensionName': 'lucia',
            'ignoreIfAlreadyDismissed': true,
            'dismissOnConnectionChanges': true,
          },
          'source': 'ExtensionManager',
        },
      );
      expect(() => HostEvent.banner(id: 'k', type: 'info', message: 'm', extensionName: 'lucia'), throwsArgumentError);
      expect(HostEvent.copy('text').toMessage()['data'], {'content': 'text', 'successMessage': 'Copied to clipboard'});
    });

    test('directions', () {
      expect(HostEventType.ping.supports(HostEventDirection.toExtension), isTrue);
      expect(HostEventType.showNotification.supports(HostEventDirection.toExtension), isFalse);
      expect(HostEventType.vmServiceConnection.supports(HostEventDirection.toDevTools), isTrue);
    });
  });

  group('URIs and origins', () {
    test('normalizeVmServiceUri cleans like DevTools and only allows loopback', () {
      expect('${normalizeVmServiceUri(' http://127.0.0.1:60667/72K34Xmq0X0=/#/vm ')}', 'http://127.0.0.1:60667/72K34Xmq0X0=/');
      expect('${normalizeVmServiceUri('http://127.0.0.1:9101?uri=http%3A%2F%2F127.0.0.1%3A56142%2FHOwgrxalK00%3D%2F')}',
          'http://127.0.0.1:56142/HOwgrxalK00=/');
      expect('${normalizeVmServiceUri('ws://localhost:8181/abc=/ws')}', 'ws://localhost:8181/abc=/ws');
      expect(normalizeVmServiceUri('ws://[::1]:8181/ws'), isNotNull);
      expect(normalizeVmServiceUri('ws://example.com:8181/ws'), isNull);
      expect(normalizeVmServiceUri('ftp://127.0.0.1/'), isNull);
      expect(normalizeVmServiceUri('/relative'), isNull);
    });

    test('webSocketUri maps the service URI like vm_service does', () {
      expect('${webSocketUri(Uri.parse('http://127.0.0.1:1/a=/'))}', 'ws://127.0.0.1:1/a=/ws');
      expect('${webSocketUri(Uri.parse('https://127.0.0.1:1/a='))}', 'wss://127.0.0.1:1/a=/ws');
      expect('${webSocketUri(Uri.parse('ws://127.0.0.1:1/a=/ws'))}', 'ws://127.0.0.1:1/a=/ws');
      expect(isSseUri(Uri.parse('sse://127.0.0.1:1/\$debugHandler')), isTrue);
      expect('${sseHttpUri(Uri.parse('sses://127.0.0.1:1/x'))}', 'https://127.0.0.1:1/x');
    });

    test('isAllowedDevToolsOrigin', () {
      expect(isAllowedDevToolsOrigin(_origin, windowOrigin: _origin), isTrue);
      expect(isAllowedDevToolsOrigin('http://localhost:9200', windowOrigin: _origin), isTrue);
      expect(isAllowedDevToolsOrigin('https://evil.example', windowOrigin: _origin), isFalse);
      expect(isAllowedDevToolsOrigin('null', windowOrigin: _origin), isFalse);
      expect(isAllowedDevToolsOrigin('', windowOrigin: _origin), isFalse);
      expect(isAllowedDevToolsOrigin('http://127.0.0.1:9100/path', windowOrigin: _origin), isFalse);
      expect(isAllowedDevToolsOrigin('https://ide.example', windowOrigin: 'https://ide.example'), isTrue);
    });

    test('theme values', () {
      expect(isDarkTheme(null), isTrue);
      expect(isDarkTheme('dark'), isTrue);
      expect(isDarkTheme('light'), isFalse);
    });
  });

  group('DevToolsHost handshake', () {
    test('without uri= it asks DevTools for the VM service', () {
      final window = FakeWindow();
      DevToolsHost(window).start();
      expect(window.posted.single.message, {'type': 'vmServiceConnection', 'source': 'ExtensionManager'});
      expect(window.posted.single.target, _origin);
      expect(window.location.queryParameters['theme'], 'dark');
    });

    test('with uri= and theme= in the URL it connects at once, light', () {
      final window = FakeWindow('$_origin/?uri=ws://127.0.0.1:8181/a%3D/ws&theme=light');
      final host = DevToolsHost(window)..start();
      expect(window.posted, isEmpty);
      expect('${host.connection.value?.uri}', 'ws://127.0.0.1:8181/a=/ws');
      expect(host.dark.value, isFalse);
    });

    test('ping is answered with pong to the sender origin', () {
      final window = FakeWindow();
      DevToolsHost(window).start();
      window.posted.clear();
      window.receive({'type': 'ping'}, origin: 'http://localhost:9200');
      expect(window.posted.single.message, {'type': 'pong', 'source': 'ExtensionManager'});
      expect(window.posted.single.target, 'http://localhost:9200');
    });

    test('vmServiceConnection connects; a repeat is heard; null disconnects', () {
      final window = FakeWindow();
      final host = DevToolsHost(window)..start();
      final requests = <ConnectRequest?>[];
      host.connection.addListener(() => requests.add(host.connection.value));
      window
        ..receive({'type': 'vmServiceConnection', 'data': {'uri': 'http://127.0.0.1:5/a=/'}})
        ..receive({'type': 'vmServiceConnection', 'data': {'uri': 'http://127.0.0.1:5/a=/'}});
      host.connected(requests.last!.uri!);
      expect(window.location.queryParameters['uri'], 'http://127.0.0.1:5/a=/');
      window.receive({'type': 'vmServiceConnection', 'data': {'uri': null}});
      expect(requests.map((r) => r?.uri?.toString()), ['http://127.0.0.1:5/a=/', 'http://127.0.0.1:5/a=/', null]);
      expect(window.location.queryParameters.containsKey('uri'), isFalse);
    });

    test('a bad URI is reported to DevTools as a notification', () {
      final window = FakeWindow();
      final host = DevToolsHost(window)..start();
      window.posted.clear();
      window.receive({'type': 'vmServiceConnection', 'data': {'uri': 'http://example.com/x'}});
      expect(host.connection.value, isNull);
      expect(window.posted.single.message['type'], 'showNotification');
      expect((window.posted.single.message['data']! as Map)['message'], contains('Unable to connect extension'));
    });

    test('themeUpdate switches the theme and records it in the URL', () {
      final window = FakeWindow();
      final host = DevToolsHost(window)..start();
      window.receive({'type': 'themeUpdate', 'data': {'theme': 'light'}});
      expect(host.dark.value, isFalse);
      expect(window.location.queryParameters['theme'], 'light');
      window.receive({'type': 'themeUpdate', 'data': {'theme': 'dark'}});
      expect(host.dark.value, isTrue);
    });

    test('forceReload reloads', () {
      final window = FakeWindow();
      DevToolsHost(window).start();
      window.receive({'type': 'forceReload'});
      expect(window.reloads, 1);
    });

    test('ignored: not the parent, foreign origin, own echo, wrong direction, junk', () {
      final window = FakeWindow();
      final host = DevToolsHost(window)..start();
      window.posted.clear();
      window
        ..receive({'type': 'ping'}, fromParent: false)
        ..receive({'type': 'ping'}, origin: 'https://evil.example')
        ..receive({'type': 'ping', 'source': 'ExtensionManager'})
        ..receive({'type': 'showNotification', 'data': {'message': 'x'}})
        ..receive({'type': 'unknownThing'})
        ..receive('junk')
        ..receive({'type': 'themeUpdate', 'data': {'theme': 'light'}}, origin: 'https://evil.example');
      expect(window.posted, isEmpty);
      expect(host.dark.value, isTrue);
    });

    test('notifications, banners and clipboard requests go to DevTools', () {
      final window = FakeWindow();
      DevToolsHost(window)
        ..start()
        ..showNotification('n')
        ..showBanner(key: 'b', type: 'error', message: 'm')
        ..copyToClipboard('c', successMessage: 'ok');
      final types = window.posted.map((p) => p.message['type']).toList();
      expect(types, ['vmServiceConnection', 'showNotification', 'showBannerMessage', 'copyToClipboard']);
      expect((window.posted[2].message['data']! as Map)['extensionName'], 'lucia');
      expect((window.posted[3].message['data']! as Map)['successMessage'], 'ok');
    });

    test('IDE colors come from the URL', () {
      final host = DevToolsHost(FakeWindow('$_origin/?backgroundColor=%23202020&foregroundColor=%23eeeeee'));
      expect(host.ideBackground, '#202020');
      expect(host.ideForeground, '#eeeeee');
    });
  });
}
