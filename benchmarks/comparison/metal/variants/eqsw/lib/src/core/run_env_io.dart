import 'dart:io' show Platform;

/// Whether this program is a `flutter test` run (the tool sets FLUTTER_TEST).
final bool isFlutterTestRun = Platform.environment.containsKey('FLUTTER_TEST');
