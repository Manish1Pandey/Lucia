// Counts the widget work each router does per navigation, for all three
// routers in one process, with the same app screens.
//
//   flutter test test/rebuild_count_test.dart --dart-define=REBUILDS=true
//
// Two counts per operation:
//   dirty: elements rebuilt because they were marked dirty
//          (`debugOnRebuildDirtyWidget`);
//   all:   every widget build, including first builds of new elements
//          (`debugProfileBuildsEnabled` + `FlutterTimeline` collection).
// Each is taken for the first frame (the action plus one pump) and for the
// whole navigation (until the transition settles). Prints a table and
// writes results/rebuilds.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'getx_test.dart' as getx;
import 'go_router_test.dart' as go;
import 'lucia_router_test.dart' as lucia;
import 'support/harness.dart';

const _enabled = bool.fromEnvironment('REBUILDS');
const _warmUp = 5;
const _n = 20;

// One frame at 60 fps: the transitions are counted frame by frame.
const _frame = Duration(microseconds: 16667);

typedef _Count = ({
  int dirtyFirst,
  int allFirst,
  int dirtyTotal,
  int allTotal,
  int frames,
});

int _dirty = 0;

/// When set, [_allBuilds] also counts each widget build by name (for the
/// per-widget breakdown of the deep-link animation frames).
Map<String, int>? _names;

int _allBuilds() {
  final timings = FlutterTimeline.debugCollect();
  FlutterTimeline.debugReset();
  // Every widget build is a timeline event named after the widget type;
  // the framework's own phases are excluded.
  const phases = {
    'BUILD',
    'LAYOUT',
    'PAINT',
    'COMPOSITING',
    'FINALIZE TREE',
    'UPDATING COMPOSITING BITS',
    'SEMANTICS',
    'Animate',
    'POST_FRAME',
    'LOCK EVENTS',
  };
  var n = 0;
  for (final t in timings.timedBlocks) {
    if (_isWidgetBuild(t.name, phases)) {
      n++;
      final names = _names;
      if (names != null) names[t.name] = (names[t.name] ?? 0) + 1;
    }
  }
  return n;
}

/// A widget build event is named after the widget type. The rendering
/// layer also writes events of its own into the same timeline: per-pipeline
/// phases such as `LAYOUT (root)` and semantics work such as
/// `Semantics.updateChildren`. Those are not widget builds, so they are not
/// counted. Before
/// 2026-12-19 15:00 IST they were, which added about 7 events to every
/// frame for every router.
bool _isWidgetBuild(String name, Set<String> phases) =>
    !phases.contains(name) &&
    !name.endsWith(' (root)') &&
    !name.startsWith('Semantics.');

Future<_Count> _count(
  WidgetTester tester,
  void Function() action, {
  Map<String, int>? animNames,
}) async {
  _dirty = 0;
  _allBuilds();
  action();
  await tester.pump();
  final dirtyFirst = _dirty;
  final allFirst = _allBuilds();
  final frames = await tester.pumpAndSettle(_frame);
  _names = animNames;
  final rest = _allBuilds();
  _names = null;
  return (
    frames: frames,
    dirtyFirst: dirtyFirst,
    allFirst: allFirst,
    dirtyTotal: _dirty,
    allTotal: allFirst + rest,
  );
}

Map<String, double> _avg(List<_Count> xs) => {
  'dirtyFirst': xs.map((c) => c.dirtyFirst).reduce((a, b) => a + b) / xs.length,
  'allFirst': xs.map((c) => c.allFirst).reduce((a, b) => a + b) / xs.length,
  'dirtyTotal': xs.map((c) => c.dirtyTotal).reduce((a, b) => a + b) / xs.length,
  'allTotal': xs.map((c) => c.allTotal).reduce((a, b) => a + b) / xs.length,
  // Builds per animation frame after the first: compares the transitions
  // whatever their length (lucia_router and go_router use Flutter's 450 ms
  // Android transition, GetX shortens it to 300 ms).
  'allPerAnimFrame':
      xs
          .map((c) => (c.allTotal - c.allFirst) / c.frames)
          .reduce((a, b) => a + b) /
      xs.length,
  'frames': xs.map((c) => c.frames).reduce((a, b) => a + b) / xs.length,
};

Future<Map<String, Map<String, double>>> _measure(
  WidgetTester tester,
  Harness h,
) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
  await launch(tester, h);
  await signIn(tester);
  await tapText(tester, 'Open list');
  final push = <_Count>[];
  final pop = <_Count>[];
  final deep = <_Count>[];
  final deepNames = <String, int>{};
  for (var i = 0; i < _warmUp + _n; i++) {
    late Future<Object?> result;
    final a = await _count(tester, () => result = h.pushDetail(1));
    final b = await _count(tester, () => h.pop('x'));
    expect(await result, 'x');
    if (i >= _warmUp) {
      push.add(a);
      pop.add(b);
    }
  }
  for (var i = 0; i < _warmUp + 2 * _n; i++) {
    final url = i.isEven ? '/list/2?ref=bench' : '/settings/about';
    final c = await _count(
      tester,
      () => h.openUrl(url),
      animNames: i >= _warmUp ? deepNames : null,
    );
    expect(shown(i.isEven ? 'Detail 2' : 'About'), findsOneWidget);
    if (i >= _warmUp) deep.add(c);
  }
  // A deep link inside the tab already shown (a notification that opens
  // another item): no tab switch, so the app's own NavigationBar does not
  // animate, and what runs per frame is the router's page transition.
  final same = <_Count>[];
  for (var i = 0; i < _warmUp + 2 * _n; i++) {
    final id = i.isEven ? 3 : 2;
    final c = await _count(tester, () => h.openUrl('/list/$id?ref=bench'));
    expect(shown('Detail $id'), findsOneWidget);
    if (i >= _warmUp) same.add(c);
  }
  h.tearDown();
  // Per-widget breakdown of the deep-link animation frames: builds of each
  // widget type per animation frame.
  final deepFrames = deep.fold<int>(0, (a, c) => a + c.frames);
  final sorted = deepNames.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  // ignore: avoid_print
  print(
    'DEEPBREAKDOWN ${h.name} frames=$deepFrames '
    '${[for (final e in sorted) '${e.key}=${(e.value / deepFrames).toStringAsFixed(2)}'].join(' ')}',
  );
  return {
    'push': _avg(push),
    'pop': _avg(pop),
    'deepLink': _avg(deep),
    'deepLinkSameTab': _avg(same),
  };
}

void main() {
  testWidgets(
    'rebuild counts per navigation, all routers',
    (tester) async {
      final results = <String, Map<String, Map<String, double>>>{};
      debugOnRebuildDirtyWidget = (e, builtOnce) => _dirty++;
      debugProfileBuildsEnabled = true;
      FlutterTimeline.debugCollectionEnabled = true;
      try {
        for (final h in <Harness>[
          lucia.LuciaHarness(),
          go.GoHarness(),
          getx.GetXHarness(),
        ]) {
          results[h.name] = await _measure(tester, h);
        }
      } finally {
        FlutterTimeline.debugCollectionEnabled = false;
        debugProfileBuildsEnabled = false;
        debugOnRebuildDirtyWidget = null;
      }
      String f(double v) => v.toStringAsFixed(1);
      final out = StringBuffer()
        ..writeln(
          'op              router         dirty-1st  all-1st  dirty-total  all-total'
          '  frames  all/anim-frame',
        );
      for (final op in ['push', 'pop', 'deepLink', 'deepLinkSameTab']) {
        for (final MapEntry(key: name, value: r) in results.entries) {
          final m = r[op]!;
          out.writeln(
            '${op.padRight(16)}${name.padRight(15)}'
            '${f(m['dirtyFirst']!).padLeft(9)}${f(m['allFirst']!).padLeft(9)}'
            '${f(m['dirtyTotal']!).padLeft(13)}${f(m['allTotal']!).padLeft(11)}'
            '${f(m['frames']!).padLeft(8)}${f(m['allPerAnimFrame']!).padLeft(16)}',
          );
        }
      }
      // ignore: avoid_print
      print(out);
      Directory('results').createSync();
      File(
        'results/rebuilds.json',
      ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
    },
    skip: !_enabled,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
