// The `dart` executable for tests that start a Dart process (VM only).
import 'dart:io';

/// Under `flutter test` the running executable is the Flutter tester, which
/// must never be started as `dart`: it would wait forever. Use FLUTTER_ROOT
/// when set, else the Flutter or Dart SDK the running executable lives in.
String dartExecutable() {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null && root.isNotEmpty) return '$root/bin/dart';
  final exe = Platform.resolvedExecutable;
  final cache = exe.indexOf(
    '${Platform.pathSeparator}bin'
    '${Platform.pathSeparator}cache${Platform.pathSeparator}',
  );
  if (cache >= 0) return '${exe.substring(0, cache)}/bin/dart';
  return exe; // a plain Dart SDK: the running executable is dart itself
}
