// profile_phases_test.dart on one UI library (the lib/fm/ apps, see
// profile_bench_fm_test.dart), with the router call timed too:
//
//   flutter drive --profile -d <device> \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/profile_phases_fm_test.dart
//
// For each router: 10 warm-up push + pop pairs, then 40 timed pairs. Per
// push and per pop: the call's µs and the framework's timeline blocks of
// the frame that shows it; a second pass adds every widget's build time
// (exclusive) in those frames, largest lucia_router - GetX differences
// first.
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/getx_test.dart' as getx;
import '../test/support/harness.dart';
import 'profile_bench_fm_test.dart' as fm;

const _warmUp = 10;

/// Build durations of frames, by engine frame number.
final _builds = <int, int>{};
const _n = 40;

Future<Map<String, double>> _pairs(
  WidgetTester tester,
  Harness h, {
  required bool widgets,
}) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
  await launch(tester, h);
  await signIn(tester);
  await tapText(tester, 'Open list');
  final totals = <String, double>{};
  void add(String prefix, List<TimedBlock> blocks) {
    if (!widgets) {
      for (final block in blocks) {
        final k = '$prefix ${block.name}';
        totals[k] = (totals[k] ?? 0) + block.duration;
      }
      return;
    }
    // Widget pass: exclusive time (a block minus the blocks nested in it).
    final sorted = [...blocks]
      ..sort((a, b) {
        final c = a.start.compareTo(b.start);
        return c != 0 ? c : b.end.compareTo(a.end);
      });
    final open = <TimedBlock>[];
    final self = <TimedBlock, double>{};
    for (final block in sorted) {
      while (open.isNotEmpty && open.last.end <= block.start) {
        open.removeLast();
      }
      if (open.isNotEmpty) {
        self[open.last] = (self[open.last] ?? 0) - block.duration;
      }
      self[block] = (self[block] ?? 0) + block.duration;
      open.add(block);
    }
    for (final MapEntry(key: block, value: us) in self.entries) {
      final k = '$prefix ${block.name}';
      totals[k] = (totals[k] ?? 0) + us;
    }
  }

  final pushFrames = <int>[];
  try {
    for (var i = 0; i < _warmUp + _n; i++) {
      final timed = i >= _warmUp;
      late Future<Object?> result;
      debugProfileBuildsEnabled = widgets;
      FlutterTimeline.debugReset();
      final w = Stopwatch()..start();
      result = h.pushDetail(1);
      final pushCall = w.elapsedMicroseconds;
      if (timed) {
        SchedulerBinding.instance.addPostFrameCallback(
          (_) =>
              pushFrames.add(PlatformDispatcher.instance.frameData.frameNumber),
        );
      }
      await tester.pump();
      final push = FlutterTimeline.debugCollect().timedBlocks;
      debugProfileBuildsEnabled = false;
      await tester.pumpAndSettle();
      debugProfileBuildsEnabled = widgets;
      FlutterTimeline.debugReset();
      w
        ..reset()
        ..start();
      h.pop('x');
      final popCall = w.elapsedMicroseconds;
      await tester.pump();
      final pop = FlutterTimeline.debugCollect().timedBlocks;
      debugProfileBuildsEnabled = false;
      FlutterTimeline.debugReset();
      await tester.pumpAndSettle();
      await result;
      if (timed) {
        totals['push CALL'] = (totals['push CALL'] ?? 0) + pushCall;
        totals['pop CALL'] = (totals['pop CALL'] ?? 0) + popCall;
        add('push', push);
        add('pop', pop);
      }
    }
  } finally {
    debugProfileBuildsEnabled = false;
  }
  // The engine's build time of the push frames (FrameTiming), to set
  // against the sum of the phases above.
  for (var t = 0; t < 30 && !pushFrames.every(_builds.containsKey); t++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
  final seen = pushFrames.where(_builds.containsKey).toList();
  if (seen.isNotEmpty) {
    totals['push ENGINE buildDuration'] =
        seen.map((f) => _builds[f]!).reduce((a, b) => a + b) / seen.length * _n;
  }
  h.tearDown();
  return {for (final e in totals.entries) e.key: e.value / _n};
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('push and pop phases, flutter/material', (tester) async {
    // PLATFORM=android: Android page transitions on any host (the emulator
    // runs of row 58 use them), for all routers alike. Debug builds only
    // (`flutter test`): Flutter allows the override nowhere else.
    if (kDebugMode && const String.fromEnvironment('PLATFORM') == 'android') {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
    }
    FlutterTimeline.debugCollectionEnabled = true;
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final t in timings) {
        _builds[t.frameNumber] = t.buildDuration.inMicroseconds;
      }
    });
    final routers = <Harness>[
      fm.LuciaFm(),
      fm.GoFm(),
      getx.GetXHarness(),
      fm.LuciaFmNoRestore(),
      fm.LuciaFmNoRestoreNoHeroes(),
    ];
    // --dart-define=ONLY=<name>: that router only (the others print 0).
    const only = String.fromEnvironment('ONLY');
    if (only.isNotEmpty) routers.retainWhere((h) => h.name == only);
    for (final widgets in [false, true]) {
      final results = <String, Map<String, double>>{};
      // Twice, alternating, and keep the second: the first warms up.
      for (var pass = 0; pass < 2; pass++) {
        for (final h in routers) {
          results[h.name] = await _pairs(tester, h, widgets: widgets);
        }
      }
      final names = <String>{for (final r in results.values) ...r.keys};
      // Widgets: the largest differences between lucia_router and GetX
      // first, both ways.
      double key(String n) => widgets
          ? ((results['lucia_router_fm']?[n] ?? 0) - (results['getx']?[n] ?? 0))
                .abs()
          : results['lucia_router_fm']?[n] ?? 0;
      final rows = names.toList()..sort((a, b) => key(b).compareTo(key(a)));
      final shown = widgets ? rows.take(60) : rows;
      if (widgets) {
        for (final op in ['push', 'pop']) {
          String sum(String r) => (results[r] ?? const <String, double>{})
              .entries
              .where((e) => e.key.startsWith('$op ') && e.key != '$op CALL')
              .fold<double>(0, (a, e) => a + e.value)
              .toStringAsFixed(1);
          // ignore: avoid_print
          print(
            'PH $op ALL BLOCKS | ${sum('lucia_router_fm')} | '
            '${sum('go_router_fm')} | ${sum('getx')} | '
            '${sum('lucia_router_fm_norestore')} | '
            '${sum('lucia_router_fm_norestore_noheroes')}',
          );
        }
      }
      final out = StringBuffer(
        widgets ? 'WIDGETS (µs per push or pop, exclusive)\n' : 'PHASES (µs)\n',
      );
      out.writeln(
        'name | lucia_router_fm | go_router_fm | getx | lucia_norestore | '
        'lucia_norestore_noheroes',
      );
      for (final name in shown) {
        String f(String r) => (results[r]?[name] ?? 0).toStringAsFixed(1);
        out.writeln(
          'PH $name | ${f('lucia_router_fm')} | ${f('go_router_fm')} | '
          '${f('getx')} | ${f('lucia_router_fm_norestore')} | '
          '${f('lucia_router_fm_norestore_noheroes')}',
        );
      }
      // ignore: avoid_print
      print(out);
    }
    FlutterTimeline.debugCollectionEnabled = false;
    if (kDebugMode) debugDefaultTargetPlatformOverride = null;
  });
}
