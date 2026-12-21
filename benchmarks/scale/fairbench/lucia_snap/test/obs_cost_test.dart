// What logging costs per store change.
// - Production (store changes filtered out): the change runs the very same
//   path as in an app with no logging at all.
// - Development (`trace`): each distinct state text is redacted once.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugSetTakesFastPath;

final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');

class Cart extends Store<List<String>> {
  Cart() : super(const []);
  void add(String item) => action('add', () => set([...state, item]));
  void clear() => action('clear', () => set(const []));
}

class Box<T> extends Store<T> {
  Box(super.initial);
  void put(T value) => action('put', () => set(value));
}

class NullCrashes extends CrashReporter {
  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) {}
}

void main() {
  tearDown(() {
    Lucia.resetServices();
    Lucia.logger = Logger(level: LogLevel.off);
  });

  test('production logging set up: a change runs the plain path', () {
    Lucia.logger = Logger(level: LogLevel.off);
    final plain = Cart();
    expect(debugSetTakesFastPath(plain), isTrue, reason: 'nothing set up');

    var redacted = 0, written = 0;
    Lucia.env = LuciaEnv.production;
    Lucia.resetServices();
    Lucia.logger = Logger(
      level: LogLevel.warn,
      sinks: [LogSink.callback((_) => written++)],
    );
    Lucia.redact = (text) {
      redacted++;
      return text;
    };
    Lucia.analytics = Analytics.callback(event: (_, _) {});
    Lucia.crashes = NullCrashes();
    Lucia.breadcrumbs = Breadcrumbs(limit: 3, stateChanges: false);
    final cart = Cart();
    expect(debugSetTakesFastPath(cart), isTrue, reason: 'logging set up');
    for (var i = 0; i < 100; i++) {
      cart
        ..add('x')
        ..clear();
    }
    expect(debugSetTakesFastPath(cart), isTrue);
    expect((redacted, written), (0, 0));
    expect(Lucia.breadcrumbs.length, 0);
    cart.dispose();
    plain.dispose();
  });

  test('trace on leaves the plain path (the change is written)', () {
    Lucia.logger = Logger(level: LogLevel.trace, sinks: [MemorySink()]);
    final cart = Cart();
    expect(debugSetTakesFastPath(cart), isFalse);
    cart.dispose();
  });

  group('trace lines', () {
    late MemorySink sink;
    late int calls;
    String hide(String text) {
      calls++;
      return text.replaceAll(_email, '<email>');
    }

    setUp(() {
      calls = 0;
      sink = MemorySink(limit: 5000);
      Lucia.logger = Logger(level: LogLevel.trace, sinks: [sink]);
      Lucia.redact = hide;
    });

    test('a state text seen again is not redacted again', () {
      final cart = Cart();
      for (var i = 0; i < 1000; i++) {
        cart
          ..add('a@b.co')
          ..clear();
      }
      // `[]` and `[a@b.co]`: two distinct texts.
      expect(calls, 2);
      expect(sink.records.length, 2000);
      expect(sink.records[0].message, 'add: [] -> [<email>]');
      expect(sink.records[1].message, 'clear: [<email>] -> []');
      expect(sink.records.last.message, 'clear: [<email>] -> []');
      cart.dispose();
    });

    test('a new redact function starts afresh', () {
      final cart = Cart()..add('a@b.co');
      final before = calls;
      Lucia.redact = (text) {
        calls++;
        return text.replaceAll(_email, '<hidden>');
      };
      cart
        ..clear()
        ..add('a@b.co');
      expect(calls, greaterThan(before));
      expect(sink.records.last.message, 'add: [] -> [<hidden>]');
      cart.dispose();
    });

    test('many distinct texts (shared table slots) stay correct', () {
      final box = Box<String>('');
      for (var i = 0; i < 500; i++) {
        box.put('user$i@mail.com #$i');
      }
      for (var i = 1; i < 500; i++) {
        expect(
          sink.records[i].message,
          'put: <email> #${i - 1} -> <email> #$i',
        );
      }
      // Again, in another order: every text comes out right.
      for (var i = 499; i >= 0; i--) {
        box.put('user$i@mail.com #$i');
        expect(sink.records.last.message, endsWith('-> <email> #$i'));
      }
      box.dispose();
    });

    test('tags follow the store, generic ones included', () {
      final a = Box<int>(0), b = Box<List<int>>(const []), c = Cart();
      for (var i = 1; i <= 3; i++) {
        a.put(i);
        b.put([i]);
        c.add('$i');
      }
      expect(
        [for (final r in sink.records.take(3)) r.tag],
        ['Box<int>', 'Box<List<int>>', 'Cart'],
      );
      expect(sink.records.last.tag, 'Cart');
      a.dispose();
      b.dispose();
      c.dispose();
    });
  });
}
