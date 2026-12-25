import 'package:lucia_lint/main.dart';
import 'package:test/test.dart';

import 'support.dart';

const _head = '''
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
class Counter extends Store<int> {
  Counter() : super(0);
  int get doubled => state * 2;
  final Cell<int> hits = Cell(0);
  void inc() => set(state + 1);
}
''';

void main() {
  group('lucia_read_outside_watch', () {
    const source = '''$_head
class Bad extends StatelessWidget {
  Bad(this.count, this.counter);
  final Cell<int> count;
  final Counter counter;
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Text('\${count.value}'),
      Text('\${counter.state}'),
      Text('\${context.of<Counter>().doubled}'),
      Text('\${counter.select((s) => s + 1)}'),
    ]);
  }
}
''';

    ruleTest('flags reads in build, outside Watch', ReadOutsideWatch.new, (
      t,
    ) async {
      await t.assertDiagnostics(source, [
        t.lint(at(source, 'count.value'), 'count.value'.length),
        t.lint(at(source, 'counter.state'), 'counter.state'.length),
        t.lint(
          at(source, 'context.of<Counter>().doubled'),
          'context.of<Counter>().doubled'.length,
        ),
        t.lint(
          at(source, 'counter.select((s) => s + 1)'),
          'counter.select((s) => s + 1)'.length,
        ),
      ]);
    });

    ruleTest(
      'flags reads in a State build and in a Builder',
      ReadOutsideWatch.new,
      (t) async {
        final code = '''$_head
class W extends StatefulWidget { const W(); }
class _S extends State<W> {
  final c = Cell(0);
  @override
  Widget build(BuildContext context) =>
      Builder(builder: (context) => Text('\${c.value}'));
}
''';
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'c.value'), 'c.value'.length),
        ]);
      },
    );

    ruleTest(
      'allows reads in Watch, Scope.watch, React, callbacks',
      ReadOutsideWatch.new,
      (t) async {
        await t.assertNoDiagnostics('''$_head
class Good extends StatelessWidget {
  Good(this.count, this.counter);
  final Cell<int> count;
  final Counter counter;
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Watch((context) => Text('\${count.value}')),
      Watch((context) => Builder(builder: (c) => Watch((c) => Text('\${counter.state}')))),
      Watch((context) => Column(children: List.generate(2, (i) => Text('\${count.value}')))),
      Watch((context) => Text('\${context.of<Counter>().doubled}')),
      Scope.watch(Counter.new, (c) => Text('\${c.state}')),
      React<int>(
        watch: (context) => counter.state,
        then: (context, v) => counter.peek,
        child: const SizedBox(),
      ),
      TextButton(
        onPressed: () { final n = count.value; counter.inc(); },
        child: const Text('x'),
      ),
      Text('\${counter.peek}'),
      Text('\${context.of<Counter>().hits}'),
      Text('\${context.of<Counter>().inc}'),
      ListView.builder(itemBuilder: (c, i) => Watch((c) => Text('\${count.value}'))),
    ]);
  }
}
class Elsewhere extends StatefulWidget { const Elsewhere(); }
class _E extends State<Elsewhere> {
  final c = Cell(0);
  @override
  void initState() { final n = c.value; }
  int helper() => c.value;
  @override
  Widget build(BuildContext context) => const SizedBox();
}
class NotAWidget {
  final c = Cell(0);
  Widget build(BuildContext context) => Text('\${c.value}');
}
''');
      },
    );

    ruleTest(
      'allows a read in a helper closure that runs inside a Watch',
      ReadOutsideWatch.new,
      (t) async {
        // mapIndexed (package:collection or the app's own extension) runs
        // its closure when toList() runs, inside the Watch builder.
        final code = '''$_head
extension<E> on Iterable<E> {
  Iterable<T> mapIndexed<T>(T Function(int i, E e) f) sync* {
    var i = 0;
    for (final e in this) {
      yield f(i++, e);
    }
  }
}
class Good extends StatelessWidget {
  Good(this.count, this.items);
  final Cell<int> count;
  final List<String> items;
  @override
  Widget build(BuildContext context) {
    return Watch((context) => Column(
      children: items.mapIndexed((i, e) => Text('\$e \${count.value}')).toList(),
    ));
  }
}
''';
        await t.assertNoDiagnostics(code);
      },
    );

    ruleTest(
      'flags a builder closure nested in a Watch',
      ReadOutsideWatch.new,
      (t) async {
        // The Builder and itemBuilder closures run in their own widget's
        // build (or during layout), after the Watch builder has returned.
        final code = '''$_head
class Bad extends StatelessWidget {
  Bad(this.count, this.counter);
  final Cell<int> count;
  final Counter counter;
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Watch((context) => Builder(builder: (c) => Text('\${counter.state}'))),
      Watch((_) => ListView.builder(itemBuilder: (c, i) => Text('\${count.value}'))),
    ]);
  }
}
''';
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'counter.state'), 'counter.state'.length),
          t.lint(at(code, 'count.value'), 'count.value'.length),
        ]);
      },
    );

    ruleTest(
      'allows a value read once on purpose (initial...)',
      ReadOutsideWatch.new,
      (t) async {
        await t.assertNoDiagnostics('''$_head
class Field extends StatelessWidget {
  Field(this.count);
  final Cell<int> count;
  @override
  Widget build(BuildContext context) =>
      Input(initialValue: count.value, label: '\${count.peek}');
}
class Input extends Widget {
  const Input({this.initialValue, this.label});
  final int? initialValue;
  final String? label;
}
''');
      },
    );

    ruleTest('ignores a write and a test file', ReadOutsideWatch.new, (
      t,
    ) async {
      await t.assertNoDiagnostics('''$_head
class Writer extends StatelessWidget {
  Writer(this.count);
  final Cell<int> count;
  @override
  Widget build(BuildContext context) {
    count.value = 3;
    count.value++;
    return const SizedBox();
  }
}
''');
    });

    ruleTest('is quiet in test files', ReadOutsideWatch.new, (t) async {
      t.fileInPackage = 'test/page_test.dart';
      await t.assertNoDiagnostics('''$_head
class Page extends StatelessWidget {
  Page(this.count);
  final Cell<int> count;
  @override
  Widget build(BuildContext context) => Text('\${count.value}');
}
''');
    });

    ruleTest('fix: wraps the widget in Watch', ReadOutsideWatch.new, (t) async {
      final code = '''$_head
class Bad extends StatelessWidget {
  Bad(this.count);
  final Cell<int> count;
  @override
  Widget build(BuildContext context) {
    return Column(children: [Text('\${count.value}')]);
  }
}
''';
      await t.assertDiagnostics(code, [
        t.lint(at(code, 'count.value'), 'count.value'.length),
      ]);
      final fixed = await t.applyFix(
        ReadOutsideWatch.code,
        WrapInWatch.new,
        code,
      );
      expect(
        fixed,
        contains(
          "Column(children: [Watch((context) => Text('\${count.value}'))])",
        ),
      );
    });
  });

  group('WrapInWatch and typed slots', () {
    Future<String> fix(LuciaRuleTest t, String body) async {
      final code =
          '''$_head
final signedIn = Cell(false);
class Page extends StatelessWidget {
  @override
  Widget build(BuildContext context) => $body;
}
''';
      await t.assertDiagnostics(code, [
        t.lint(at(code, 'signedIn.value'), 'signedIn.value'.length),
      ]);
      return t.applyFix(ReadOutsideWatch.code, WrapInWatch.new, code);
    }

    ruleTest('wraps the Scaffold, not the AppBar', ReadOutsideWatch.new, (
      t,
    ) async {
      final fixed = await fix(
        t,
        'Scaffold(appBar: AppBar(centerTitle: signedIn.value))',
      );
      expect(
        fixed,
        contains(
          '=> Watch((context) => '
          'Scaffold(appBar: AppBar(centerTitle: signedIn.value)));',
        ),
      );
    });

    ruleTest(
      'wraps past an AppBar with a read in actions',
      ReadOutsideWatch.new,
      (t) async {
        final fixed = await fix(
          t,
          'Scaffold(appBar: AppBar(actions: [if (signedIn.value) SizedBox()]))',
        );
        expect(fixed, contains('=> Watch((context) => Scaffold(appBar:'));
      },
    );

    ruleTest(
      'wraps a widget in a switch-expression arm',
      ReadOutsideWatch.new,
      (t) async {
        // Inside a Column, so a slot left unknown would wrap the Column.
        final fixed = await fix(
          t,
          'Column(children: [switch (signedIn.hashCode) '
          "{ _ => Text('\${signedIn.value}') }])",
        );
        expect(
          fixed,
          contains("_ => Watch((context) => Text('\${signedIn.value}'))"),
        );
      },
    );

    ruleTest('wraps the right side of ??', ReadOutsideWatch.new, (t) async {
      final fixed = await fix(
        t,
        "Column(children: [(null as Widget?) ?? Text('\${signedIn.value}')])",
      );
      expect(
        fixed,
        contains("?? Watch((context) => Text('\${signedIn.value}'))"),
      );
    });

    ruleTest('wraps a widget assigned to a variable', ReadOutsideWatch.new, (
      t,
    ) async {
      final code = '''$_head
final signedIn = Cell(false);
class Page extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    Widget w;
    w = Text('\${signedIn.value}');
    return w;
  }
}
''';
      await t.assertDiagnostics(code, [
        t.lint(at(code, 'signedIn.value'), 'signedIn.value'.length),
      ]);
      final fixed = await t.applyFix(
        ReadOutsideWatch.code,
        WrapInWatch.new,
        code,
      );
      expect(
        fixed,
        contains("w = Watch((context) => Text('\${signedIn.value}'));"),
      );
    });

    ruleTest(
      'no fix for a widget assigned to a variable that needs a subtype',
      ReadOutsideWatch.new,
      (t) async {
        // `bar` takes a PreferredSizeWidget, which a Watch is not.
        final code = '''$_head
final signedIn = Cell(false);
class Page extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    PreferredSizeWidget? bar;
    bar = AppBar(centerTitle: signedIn.value);
    return Scaffold(appBar: bar);
  }
}
''';
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'signedIn.value'), 'signedIn.value'.length),
        ]);
        expect(await t.countFixes(ReadOutsideWatch.code, WrapInWatch.new), 0);
      },
    );

    ruleTest('wraps a widget in a builder closure', ReadOutsideWatch.new, (
      t,
    ) async {
      final fixed = await fix(
        t,
        "Builder(builder: (c) => Text('\${signedIn.value}'))",
      );
      expect(
        fixed,
        contains(
          "Builder(builder: (c) => Watch((context) => Text('\${signedIn.value}')))",
        ),
      );
    });

    ruleTest(
      'does not climb out of an itemBuilder closure',
      ReadOutsideWatch.new,
      (t) async {
        final fixed = await fix(
          t,
          'ListView.builder(itemBuilder: (context, i) { '
          "final title = Text('\${signedIn.value}'); "
          'return Column(children: [title]); })',
        );
        expect(
          fixed,
          contains(
            "final title = Watch((context) => Text('\${signedIn.value}'));",
          ),
        );
        expect(fixed, isNot(contains('Watch((context) => ListView')));
      },
    );
  });

  group('lucia_read_outside_watch in WatchWidget', () {
    ruleTest('leaves reads in WatchWidget.build', ReadOutsideWatch.new, (
      t,
    ) async {
      await t.assertNoDiagnostics('''$_head
final count = Cell(0);
class Total extends WatchWidget {
  @override
  Widget build(BuildContext c) => Column(children: [
    Text('\${count.value}'),
    for (final n in [1, 2].map((i) => i + count.value)) Text('\$n'),
  ]);
}
''');
    });

    ruleTest(
      'leaves reads in State of WatchStatefulWidget',
      ReadOutsideWatch.new,
      (t) async {
        await t.assertNoDiagnostics('''$_head
final count = Cell(0);
class Total extends WatchStatefulWidget {
  const Total();
}
class _TotalState extends State<Total> {
  @override
  Widget build(BuildContext c) => Text('\${count.value}');
}
''');
      },
    );

    ruleTest(
      'leaves reads in ListCell.map and SetCell.where in WatchWidget.build',
      ReadOutsideWatch.new,
      collectionHelpers: true,
      (t) async {
        await t.assertNoDiagnostics('''$_head
final mark = Cell('*');
final todos = ListCell<String>();
final tags = SetCell<String>();
class Page extends WatchWidget {
  @override
  Widget build(BuildContext c) => Column(children: [
    ...todos.map((t) => Text('\$t \${mark.value}')),
    ...tags.where((t) => t != mark.value).map((t) => Text(t)),
    ...todos.expand((t) => [Text('\$t \${mark.value}')]),
  ]);
}
''');
      },
    );

    ruleTest(
      'still flags a Builder closure in WatchWidget.build',
      ReadOutsideWatch.new,
      (t) async {
        final code = '''$_head
final count = Cell(0);
class Total extends WatchWidget {
  @override
  Widget build(BuildContext c) =>
      Builder(builder: (context) => Text('\${count.value}'));
}
''';
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'count.value'), 'count.value'.length),
        ]);
      },
    );

    ruleTest(
      'flags a builder handed to a non-widget object in WatchWidget.build',
      ReadOutsideWatch.new,
      (t) async {
        final code = '''$_head
final count = Cell(0);
class ChildDelegate {
  const ChildDelegate(this.builder);
  final Widget Function(BuildContext, int) builder;
}
class Sliver extends Widget {
  const Sliver({required this.delegate});
  final ChildDelegate delegate;
}
class Total extends WatchWidget {
  @override
  Widget build(BuildContext c) => Sliver(
    delegate: ChildDelegate((context, i) => Text('\${count.value}')),
  );
}
''';
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'count.value'), 'count.value'.length),
        ]);
      },
    );

    ruleTest(
      'flags a builder stored in a variable in WatchWidget.build',
      ReadOutsideWatch.new,
      (t) async {
        final code = '''$_head
final count = Cell(0);
class Total extends WatchWidget {
  @override
  Widget build(BuildContext c) {
    final b = (BuildContext context) => Text('\${count.value}');
    return Builder(builder: b);
  }
}
''';
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'count.value'), 'count.value'.length),
        ]);
      },
    );

    ruleTest(
      'leaves widget closures run in place by dart:core in WatchWidget.build',
      ReadOutsideWatch.new,
      (t) async {
        await t.assertNoDiagnostics('''$_head
final count = Cell(0);
class Total extends WatchWidget {
  @override
  Widget build(BuildContext c) => Column(children: [
    ...[1, 2].map((i) => Text('\${i + count.value}')),
    ...List.generate(2, (i) => Text('\${i + count.value}')),
  ]);
}
''');
      },
    );
  });

  group('lucia_change_during_build', () {
    const source = '''$_head
class Bad extends StatelessWidget {
  Bad(this.count, this.counter, this.list);
  final Cell<int> count;
  final Counter counter;
  final ListCell<int> list;
  @override
  Widget build(BuildContext context) {
    count.value = 3;
    count.value++;
    --count.value;
    count.set(4);
    count.update((v) => v + 1);
    list.add(1);
    list[0] = 2;
    return Watch((context) { count.value += 1; return const SizedBox(); });
  }
}
''';

    ruleTest('flags changes while building', ChangeDuringBuild.new, (t) async {
      await t.assertDiagnostics(source, [
        t.lint(at(source, 'count.value = 3'), 'count.value = 3'.length),
        t.lint(at(source, 'count.value++'), 'count.value++'.length),
        t.lint(at(source, '--count.value'), '--count.value'.length),
        t.lint(at(source, 'count.set(4)'), 'count.set(4)'.length),
        t.lint(
          at(source, 'count.update((v) => v + 1)'),
          'count.update((v) => v + 1)'.length,
        ),
        t.lint(at(source, 'list.add(1)'), 'list.add(1)'.length),
        t.lint(at(source, 'list[0] = 2'), 'list[0] = 2'.length),
        t.lint(at(source, 'count.value += 1'), 'count.value += 1'.length),
      ]);
    });

    ruleTest(
      'allows changes in callbacks and initState',
      ChangeDuringBuild.new,
      (t) async {
        await t.assertNoDiagnostics('''$_head
class Good extends StatefulWidget { const Good(); }
class _G extends State<Good> {
  final count = Cell(0);
  final list = ListCell<int>();
  @override
  void initState() {
    count.value = 1;
    count.set(2);
  }
  @override
  Widget build(BuildContext context) {
    final localList = <int>[];
    localList.add(1);
    return Column(children: [
      TextButton(
        onPressed: () { count.value++; count.set(1); list.add(1); },
        child: const Text('x'),
      ),
      TextButton(onPressed: () => count.value = 5, child: const Text('y')),
      Builder(builder: (c) {
        Future.microtask(() => count.value = 1);
        return const SizedBox();
      }),
      Scope(create: [() => Counter()..set(3)], child: const SizedBox()),
    ]);
  }
}
''');
      },
    );

    ruleTest('is quiet in test files', ChangeDuringBuild.new, (t) async {
      t.fileInPackage = 'test/page_test.dart';
      await t.assertNoDiagnostics('''$_head
class Page extends StatelessWidget {
  Page(this.count);
  final Cell<int> count;
  @override
  Widget build(BuildContext context) { count.value = 1; return const SizedBox(); }
}
''');
    });
  });

  group('lucia_created_in_build', () {
    const source = '''$_head
class Bad extends StatelessWidget {
  const Bad();
  @override
  Widget build(BuildContext context) {
    final a = Counter();
    final b = Cell(0);
    final c = 0.cell;
    final d = ListCell<int>();
    return Builder(builder: (context) { final e = Cell('x'); return Text('\$e'); });
  }
}
''';

    ruleTest('flags stores created in build', CreatedInBuild.new, (t) async {
      await t.assertDiagnostics(source, [
        t.lint(at(source, 'Counter();\n    final b'), 'Counter()'.length),
        t.lint(at(source, 'Cell(0);\n    final c'), 'Cell(0)'.length),
        t.lint(at(source, '0.cell'), '0.cell'.length),
        t.lint(at(source, 'ListCell<int>()'), 'ListCell<int>()'.length),
        t.lint(at(source, "Cell('x')"), "Cell('x')".length),
      ]);
    });

    ruleTest(
      'allows fields, Scope factories, callbacks, kept fields',
      CreatedInBuild.new,
      (t) async {
        await t.assertNoDiagnostics('''$_head
class Good extends StatefulWidget { const Good(); }
class _G extends State<Good> {
  final field = Cell(0);
  late final lazy = 0.cell;
  Cell<int>? kept;
  @override
  void initState() { kept = Cell(1); }
  @override
  Widget build(BuildContext context) {
    kept ??= Cell(2);
    return Scope(
      create: [Counter.new, () => Counter(), () => Cell(5)],
      child: TextButton(
        onPressed: () { final tmp = Cell(1); tmp.set(2); },
        child: const Text('x'),
      ),
    );
  }
}
class Plain extends StatelessWidget {
  const Plain();
  @override
  Widget build(BuildContext context) => Text('\${[1].length}');
}
''');
      },
    );

    ruleTest('is quiet in test files', CreatedInBuild.new, (t) async {
      t.fileInPackage = 'test/page_test.dart';
      await t.assertNoDiagnostics('''$_head
class Page extends StatelessWidget {
  const Page();
  @override
  Widget build(BuildContext context) { final c = Cell(0); return const SizedBox(); }
}
''');
    });
  });

  group('lucia_context_beside_scope', () {
    const source = '''$_head
class Bad extends StatelessWidget {
  const Bad();
  @override
  Widget build(BuildContext context) {
    final n = context.of<Counter>().state;
    return Scope(
      create: [Counter.new],
      child: Text('\$n \${context.of<Counter>().doubled}'),
    );
  }
}
class BadWatch extends StatelessWidget {
  const BadWatch();
  @override
  Widget build(BuildContext context) {
    return Scope.watch(() => Counter(), (c) => Text('\${context.of<Counter>()}'));
  }
}
''';

    ruleTest(
      'flags context.of for a Scope made in the same build',
      ContextBesideScope.new,
      (t) async {
        await t.assertDiagnostics(source, [
          t.lint(
            at(source, 'context.of<Counter>().state'),
            'context.of<Counter>()'.length,
          ),
          t.lint(
            at(source, 'context.of<Counter>().doubled'),
            'context.of<Counter>()'.length,
          ),
          t.lint(
            at(source, "context.of<Counter>()}'));"),
            'context.of<Counter>()'.length,
          ),
        ]);
      },
    );

    ruleTest(
      'allows Builder context, other types, ancestors',
      ContextBesideScope.new,
      (t) async {
        await t.assertNoDiagnostics('''$_head
class Other { }
class Good extends StatelessWidget {
  const Good();
  @override
  Widget build(BuildContext context) {
    final o = context.of<Other>();
    return Scope(
      create: [Counter.new, () => Cell(context.of<Counter>().state)],
      child: Builder(builder: (context) => Text('\${context.of<Counter>().state}')),
    );
  }
}
class NoScope extends StatelessWidget {
  const NoScope();
  @override
  Widget build(BuildContext context) => Text('\${context.of<Counter>().state}');
}
''');
      },
    );
  });

  group('WrapInWatch keeps the file compiling', () {
    String page(String imports, String cell) => '''$imports
final signedIn = $cell(false);
class Page extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Text('\${signedIn.value}');
}
''';

    ruleTest('adds the flutter_lucia import when missing', ReadOutsideWatch.new, (
      t,
    ) async {
      t.newPubspecYamlFile(t.testPackageRootPath, _pubspec('flutter_lucia'));
      final code = page(
        "import 'package:flutter/widgets.dart';\n"
            "import 'package:lucia/lucia.dart';",
        'Cell',
      );
      await t.assertDiagnostics(code, [
        t.lint(at(code, 'signedIn.value'), 'signedIn.value'.length),
      ]);
      final fixed = await t.applyFix(
        ReadOutsideWatch.code,
        WrapInWatch.new,
        code,
      );
      expect(
        fixed,
        contains("import 'package:flutter_lucia/flutter_lucia.dart'"),
      );
      expect(
        fixed,
        contains("=> Watch((context) => Text('\${signedIn.value}'));"),
      );
    });

    ruleTest(
      'adds the lucia_prime import when only lucia_prime is a dependency',
      ReadOutsideWatch.new,
      (t) async {
        // flutter_lucia resolves (lucia_prime depends on it) but is not
        // declared: importing it would trip depend_on_referenced_packages.
        t.newPubspecYamlFile(t.testPackageRootPath, _pubspec('lucia_prime'));
        final code = page(
          "import 'package:flutter/widgets.dart';\n"
              "import 'package:lucia/lucia.dart';",
          'Cell',
        );
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'signedIn.value'), 'signedIn.value'.length),
        ]);
        final fixed = await t.applyFix(
          ReadOutsideWatch.code,
          WrapInWatch.new,
          code,
        );
        expect(fixed, contains("import 'package:lucia_prime/lucia_prime.dart'"));
        expect(fixed, isNot(contains('package:flutter_lucia/')));
        expect(
          fixed,
          contains("=> Watch((context) => Text('\${signedIn.value}'));"),
        );
      },
    );

    ruleTest(
      'not offered when flutter_lucia is only a transitive dependency',
      ReadOutsideWatch.new,
      (t) async {
        t.newPubspecYamlFile(t.testPackageRootPath, _pubspec('lucia'));
        final code = page(
          "import 'package:flutter/widgets.dart';\n"
              "import 'package:lucia/lucia.dart';",
          'Cell',
        );
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'signedIn.value'), 'signedIn.value'.length),
        ]);
        expect(await t.countFixes(ReadOutsideWatch.code, WrapInWatch.new), 0);
      },
    );

    ruleTest(
      'dev_dependencies do not count in lib/',
      ReadOutsideWatch.new,
      (t) async {
        t.newPubspecYamlFile(
          t.testPackageRootPath,
          'name: test\ndependencies:\n  lucia: any\n'
          'dev_dependencies:\n  flutter_lucia: any  # tests only\n',
        );
        final code = page(
          "import 'package:flutter/widgets.dart';\n"
              "import 'package:lucia/lucia.dart';",
          'Cell',
        );
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'signedIn.value'), 'signedIn.value'.length),
        ]);
        expect(await t.countFixes(ReadOutsideWatch.code, WrapInWatch.new), 0);
      },
    );

    ruleTest('uses the import prefix', ReadOutsideWatch.new, (t) async {
      final code = page(
        "import 'package:flutter/widgets.dart';\n"
            "import 'package:flutter_lucia/flutter_lucia.dart' as fl;",
        'fl.Cell',
      );
      await t.assertDiagnostics(code, [
        t.lint(at(code, 'signedIn.value'), 'signedIn.value'.length),
      ]);
      final fixed = await t.applyFix(
        ReadOutsideWatch.code,
        WrapInWatch.new,
        code,
      );
      expect(
        fixed,
        contains("=> fl.Watch((context) => Text('\${signedIn.value}'));"),
      );
      expect(fixed, isNot(contains('=> Watch(')));
    });
  });
}

/// A pubspec for the test package with [dependency] as its only direct
/// dependency (besides flutter).
String _pubspec(String dependency) =>
    'name: test\n'
    'dependencies:\n'
    '  flutter:\n'
    '    sdk: flutter\n'
    '  $dependency: any\n';
