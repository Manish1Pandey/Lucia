// Row 58 on one UI library: the same bench as profile_bench_test.dart, but
// the lucia_router and go_router apps are the copies in lib/fm/ built on
// package:flutter/material.dart, the library GetX 4.7.3's GetMaterialApp is
// built on. Only the UI-library import differs from the main apps.
//
//   flutter drive --profile -d <device> \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/profile_bench_fm_test.dart --dart-define=ROUNDS=10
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

class _LuciaFm extends Harness {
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

class _GoFm extends Harness {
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
const _n = 24;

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

  Future<Map<String, double>> round(WidgetTester tester, Harness h) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Open list');
    final pushes = <(int, int)>[];
    final pops = <(int, int)>[];
    final pushPop = <(int, int)>[];
    final deep = <(int, int)>[];
    for (var i = 0; i < _warmUp + _n; i++) {
      late Future<Object?> result;
      final a = await step(tester, () => result = h.pushDetail(1));
      final b = await step(tester, () => h.pop('x'));
      expect(await result, 'x');
      if (i >= _warmUp) {
        pushPop.addAll([a, b]);
        pushes.add(a);
        pops.add(b);
      }
    }
    for (var i = 0; i < _warmUp + 2 * _n; i++) {
      final url = i.isEven ? '/list/2?ref=bench' : '/settings/about';
      final s = await step(tester, () => h.openUrl(url));
      if (i >= _warmUp) deep.add(s);
    }
    // Frame timings arrive in batches: wait until all are in.
    final frames = [...pushPop, ...deep].map((s) => s.$2);
    for (var t = 0; t < 50 && !frames.every(_builds.containsKey); t++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    double us(List<(int, int)> steps) {
      var sum = 0;
      for (final (call, frame) in steps) {
        sum += call + (_builds[frame] ?? 0);
      }
      return sum / steps.length;
    }

    // The router call and the frame that shows it, apart.
    double callUs(List<(int, int)> steps) =>
        steps.map((s) => s.$1).reduce((a, b) => a + b) / steps.length;
    double frameUs(List<(int, int)> steps) =>
        steps.map((s) => _builds[s.$2] ?? 0).reduce((a, b) => a + b) /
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
      _LuciaFm(),
      _GoFm(),
      getx.GetXHarness(),
    ];
    final results = {for (final h in routers) h.name: <Map<String, double>>[]};
    // One untimed round of every router first (whoever goes first in a
    // fresh process runs cold), then the start rotates by one each round.
    for (final h in routers) {
      await round(tester, h);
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
        'missingFrames': sorted('missingFrames'),
      };
      // ignore: avoid_print
      print('PROFILE $name ${report[name]}');
    }
    binding.reportData = report;
  });
}
