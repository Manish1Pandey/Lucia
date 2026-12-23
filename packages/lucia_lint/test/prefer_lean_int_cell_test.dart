import 'package:lucia_lint/main.dart';
import 'package:test/test.dart';

import 'support.dart';

const _head = '''
import 'package:lucia/lucia.dart';
''';

void main() {
  group('lucia_prefer_lean_int_cell', () {
    for (final code in [
      // Local, every lean member.
      '''${_head}void f() {
  final count = Cell(0);
  count.value++;
  count.set(2);
  count.update((v) => v + 1);
  print(count.state + count.peek + count.select((v) => v));
  count.dispose();
}
''',
      // Private top-level, explicit type argument.
      '''${_head}final _count = Cell<int>(1);
void f() => _count.value = _count.value + 1;
''',
      // Private field, read through this and another instance.
      '''${_head}class C {
  final _n = Cell(0);
  void a(C other) => this._n.value = other._n.value;
}
''',
    ]) {
      ruleTest('flags ${code.split('\n')[1]}', PreferLeanIntCell.new, (
        t,
      ) async {
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'Cell'), 4 + (code.contains('Cell<int>') ? 5 : 0)),
        ]);
      });
    }

    for (final code in [
      // Public top-level: other libraries may use it as a Cell.
      '${_head}final count = Cell(0);\n',
      // Not an int.
      '${_head}void f() { final c = Cell(0.5); c.value; }\n',
      '${_head}void f() { final c = Cell<num>(0); c.value; }\n',
      // A label or equals: store features.
      "${_head}void f() { final c = Cell(0, label: 'n'); c.value; }\n",
      // A written type.
      '${_head}void f() { final Cell<int> c = Cell(0); c.value; }\n',
      // Not final.
      '${_head}void f() { var c = Cell(0); c.value; }\n',
      // Passed on as a whole.
      '${_head}void g(Object o) {}\nvoid f() { final c = Cell(0); g(c); }\n',
      // Returned.
      '${_head}Object f() { final c = Cell(0); return c; }\n',
      // A member LeanIntCell lacks.
      "${_head}void f() { final c = Cell(0); c.action('a', () {}); }\n",
      // Interpolated as a whole.
      "${_head}void f() { final c = Cell(0); print('\$c'); }\n",
    ]) {
      ruleTest(
        'leaves ${code.split('\n').skip(1).join(' ')}',
        PreferLeanIntCell.new,
        (t) async {
          await t.assertNoDiagnostics(code);
        },
      );
    }

    ruleTest('leaves a test file', PreferLeanIntCell.new, (t) async {
      t.fileInPackage = 'test/a_test.dart';
      await t.assertNoDiagnostics(
        '${_head}void f() { final c = Cell(0); c.value; }\n',
      );
    });

    ruleTest('fix: changes the Cell to LeanIntCell', PreferLeanIntCell.new, (
      t,
    ) async {
      const code = '''${_head}final _count = Cell<int>(1);
void f() => _count.value++;
''';
      await t.assertDiagnostics(code, [t.lint(at(code, 'Cell'), 9)]);
      final fixed = await t.applyFix(
        PreferLeanIntCell.code,
        UseLeanIntCell.new,
        code,
      );
      expect(fixed, contains('final _count = LeanIntCell(1);'));
    });

    ruleTest('fix: keeps an import prefix', PreferLeanIntCell.new, (t) async {
      const code = '''import 'package:lucia/lucia.dart' as l;
void f() { final c = l.Cell(0); c.value; }
''';
      await t.assertDiagnostics(code, [t.lint(at(code, 'l.Cell'), 6)]);
      final fixed = await t.applyFix(
        PreferLeanIntCell.code,
        UseLeanIntCell.new,
        code,
      );
      expect(fixed, contains('final c = l.LeanIntCell(0);'));
    });

    ruleTest('leaves an import that hides LeanIntCell', PreferLeanIntCell.new, (
      t,
    ) async {
      await t.assertNoDiagnostics(
        '''import 'package:lucia/lucia.dart' show Cell;
void f() { final c = Cell(0); c.value; }
''',
      );
    });
  });
}
