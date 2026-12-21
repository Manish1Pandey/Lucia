// Flowboard soak: loops through every screen for SOAK_MINUTES (default 60) against a real server,
// printing one SOAK line per minute (RSS, frames, slow frames, worst frame, loops, errors).
// Run in profile mode so frame times mean something:
//   flutter drive --profile -d <device> --driver=test_driver/soak_driver.dart \
//     --target=integration_test/soak_test.dart --dart-define=FLOWBOARD_API=http://10.0.2.2:8099 \
//     --dart-define=SOAK_MINUTES=60
// Each loop: create a task, open it, add and tick a step, back, search it, open it from the result,
// delete it (data stays bounded), focus start/pause/reset, insights refresh, profile rename, board.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:flowboard/main.dart' as entry;
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const _minutes = int.fromEnvironment('SOAK_MINUTES', defaultValue: 60);
// TestTextInput keeps every platform message it sees in `log` and never clears it: the soak
// clears it each loop so the harness does not grow (set false to measure that growth).
const _clearLog = bool.fromEnvironment('SOAK_CLEAR_LOG', defaultValue: true);

Finder k(String key) => find.byKey(Key(key));

Future<void> step(WidgetTester t, [Duration d = const Duration(milliseconds: 50)]) async {
  await t.runAsync(() => Future<void>.delayed(d));
  await t.pump();
}

/// The texts on screen, for failure messages.
String screenTexts() => find
    .byType(Text)
    .evaluate()
    .map((e) => (e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText() ?? '')
    .where((s) => s.isNotEmpty)
    .take(40)
    .join(' | ');

Future<void> waitFor(WidgetTester t, Finder f, {Duration limit = const Duration(seconds: 30)}) async {
  final end = DateTime.now().add(limit);
  while (f.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) fail('not shown within $limit: $f; on screen: ${screenTexts()}');
    await step(t);
  }
  await step(t, const Duration(milliseconds: 300));
}

Future<void> waitGone(WidgetTester t, Finder f, {Duration limit = const Duration(seconds: 30)}) async {
  final end = DateTime.now().add(limit);
  while (f.evaluate().isNotEmpty) {
    if (DateTime.now().isAfter(end)) fail('still shown after $limit: $f');
    await step(t);
  }
  await step(t, const Duration(milliseconds: 200));
}

Future<void> tap(WidgetTester t, Finder f, {Finder? then}) async {
  await t.ensureVisible(f);
  await t.pump();
  // A route still animating in or out (sign-in -> board, a sheet closing) can cover the
  // target for a few frames: wait until a tap at its centre would reach it.
  await waitFor(t, f.hitTestable());
  await t.tap(f);
  await step(t, const Duration(milliseconds: 100));
  if (then != null) await waitFor(t, then);
}

/// Resident set size of this process in KB (Linux/Android /proc; else ProcessInfo).
int rssKb() {
  try {
    final line = File('/proc/self/status').readAsLinesSync().firstWhere((l) => l.startsWith('VmRSS:'));
    return int.parse(line.split(RegExp(r'\s+'))[1]);
  } on Object {
    return ProcessInfo.currentRss ~/ 1024;
  }
}

class FrameStats {
  int frames = 0, slow = 0, verySlow = 0;
  int worstUs = 0;
  void add(List<FrameTiming> timings) {
    for (final f in timings) {
      final us = f.totalSpan.inMicroseconds;
      frames++;
      if (us > 16667) slow++;
      if (us > 33333) verySlow++;
      if (us > worstUs) worstUs = us;
    }
  }

  void reset() => frames = slow = verySlow = worstUs = 0;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  // `flutter test` on the host installs HttpOverrides that keep real HTTP away; the app needs
  // its real server (no-op on a device).
  HttpOverrides.global = null;

  testWidgets('flowboard soak: every screen for $_minutes min', (t) async {
    // The integration binding leaves the real IME in charge (registerTestTextInput is false),
    // so enterText would type nothing; route text input through the test channel instead.
    t.testTextInput.register();
    HttpOverrides.global = null;
    final minute = FrameStats(), total = FrameStats();
    SchedulerBinding.instance.addTimingsCallback((timings) {
      minute.add(timings);
      total.add(timings);
    });
    var errors = 0;
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      errors++;
      print('SOAK_ERROR ${details.exceptionAsString()}');
      previous?.call(details);
    };

    final app = await entry.start();
    if (app.session.state != null) await app.session.signOut();
    await t.pumpWidget(app.widget());
    await step(t, const Duration(milliseconds: 600));

    await waitFor(t, find.text('Welcome back'));
    await tap(t, k('switch-mode'), then: find.text('Create your account'));
    await t.enterText(k('name'), 'Soak');
    await t.enterText(k('email'), 'soak-${DateTime.now().microsecondsSinceEpoch}@example.com');
    await t.enterText(k('password'), 'password1');
    await tap(t, k('submit'), then: k('new-task'));

    final start = DateTime.now();
    final rss0 = rssKb();
    var nextReport = start.add(const Duration(minutes: 1));
    var loops = 0, minuteNo = 0, rssMax = rss0;
    // VM heap (Dart heap used, per-class growth) is logged by the driver (test_driver/soak_driver.dart).
    print('SOAK_START rss_kb=$rss0 minutes=$_minutes clear_log=$_clearLog');
    while (DateTime.now().difference(start).inMinutes < _minutes) {
      final title = 'Soak $loops';
      // Create.
      await tap(t, k('new-task'), then: k('new-title'));
      await t.enterText(k('new-title'), title);
      await t.enterText(k('new-notes'), 'soak loop $loops');
      await tap(t, k('create'));
      await waitGone(t, k('new-title'));
      await waitFor(t, find.text(title));
      // Open, add a step, tick it, back.
      await tap(t, find.text(title).first, then: k('title-field'));
      await t.enterText(k('item-field'), 'step $loops');
      await tap(t, k('add-item'), then: k('item-step $loops'));
      await tap(t, k('item-step $loops'));
      await waitFor(t, find.text('1/1'));
      await tap(t, k('back'), then: k('new-task'));
      // Search, open from the result, delete.
      await tap(t, k('open-search'), then: k('search-field'));
      await t.enterText(k('search-field'), title);
      final result = find.byWidgetPredicate((w) => w.key is Key && '${w.key}'.contains("'result-"));
      await waitFor(t, find.descendant(of: result, matching: find.text(title)));
      await tap(t, find.descendant(of: result, matching: find.text(title)).first, then: k('title-field'));
      await tap(t, k('delete-task'), then: k('confirm-delete'));
      await tap(t, k('confirm-delete'));
      await waitFor(t, k('new-task'));
      await waitGone(t, find.text(title));
      await waitGone(t, find.byType(SnackBar)); // 'Task deleted' floats over the tab bar
      // Focus.
      await tap(t, k('tab-focus'), then: k('focus-toggle'));
      await tap(t, k('focus-toggle'));
      await step(t, const Duration(milliseconds: 1200));
      await tap(t, k('focus-toggle'));
      if (k('focus-reset').evaluate().isNotEmpty) await tap(t, k('focus-reset'));
      // Insights.
      await tap(t, k('tab-insights'), then: k('insights-refresh'));
      await tap(t, k('insights-refresh'));
      await step(t, const Duration(milliseconds: 600));
      // Profile: rename.
      await tap(t, k('tab-profile'), then: k('rename-field'));
      await t.enterText(k('rename-field'), 'Soak $loops');
      await tap(t, k('rename'), then: find.text('Name saved'));
      await waitGone(t, find.byType(SnackBar));
      await tap(t, k('tab-board'), then: k('new-task'));
      loops++;
      final textLog = t.testTextInput.log.length;
      if (_clearLog) t.testTextInput.log.clear();

      if (DateTime.now().isAfter(nextReport)) {
        minuteNo++;
        final rss = rssKb();
        if (rss > rssMax) rssMax = rss;
        print('SOAK min=$minuteNo loops=$loops rss_kb=$rss frames=${minute.frames} slow16=${minute.slow} '
            'slow33=${minute.verySlow} worst_ms=${(minute.worstUs / 1000).toStringAsFixed(1)} errors=$errors '
            'text_log=$textLog');
        minute.reset();
        nextReport = nextReport.add(const Duration(minutes: 1));
      }
    }
    final rss1 = rssKb();
    print('SOAK_END minutes=${DateTime.now().difference(start).inMinutes} loops=$loops rss_start_kb=$rss0 '
        'rss_end_kb=$rss1 rss_max_kb=$rssMax frames=${total.frames} slow16=${total.slow} slow33=${total.verySlow} '
        'worst_ms=${(total.worstUs / 1000).toStringAsFixed(1)} errors=$errors');
    FlutterError.onError = previous;
    expect(errors, 0, reason: 'FlutterErrors during the soak');
  }, timeout: const Timeout(Duration(minutes: _minutes + 30)));
}
