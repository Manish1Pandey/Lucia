import 'package:lucia_lint/main.dart';
import 'package:test/test.dart';

import 'support.dart';

const _head = '''
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
final count = Cell(0);
final bold = Cell(false);
class Looks extends Store<bool> {
  Looks() : super(false);
  Object get style => state ? 1 : 2;
  Object colorFor(int x) => state ? x : 0;
}
final looks = Looks();
Object styleOf(Looks l) => l.state;
''';

String _widget(String body) =>
    '''$_head
class W extends StatelessWidget {
  @override
  Widget build(BuildContext context) => $body;
}
''';

void main() {
  group('lucia_prefer_watch_text', () {
    for (final body in [
      "Watch((context) => Text('\${count.value}'))",
      "Watch((context) { return Text('\${count.value}', maxLines: 1); })",
      "Watch((context) => Text('\${count.value}', style: 1), key: 2)",
      "Watch((context) => Text('n: \${count.state}', key: 3))",
    ]) {
      ruleTest('flags $body', PreferWatchText.new, (t) async {
        final code = _widget(body);
        await t.assertDiagnostics(code, [t.lint(at(code, 'Watch(('), 5)]);
      });
    }

    for (final body in [
      // The builder shows more than text.
      "Watch((context) => Column(children: [Text('\${count.value}')]))",
      // An argument WatchText does not take.
      "Watch((context) => Text('\${count.value}', semanticsIdentifier: 'x'))",
      // A store read outside the string would no longer be followed.
      "Watch((context) => Text('\${count.value}', maxLines: bold.value ? 1 : 2))",
      // The builder's context is used.
      "Watch((context) => Text('\${context.hashCode}'))",
      "Watch((c) => Text('\${count.value}', style: c))",
      // Two keys.
      "Watch((context) => Text('\${count.value}', key: 1), key: 2)",
      // A store getter, method or the store itself would no longer be
      // followed either.
      "Watch((context) => Text('\${count.value}', style: looks.style))",
      "Watch((context) => Text('\${count.value}', style: looks.colorFor(1)))",
      "Watch((context) => Text('\${count.value}', style: styleOf(looks)))",
      // Already WatchText.
      "WatchText(() => '\${count.value}')",
    ]) {
      ruleTest('leaves $body', PreferWatchText.new, (t) async {
        await t.assertNoDiagnostics(_widget(body));
      });
    }

    ruleTest('fix: changes the Watch to WatchText', PreferWatchText.new, (
      t,
    ) async {
      final code = _widget(
        "Watch((context) => Text('\${count.value}', maxLines: 1), key: 2)",
      );
      await t.assertDiagnostics(code, [t.lint(at(code, 'Watch(('), 5)]);
      final fixed = await t.applyFix(
        PreferWatchText.code,
        UseWatchText.new,
        code,
      );
      expect(
        fixed,
        contains("=> WatchText(() => '\${count.value}', key: 2, maxLines: 1);"),
      );
    });
  });

  ruleTest('fix: keeps the import prefix', PreferWatchText.new, (t) async {
    const code = '''
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart' as fl;
final count = fl.Cell(0);
class W extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      fl.Watch((context) => Text('\${count.value}'));
}
''';
    await t.assertDiagnostics(code, [t.lint(at(code, 'fl.Watch(('), 8)]);
    final fixed = await t.applyFix(
      PreferWatchText.code,
      UseWatchText.new,
      code,
    );
    expect(fixed, contains("fl.WatchText(() => '\${count.value}');"));
  });

  ruleTest(
    'fix: in a part file, keeps the prefix of the library\'s import',
    PreferWatchText.new,
    (t) async {
      t.newFile('${t.testPackageRootPath}/lib/w.dart', '''
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart' as fl;
part 'w_part.dart';
''');
      t.fileInPackage = 'lib/w_part.dart';
      const code = '''
part of 'w.dart';
final count = fl.Cell(0);
class W extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      fl.Watch((context) => Text('\${count.value}'));
}
''';
      await t.assertDiagnostics(code, [t.lint(at(code, 'fl.Watch(('), 8)]);
      final fixed = await t.applyFix(
        PreferWatchText.code,
        UseWatchText.new,
        code,
      );
      expect(fixed, contains("fl.WatchText(() => '\${count.value}');"));
    },
  );

  ruleTest(
    'fix: imports WatchText from lucia_prime when only it is a dependency',
    PreferWatchText.new,
    (t) async {
      t.newPubspecYamlFile(
        t.testPackageRootPath,
        'name: test\n'
        'dependencies: {flutter: {sdk: flutter}, lucia_prime: any}\n',
      );
      const code = '''
import 'package:flutter/widgets.dart';
import 'package:lucia_prime/lucia_prime.dart' show Cell, Watch;
final count = Cell(0);
class W extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      Watch((context) => Text('\${count.value}'));
}
''';
      await t.assertDiagnostics(code, [t.lint(at(code, 'Watch(('), 5)]);
      final fixed = await t.applyFix(
        PreferWatchText.code,
        UseWatchText.new,
        code,
      );
      expect(fixed, contains("WatchText(() => '\${count.value}');"));
      expect(fixed, isNot(contains('package:flutter_lucia/')));
    },
  );
}
