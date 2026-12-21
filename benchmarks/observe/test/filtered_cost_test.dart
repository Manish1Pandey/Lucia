// "Zero cost when filtered": does a filtered-out state-change log still
// format the state? A Probe state counts its toString() calls.
import 'package:bloc/bloc.dart';
import 'package:flutter_lucia/flutter_lucia.dart' as lucia;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart' as lg;
import 'package:logging/logging.dart' as lo;
import 'package:riverpod/riverpod.dart';
import 'package:talker/talker.dart';
import 'package:talker_bloc_logger/talker_bloc_logger.dart';
import 'package:talker_riverpod_logger/talker_riverpod_logger.dart';

int formatted = 0;

class Probe {
  Probe(this.n);
  final int n;
  @override
  String toString() {
    formatted++;
    return 'Probe($n)';
  }
}

class ProbeStore extends lucia.Store<Probe> {
  ProbeStore() : super(Probe(0));
  void bump() => action('bump', () => set(Probe(state.n + 1)));
}

class Bump {}

class ProbeBloc extends Bloc<Bump, Probe> {
  ProbeBloc() : super(Probe(0)) {
    on<Bump>((_, emit) => emit(Probe(state.n + 1)));
  }
}

class ProbeNotifier extends Notifier<Probe> {
  @override
  Probe build() => Probe(0);
  void bump() => state = Probe(state.n + 1);
}

final probeProvider = NotifierProvider<ProbeNotifier, Probe>(ProbeNotifier.new);

/// A filter that rejects everything below warning, like prod.
class WarnOnly extends TalkerFilter {
  @override
  bool filter(TalkerData item) =>
      item.logLevel == LogLevel.warning ||
      item.logLevel == LogLevel.error ||
      item.logLevel == LogLevel.critical;
}

void main() {
  setUp(() => formatted = 0);

  test('lucia: prod logger + crash reporting set', () {
    lucia.Lucia.logger = lucia.Logger(level: lucia.LogLevel.warn);
    lucia.Lucia.crashes = _NullCrashes();
    final s = ProbeStore();
    for (var i = 0; i < 10; i++) {
      s.bump();
    }
    expect(formatted, 0);
    lucia.Lucia.crashes = null;
    s.dispose();
  });

  test('lucia: dev (trace) formats 2 values per change', () {
    lucia.Lucia.logger = lucia.Logger(
      level: lucia.LogLevel.trace,
      sinks: [lucia.MemorySink()],
    );
    final s = ProbeStore()..bump();
    expect(formatted, 2);
    lucia.Lucia.logger = lucia.Logger(level: lucia.LogLevel.off);
    s.dispose();
  });

  test('talker_bloc_logger: formats state even when talker filters it', () async {
    final talker = Talker(
      settings: TalkerSettings(useConsoleLogs: false),
      filter: WarnOnly(),
    );
    Bloc.observer = TalkerBlocObserver(talker: talker);
    final b = ProbeBloc();
    for (var i = 0; i < 10; i++) {
      b.add(Bump());
    }
    await Future<void>.delayed(Duration.zero);
    await b.close();
    expect(talker.history, isEmpty); // filtered out...
    expect(formatted, 20); // ...but BlocStateLog's constructor built the text
  });

  test('talker_riverpod_logger: does not format when filtered', () {
    final talker = Talker(
      settings: TalkerSettings(useConsoleLogs: false),
      filter: WarnOnly(),
    );
    final c = ProviderContainer(
      observers: [TalkerRiverpodObserver(talker: talker)],
    );
    for (var i = 0; i < 10; i++) {
      c.read(probeProvider.notifier).bump();
    }
    expect(formatted, 0);
    c.dispose();
  });

  test('talker: level only via TalkerLogger -> observers still get everything',
      () {
    final seen = <TalkerData>[];
    final talker = Talker(
      settings: TalkerSettings(useConsoleLogs: false),
      logger: TalkerLogger(settings: TalkerLoggerSettings(level: LogLevel.warning)),
      observer: _Seen(seen),
    );
    talker.verbose('detail');
    expect(seen, hasLength(1)); // observer (crash routing) not level-filtered
    expect(talker.history, isEmpty); // history is
  });

  test('logger: lazy message fn not built when filtered; LogEvent still is', () {
    var events = 0;
    void count(lg.LogEvent _) => events++;
    final l = lg.Logger(filter: lg.ProductionFilter(), level: lg.Level.warning);
    lg.Logger.addLogListener(count);
    l.t(() => '${Probe(1)}');
    lg.Logger.removeLogListener(count);
    expect(formatted, 0);
    expect(events, 1); // a LogEvent (with clock.now()) was made and dispatched
  });

  test('logger: default DevelopmentFilter is assert-based', () {
    // In release builds asserts are off, so the default filter logs nothing.
    expect(lg.Logger.defaultFilter(), isA<lg.DevelopmentFilter>());
  });

  test('logging: isLoggable checked before anything is built', () {
    lo.Logger.root.level = lo.Level.WARNING;
    var records = 0;
    final sub = lo.Logger.root.onRecord.listen((_) => records++);
    lo.Logger('x').finest(() => '${Probe(1)}');
    expect((formatted, records), (0, 0));
    sub.cancel();
  });
}

class _NullCrashes extends lucia.CrashReporter {}

class _Seen extends TalkerObserver {
  _Seen(this.seen);
  final List<TalkerData> seen;
  @override
  void onLog(TalkerData log) => seen.add(log);
}
