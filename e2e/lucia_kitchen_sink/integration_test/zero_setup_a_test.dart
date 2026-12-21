// "Saving needs no setup", part A, on a device: no `Lucia.storage` line.
// Saves a Persist store and a PersistedCell; zero_setup_b_test.dart, run
// next as a new process of the same app, checks they came back.
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_paths/lucia_paths.dart';

import '../test/zero_setup.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('A: the default storage opens by itself, saves to the app data folder', (t) async {
    // The first frame reads the store, as an app's first screen would.
    final timings = <FrameTiming>[];
    void onTimings(List<FrameTiming> f) => timings.addAll(f);
    SchedulerBinding.instance.addTimingsCallback(onTimings);
    firstRead();
    expect(Lucia.storage, isA<FileStorage>(), reason: 'Lucia opened its default storage');
    final before = visits.peek;
    await t.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Watch((_) => Text('visits ${visits.state} note ${note.value}', key: const ValueKey('v'))),
    ));
    visits.set(before + 1);
    note.value = 'run-a-${before + 1}';
    await t.pump();
    expect(find.text('visits ${before + 1} note run-a-${before + 1}'), findsOneWidget);
    // The write is in the background: wait, then look at the file.
    await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    final dir = (await t.runAsync(appDataDirectory))!;
    final file = File('${dir.path}/lucia_state.json');
    expect(file.existsSync(), isTrue, reason: 'lucia_state.json in ${dir.path}');
    final text = file.readAsStringSync();
    expect(text, contains('zero.visits'));
    expect(text, contains('run-a-${before + 1}'));
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        expect(dir.path, endsWith('/files'));
      case TargetPlatform.iOS:
        expect(dir.path, endsWith('/Library/Application Support'));
      case TargetPlatform.macOS:
        expect(dir.path, contains('/Library/'));
      default:
    }
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    SchedulerBinding.instance.removeTimingsCallback(onTimings);
    final firstBuildMs = timings.isEmpty ? -1 : timings.first.buildDuration.inMicroseconds / 1000;
    final report = {
      'platform': defaultTargetPlatform.name,
      'first_read_ms': firstReadMicros / 1000,
      'first_frame_build_ms': firstBuildMs,
      'file': file.path,
      'visits': before + 1,
    };
    binding.reportData = report;
    debugPrint('ZERO_SETUP $report');
  });
}
