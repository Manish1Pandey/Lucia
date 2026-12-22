// FR-31: changing a store from outside it is an analyzer diagnostic;
// a Cell may be set by anyone. Runs the real `dart analyze` on a sample,
// with the lucia_lint plugin (whose `lucia_protected_member` rule enforces
// Lucia's own `@protected`) enabled from this workspace by path.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'dart_exe.dart';

const _sample = '''
import 'package:lucia/lucia.dart';

class CounterStore extends Store<int> {
  CounterStore() : super(0);
  void increment() => set(state + 1); // inside the store: allowed
  Future<void> reload() => restartable(reload, () async => set(0));
}

void outside(CounterStore store, Cell<int> cell, AsyncStore<int> async) {
  store.set(5); // line 10
  store.update((v) => v + 1); // line 11
  store.droppable(outside, () {}); // line 12
  async.load(() => 1); // line 13
  cell.set(1); // line 14: allowed
  cell.update((v) => v + 1); // line 15: allowed
  store.increment(); // line 16: allowed
}
''';

void main() {
  test(
    'FR-31 set/update/tasks/load outside the store are reported; Cell is not',
    () async {
      // One fixed folder, kept between runs: the analyzer caches the
      // lucia_lint plugin per folder, and a fresh folder rebuilds it (minutes).
      // The folder stays (plugin cache); only the sample file is removed
      // afterwards, so `flutter analyze` of the package stays clean.
      final dir = Directory('test/_fr31_sample')..createSync();
      final sample = File('${dir.path}/sample.dart')..writeAsStringSync(_sample);
      addTearDown(() {
        if (sample.existsSync()) sample.deleteSync();
      });
      final lint = Directory('../lucia_lint').absolute.path;
      File('${dir.path}/analysis_options.yaml').writeAsStringSync(
        'include: ../../analysis_options.yaml\n'
        'plugins:\n'
        '  lucia_lint:\n'
        '    path: $lint\n',
      );

      final dart = dartExecutable();
      final result = await Process.run(dart, [
        'analyze',
        '--format=machine',
        '${dir.path}/sample.dart',
      ]);
      final lines =
          '${result.stdout}${result.stderr}'
              .split('\n')
              .where((l) => l.contains('LUCIA_PROTECTED_MEMBER'))
              .map((l) => int.parse(l.split('|')[4]))
              .toList()
            ..sort();
      expect(lines, [10, 11, 12, 13]);
    },
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
