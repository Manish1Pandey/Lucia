/// A [HostWindow] for running the panel outside a browser: no parent, no
/// messages. The VM service URI comes from the `LUCIA_VM_SERVICE_URI`
/// environment variable when set.
library;

import 'dart:async';
import 'dart:io';

import 'host.dart';
import 'protocol.dart';

/// The window the panel runs in.
HostWindow createHostWindow() => _StandaloneWindow();

final class _StandaloneWindow implements HostWindow {
  _StandaloneWindow() {
    final uri = Platform.environment['LUCIA_VM_SERVICE_URI'];
    _location = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      path: '/',
      queryParameters: uri == null ? null : {HostParams.uri: uri},
    );
  }

  late Uri _location;

  @override
  Uri get location => _location;

  @override
  String get origin => 'http://127.0.0.1';

  @override
  Stream<WindowMessage> get messages => const Stream.empty();

  @override
  void postToParent(Map<String, Object?> message, String targetOrigin) {}

  @override
  void replaceLocation(Uri uri) => _location = uri;

  @override
  void reload() {}
}
