// The web stand-in for native_connect.dart: no native engine there.
import 'wire_io.dart';

/// Always null: the web has no native engine.
Future<WireBase?>? connectNative(
  Uri url,
  void Function(void Function() abort) onAbort,
  Duration? timeout,
) => null;
