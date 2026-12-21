// Shared contract: every stack must produce the same canonical output.
//
// Canonical log line:   LEVEL|tag|message      (LEVEL in TRACE..FATAL)
// Canonical event:      name {params}
// Canonical crash:      fatal|error|reason|crumb1 ;; crumb2 ;; crumb3
import 'dart:async';

/// Where the app runs.
enum Env { dev, staging, prod }

/// Breadcrumbs attached to a crash: the last N log lines.
const crumbCount = 3;

final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');

/// The PII redaction hook every stack must apply (emails).
String redact(String text) => text.replaceAll(_email, '<email>');

/// The test sink: collects canonical output. In benchmarks it only counts.
class Out {
  Out({this.counting = false});

  final bool counting;
  int count = 0;
  final lines = <String>[];
  final events = <String>[];
  final crashes = <String>[];

  void line(String level, String tag, String message) {
    if (counting) {
      count++;
      return;
    }
    lines.add('$level|$tag|$message');
  }

  void event(String name, Map<String, Object?> params) =>
      counting ? count++ : events.add('$name $params');

  void crash(bool fatal, Object error, String reason, List<String> crumbs) =>
      counting
      ? count++
      : crashes.add('$fatal|$error|${redact(reason)}|${crumbs.join(' ;; ')}');
}

/// Fixed-size ring of canonical lines (used where the library has none).
class Ring {
  Ring([this.size = crumbCount]);
  final int size;
  final _items = <String>[];
  void add(String line) {
    if (_items.length == size) _items.removeAt(0);
    _items.add(line);
  }

  List<String> get items => List.of(_items);
}

/// An action that has a name (used by event-based stacks).
abstract interface class Named {
  String get name;
}

/// One option under comparison.
abstract class Stack {
  String get name;

  /// Installs logging, analytics, crash routing for [env] into [out].
  /// With [observe] false nothing is installed (benchmark baseline).
  Future<void> setUp(Env env, Out out, {bool observe = true});

  Future<void> add(String item);
  Future<void> checkout();
  void info(String message);
  void debug(String message);
  void warn(String message);

  /// Runs [body] in a zone whose uncaught errors go to the crash sink.
  void guard(void Function() body);

  /// [n] times: add('x') then clear (2n state changes), then settle.
  Future<void> bench(int n);

  Future<void> tearDown();
}

/// Lets queued microtasks and event-loop work finish.
Future<void> settle() async {
  for (var i = 0; i < 3; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
