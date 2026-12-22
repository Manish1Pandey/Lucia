// Row 58 on one UI library: the same bench as profile_bench_test.dart, but
// the lucia_router and go_router apps are the copies in lib/fm/ built on
// package:flutter/material.dart, the library GetX 4.7.3's GetMaterialApp is
// built on. Only the UI-library import differs from the main apps.
//
//   flutter drive --profile -d <device> \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/profile_bench_fm_test.dart --dart-define=ROUNDS=10
//
// Reference lines, each beside the default lucia_router line:
// --dart-define=NORESTORE=true adds Lucia with the app's restoration off
// (the GetX app has none); --dart-define=NOHEROES=true adds Lucia with
// restoration off and Tabs(heroes: false) (the GetX app's nested
// navigators have no HeroController), the like-for-like line.
//
// Per round and router: 10 warm-up push + pop pairs, then N timed pairs
// (--dart-define=N=, default 24), then 10 warm-up and DEEP_N timed deep
// links (--dart-define=DEEP_N=, default 48). Every router runs the same
// steps; the start rotates each round after one untimed round of each.
//
// Per round it reports the mean of the timed steps (pushPopUs, deepLinkUs,
// as before) and, the same steps again, their median (pushPopMedUs,
// deepLinkMedUs): one garbage collection or emulator stall in one step
// moves a 24-step mean by several percent but not the median. At the end
// it prints, per router, the sorted per-round values of both, and for each
// pair of routers the per-round ratio of the two routers' values from the
// same round (PAIRED), since round-to-round speed changes of the emulator
// hit both alike.
//
// --dart-define=PASSES=<k> (with BLOCKS=<b>, default 6): instead of rounds,
// k passes, each running every router back to back in a rotated order:
// launch, PASS_WARM untimed (default 3) and PASS_N timed (default 12)
// push + pop pairs, no deep links. Each pass prints
// "r<block> PASS <pass> <router> <median push + pop µs>" for
// benchmarks/comparison/tool/pass_paired_summary.py: one pass is one pair,
// so an emulator slow spell, which lasts longer than a pass, hits every
// router alike. The passes are split into b blocks (the summary's rounds).
import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:integration_test/integration_test.dart';

import '../test/getx_test.dart' as getx;

import 'package:go_router/go_router.dart';
import 'package:lucia_router_comparison/fm/go_app_fm.dart' as goapp;
import 'package:lucia_router_comparison/fm/lucia_app_fm.dart' as luapp;

import '../test/support/harness.dart';

class LuciaFm extends Harness {
  @override
  String get name => 'lucia_router_fm';
  @override
  Widget createApp() => luapp.createApp();
  @override
  void openUrl(String url) => luapp.nav.goUrl(url);
  @override
  Future<Object?> pushDetail(int id) =>
      luapp.nav.push<String>(luapp.detail(id));
  @override
  void pop(Object? result) => luapp.nav.back(result);
  @override
  String get location => luapp.nav.location;
  @override
  int selectedTab(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
  @override
  void tearDown() {
    luapp.nav.dispose();
    luapp.auth.signOut();
  }
}

/// [LuciaFm] with the app's restoration off (the GetX app has none): a
/// reference line only, with --dart-define=NORESTORE=true.
class LuciaFmNoRestore extends LuciaFm {
  @override
  String get name => 'lucia_router_fm_norestore';
  @override
  Widget createApp() {
    final app = super.createApp() as MaterialApp;
    return MaterialApp.router(routerConfig: app.routerConfig);
  }
}

/// [LuciaFmNoRestore] with `Tabs(heroes: false)` too: no hero controller on
/// the tabs' navigators, like the GetX app's nested navigators, which have
/// none. Row 58's like-for-like reference line, with
/// --dart-define=NOHEROES=true.
class LuciaFmNoRestoreNoHeroes extends LuciaFm {
  @override
  String get name => 'lucia_router_fm_norestore_noheroes';
  @override
  Widget createApp() {
    final app = luapp.createApp(heroes: false) as MaterialApp;
    return MaterialApp.router(routerConfig: app.routerConfig);
  }
}

class GoFm extends Harness {
  @override
  String get name => 'go_router_fm';
  @override
  Widget createApp() {
    GoRouter.optionURLReflectsImperativeAPIs = false;
    return goapp.createApp();
  }

  @override
  void openUrl(String url) => goapp.router.go(url);
  @override
  Future<Object?> pushDetail(int id) =>
      goapp.router.push<String>(goapp.detailPath(id));
  @override
  void pop(Object? result) => goapp.router.pop(result);
  @override
  String get location => goapp.router.state.uri.toString();
  @override
  int selectedTab(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
  @override
  void tearDown() {
    goapp.router.dispose();
    goapp.signedIn.value = false;
  }
}

const _rounds = int.fromEnvironment('ROUNDS', defaultValue: 3);
const _warmUp = 10;
const _n = int.fromEnvironment('N', defaultValue: 24);
const _deepN = int.fromEnvironment('DEEP_N', defaultValue: 48);
const _passes = int.fromEnvironment('PASSES');
const _blocks = int.fromEnvironment('BLOCKS', defaultValue: 6);
const _passWarm = int.fromEnvironment('PASS_WARM', defaultValue: 3);
const _passN = int.fromEnvironment('PASS_N', defaultValue: 12);

/// Build durations of frames, by engine frame number.
final _builds = <int, int>{};

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Runs [action], waits for the frame that shows it and returns the
  /// call's µs and that frame's number.
  Future<(int, int)> step(WidgetTester tester, void Function() action) async {
    var frame = -1;
    final watch = Stopwatch()..start();
    action();
    final call = watch.elapsedMicroseconds;
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => frame = PlatformDispatcher.instance.frameData.frameNumber,
    );
    SchedulerBinding.instance.scheduleFrame();
    await tester.pump();
    await tester.pumpAndSettle();
    return (call, frame);
  }

  Future<Map<String, double>> round(
    WidgetTester tester,
    Harness h, {
    int warmUp = _warmUp,
    int n = _n,
    int deepN = _deepN,
  }) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Open list');
    final pushes = <(int, int)>[];
    final pops = <(int, int)>[];
    final pushPop = <(int, int)>[];
    final deep = <(int, int)>[];
    for (var i = 0; i < warmUp + n; i++) {
      late Future<Object?> result;
      final a = await step(tester, () => result = h.pushDetail(1));
      final b = await step(tester, () => h.pop('x'));
      expect(await result, 'x');
      if (i >= warmUp) {
        pushPop.addAll([a, b]);
        pushes.add(a);
        pops.add(b);
      }
    }
    for (var i = 0; i < (deepN == 0 ? 0 : warmUp + deepN); i++) {
      final url = i.isEven ? '/list/2?ref=bench' : '/settings/about';
      final s = await step(tester, () => h.openUrl(url));
      if (i >= warmUp) deep.add(s);
    }
    // Frame timings arrive in batches: wait until all are in.
    final frames = [...pushPop, ...deep].map((s) => s.$2);
    for (var t = 0; t < 50 && !frames.every(_builds.containsKey); t++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    int stepUs((int, int) s) => s.$1 + (_builds[s.$2] ?? 0);
    double median(List<int> values) {
      if (values.isEmpty) return 0;
      final v = [...values]..sort();
      final m = v.length ~/ 2;
      return v.length.isOdd ? v[m].toDouble() : (v[m - 1] + v[m]) / 2;
    }

    // Each timed pair: its push step plus its pop step.
    final pairUs = [
      for (var i = 0; i < pushes.length; i++)
        stepUs(pushes[i]) + stepUs(pops[i]),
    ];

    double us(List<(int, int)> steps) {
      if (steps.isEmpty) return 0;
      var sum = 0;
      for (final (call, frame) in steps) {
        sum += call + (_builds[frame] ?? 0);
      }
      return sum / steps.length;
    }

    // The router call and the frame that shows it, apart.
    double callUs(List<(int, int)> steps) => steps.isEmpty
        ? 0
        : steps.map((s) => s.$1).reduce((a, b) => a + b) / steps.length;
    double frameUs(List<(int, int)> steps) => steps.isEmpty
        ? 0
        : steps.map((s) => _builds[s.$2] ?? 0).reduce((a, b) => a + b) /
              steps.length;

    h.tearDown();
    return {
      'pushCall': callUs(pushes),
      'pushFrame': frameUs(pushes),
      'popCall': callUs(pops),
      'popFrame': frameUs(pops),
      'deepCall': callUs(deep),
      'deepFrame': frameUs(deep),
      // Two steps per push + pop pair.
      'pushPopUs': 2 * us(pushPop),
      'deepLinkUs': us(deep),
      'pushPopMedUs': median(pairUs),
      'deepLinkMedUs': median(deep.map(stepUs).toList()),
      'missingFrames': frames
          .where((f) => !_builds.containsKey(f))
          .length
          .toDouble(),
    };
  }

  testWidgets('profile bench', (tester) async {
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final t in timings) {
        _builds[t.frameNumber] = t.buildDuration.inMicroseconds;
      }
    });
    final routers = <Harness>[
      LuciaFm(),
      GoFm(),
      getx.GetXHarness(),
      // Reference lines, beside the default Lucia line.
      if (const bool.fromEnvironment('NORESTORE')) LuciaFmNoRestore(),
      if (const bool.fromEnvironment('NOHEROES')) LuciaFmNoRestoreNoHeroes(),
    ];
    final results = {for (final h in routers) h.name: <Map<String, double>>[]};
    // One untimed round of every router first (whoever goes first in a
    // fresh process runs cold), then the start rotates by one each round.
    for (final h in routers) {
      await round(tester, h);
    }
    if (_passes > 0) {
      final perBlock = (_passes + _blocks - 1) ~/ _blocks;
      for (var k = 0; k < _passes; k++) {
        for (var j = 0; j < routers.length; j++) {
          final h = routers[(j + k) % routers.length];
          final result =
              await round(tester, h, warmUp: _passWarm, n: _passN, deepN: 0);
          // A pass with a frame timing that never arrived is not printed.
          if (result['missingFrames']! > 0) continue;
          // ignore: avoid_print
          print('r${k ~/ perBlock} PASS $k ${h.name} '
              '${result['pushPopMedUs']!.toStringAsFixed(1)}');
        }
      }
      return;
    }
    for (var r = 0; r < _rounds; r++) {
      for (var k = 0; k < routers.length; k++) {
        final h = routers[(k + r) % routers.length];
        final result = await round(tester, h);
        results[h.name]!.add(result);
        // ignore: avoid_print
        print('PROFILE round ${r + 1} ${h.name} $result');
      }
    }
    final report = <String, Object>{};
    for (final MapEntry(key: name, value: runs) in results.entries) {
      List<int> sorted(String key) =>
          runs.map((m) => m[key]!.round()).toList()..sort();
      report[name] = {
        'pushPopUs': sorted('pushPopUs'),
        'deepLinkUs': sorted('deepLinkUs'),
        'pushPopMedUs': sorted('pushPopMedUs'),
        'deepLinkMedUs': sorted('deepLinkMedUs'),
        'missingFrames': sorted('missingFrames'),
      };
      // ignore: avoid_print
      print('PROFILE $name ${report[name]}');
    }
    // Same-round ratios, a / b, sorted: below 1.000 in every round means a
    // was faster than b in every round.
    final names = results.keys.toList();
    for (var i = 0; i < names.length; i++) {
      for (var j = i + 1; j < names.length; j++) {
        final a = results[names[i]]!;
        final b = results[names[j]]!;
        for (final key in [
          'pushPopUs',
          'pushPopMedUs',
          'deepLinkUs',
          'deepLinkMedUs',
        ]) {
          final ratios = [
            for (var r = 0; r < a.length; r++)
              (a[r][key]! / b[r][key]!).toStringAsFixed(3),
          ]..sort();
          // ignore: avoid_print
          print('PROFILE PAIRED ${names[i]}/${names[j]} $key $ratios');
        }
      }
    }
    binding.reportData = report;
  });
}
