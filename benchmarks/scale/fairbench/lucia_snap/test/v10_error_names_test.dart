// FR-03 for errors: with changes not reported (the default under
// `flutter test`, and any level above trace without an observer), an error
// that a Mutation, a load or a task reports after an `await` is still named
// after the store method that started it, never after a frame of the zone
// machinery (`StackZoneSpecification._registerCallback`) or `<unknown>`.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
// ignore: implementation_imports
import 'package:lucia/src/core.dart' show debugCallerName;

class Checkout extends Store<int> {
  Checkout() : super(0);

  final payment = Mutation<void>();

  Future<void> pay() => payment.run(() async {
    await Future<void>.delayed(Duration.zero);
    throw StateError('declined');
  });

  Future<void> refresh() => restartable(refresh, () async {
    await Future<void>.delayed(Duration.zero);
    throw StateError('offline');
  });

  Future<void> search(String q) =>
      debounced(search, const Duration(milliseconds: 1), () async {
        await Future<void>.delayed(Duration.zero);
        throw StateError('no $q');
      });
}

class Quote extends AsyncStore<String> {
  Future<void> fetch() => load(() async {
    await Future<void>.delayed(Duration.zero);
    throw StateError('down');
  });
}

void main() {
  late MemorySink sink;

  setUp(() {
    sink = MemorySink();
    // Debug level, no observer, no transition log: changes not reported.
    Lucia.logger = Logger(level: LogLevel.debug, sinks: [sink]);
  });
  tearDown(Lucia.resetServices);

  List<String> errors() => [
    for (final r in sink.records)
      if (r.level == LogLevel.error) '${r.tag} ${r.message}',
  ];

  test('Mutation.run error after an await names the method', () async {
    await Checkout().pay();
    expect(errors(), ['Mutation<void> pay failed']);
  });

  test('AsyncStore.load error after an await names the method', () async {
    await Quote().fetch();
    expect(errors(), ['Quote fetch failed']);
  });

  test('task error after an await names the method', () async {
    await expectLater(Checkout().refresh(), throwsStateError);
    expect(errors(), ['Checkout refresh failed']);
  });

  test('debounced error names the method that was called', () async {
    await expectLater(Checkout().search('tea'), throwsStateError);
    expect(errors(), ['Checkout search failed']);
  });

  test('stack_trace zone frames on the VM are skipped', () {
    const trace = '''
#0      _callerName (package:lucia/src/core/naming.dart:237:5)
#1      _StoreCore._execute (package:lucia/src/core/store.dart:576:7)
#2      StackZoneSpecification._registerCallback.<anonymous closure> (package:stack_trace/src/stack_zone_specification.dart:114:42)
#3      _rootRun (dart:async/zone.dart:1525:13)
''';
    expect(debugCallerName(trace), isNull);
  });
}
