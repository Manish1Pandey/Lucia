// Editor assists: "Wrap with Watch" and "Convert to WatchWidget".
// ignore_for_file: implementation_imports
import 'package:analysis_server_plugin/edit/assist/dart_assist_context.dart';
import 'package:analysis_server_plugin/src/correction/fix_generators.dart'
    show ProducerGenerator;
import 'package:analysis_server_plugin/src/correction/assist_generators.dart';
import 'package:analysis_server_plugin/src/correction/assist_processor.dart';
import 'package:analysis_server_plugin/src/correction/dart_change_workspace.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/instrumentation/service.dart';
import 'package:analyzer_plugin/protocol/protocol_common.dart';
import 'package:lucia_lint/main.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Resolves [source] in [t] and applies the assist made by [generator] at
/// the offset of [cursor]; returns the edited source, or null when the
/// assist is not offered there.
Future<String?> applyAssist(
  LuciaRuleTest t,
  ProducerGenerator generator,
  String source,
  String cursor,
) async {
  await t.assertNoDiagnostics(source);
  registeredAssistGenerators.clear();
  registeredAssistGenerators.registerGenerator(generator);
  final result = t.result;
  final library = await result.session.getResolvedLibraryContaining(
    result.path,
  ) as ResolvedLibraryResult;
  final assists = await computeAssists(
    DartAssistContext(
      InstrumentationService.NULL_SERVICE,
      DartChangeWorkspace([result.session]),
      library,
      result,
      at(source, cursor),
      0,
    ),
  );
  if (assists.isEmpty) return null;
  expect(assists, hasLength(1));
  return SourceEdit.applySequence(
    source,
    assists.single.change.edits.single.edits,
  );
}

const _widget = '''
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
final hits = Cell<int>(0);
class Hello extends StatelessWidget {
  const Hello();
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''';

void main() {
  group('Wrap with Watch', () {
    ruleTest('wraps the widget under the cursor', ReadOutsideWatch.new, (
      t,
    ) async {
      final edited = await applyAssist(
        t,
        WrapWithWatch.new,
        _widget,
        'SizedBox()',
      );
      expect(
        edited,
        contains(
          'build(BuildContext context) => Watch((context) => const SizedBox());',
        ),
      );
    });

    ruleTest('not offered without flutter_lucia', ReadOutsideWatch.new, (
      t,
    ) async {
      final code = _widget
          .replaceFirst(
            "import 'package:flutter_lucia/flutter_lucia.dart';\n",
            '',
          )
          .replaceFirst('final hits = Cell<int>(0);\n', '');
      expect(
        await applyAssist(t, WrapWithWatch.new, code, 'SizedBox()'),
        isNull,
      );
    });

    ruleTest('not offered inside a const creation', ReadOutsideWatch.new, (
      t,
    ) async {
      final code = _widget.replaceFirst(
        'const SizedBox()',
        'const Column(children: [SizedBox()])',
      );
      expect(
        await applyAssist(t, WrapWithWatch.new, code, 'SizedBox()'),
        isNull,
      );
    });

    ruleTest('not offered on a Watch itself', ReadOutsideWatch.new, (t) async {
      final code = _widget.replaceFirst(
        'const SizedBox()',
        'Watch((c) => const SizedBox())',
      );
      expect(await applyAssist(t, WrapWithWatch.new, code, 'Watch(('), isNull);
    });
  });

  group('Wrap with Watch, slots and imports', () {
    ruleTest(
      'not offered in a slot that needs a subtype',
      ReadOutsideWatch.new,
      (t) async {
        final code = _widget.replaceFirst(
          'const SizedBox()',
          'Scaffold(appBar: AppBar(centerTitle: true))',
        );
        expect(
          await applyAssist(t, WrapWithWatch.new, code, 'AppBar('),
          isNull,
        );
        expect(
          await applyAssist(t, WrapWithWatch.new, code, 'Scaffold('),
          contains('=> Watch((context) => Scaffold(appBar: AppBar('),
        );
      },
    );

    ruleTest('offered in a switch-expression arm', ReadOutsideWatch.new, (
      t,
    ) async {
      final inSwitch = _widget.replaceFirst(
        'const SizedBox()',
        'switch (hits.hashCode) { _ => Text(\'a\') }',
      );
      expect(
        await applyAssist(t, WrapWithWatch.new, inSwitch, 'Text('),
        contains("_ => Watch((context) => Text('a'))"),
      );
    });

    ruleTest(
      'offered on a widget assigned to a variable',
      ReadOutsideWatch.new,
      (t) async {
        final assigned = _widget.replaceFirst(
          '=> const SizedBox();',
          "{ Widget w; w = Text('a'); return w; }",
        );
        expect(
          await applyAssist(t, WrapWithWatch.new, assigned, 'Text('),
          contains("w = Watch((context) => Text('a'));"),
        );
      },
    );

    ruleTest(
      'not offered in a switch arm, ?? or assignment that needs a subtype',
      ReadOutsideWatch.new,
      (t) async {
        final inSwitch = _widget.replaceFirst(
          'const SizedBox()',
          'Scaffold(appBar: switch (hits.hashCode) { _ => AppBar() })',
        );
        expect(
          await applyAssist(t, WrapWithWatch.new, inSwitch, 'AppBar('),
          isNull,
        );
        final ifNull = _widget.replaceFirst(
          'const SizedBox()',
          'Scaffold(appBar: (null as PreferredSizeWidget?) ?? AppBar())',
        );
        expect(
          await applyAssist(t, WrapWithWatch.new, ifNull, 'AppBar('),
          isNull,
        );
        final assigned = _widget.replaceFirst(
          '=> const SizedBox();',
          '{ PreferredSizeWidget? bar; bar = AppBar(); '
              'return Scaffold(appBar: bar); }',
        );
        expect(
          await applyAssist(t, WrapWithWatch.new, assigned, 'AppBar('),
          isNull,
        );
      },
    );

    ruleTest('offered through lucia_prime', ReadOutsideWatch.new, (t) async {
      final code = _widget.replaceFirst(
        'package:flutter_lucia/flutter_lucia.dart',
        'package:lucia_prime/lucia_prime.dart',
      );
      expect(
        await applyAssist(t, WrapWithWatch.new, code, 'SizedBox()'),
        contains('=> Watch((context) => const SizedBox());'),
      );
      expect(
        await applyAssist(t, ConvertToWatchWidget.new, code, 'Hello extends'),
        contains('class Hello extends WatchWidget {'),
      );
    });

    ruleTest('not offered when Watch is hidden', ReadOutsideWatch.new, (
      t,
    ) async {
      final code = _widget.replaceFirst(
        "flutter_lucia.dart';",
        "flutter_lucia.dart' hide Watch, WatchWidget;",
      );
      expect(
        await applyAssist(t, WrapWithWatch.new, code, 'SizedBox()'),
        isNull,
      );
      expect(
        await applyAssist(t, ConvertToWatchWidget.new, code, 'Hello extends'),
        isNull,
      );
    });

    ruleTest(
      'offered in a helper function and a typed variable',
      ReadOutsideWatch.new,
      (t) async {
        const code = '''
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
final hits = Cell<int>(0);
Widget header() => const SizedBox();
Widget footer() {
  Widget w = const Text('x');
  return w;
}
''';
        expect(
          await applyAssist(t, WrapWithWatch.new, code, 'SizedBox()'),
          contains('Widget header() => Watch((context) => const SizedBox());'),
        );
        expect(
          await applyAssist(t, WrapWithWatch.new, code, "Text('x')"),
          contains("Widget w = Watch((context) => const Text('x'));"),
        );
      },
    );
  });

  group('Convert to WatchWidget', () {
    ruleTest('replaces StatelessWidget', ReadOutsideWatch.new, (t) async {
      final edited = await applyAssist(
        t,
        ConvertToWatchWidget.new,
        _widget,
        'Hello extends',
      );
      expect(edited, contains('class Hello extends WatchWidget {'));
    });

    ruleTest(
      'drops an import prefix on StatelessWidget',
      ReadOutsideWatch.new,
      (t) async {
        final code = _widget
            .replaceFirst(
              "import 'package:flutter/widgets.dart';",
              "import 'package:flutter/widgets.dart';\n"
                  "import 'package:flutter/widgets.dart' as w;",
            )
            .replaceFirst(
              'extends StatelessWidget',
              'extends w.StatelessWidget',
            );
        final edited = await applyAssist(
          t,
          ConvertToWatchWidget.new,
          code,
          'Hello extends',
        );
        expect(edited, contains('class Hello extends WatchWidget {'));
        expect(edited, isNot(contains('w.WatchWidget')));
      },
    );

    ruleTest('not offered inside the body', ReadOutsideWatch.new, (t) async {
      expect(
        await applyAssist(t, ConvertToWatchWidget.new, _widget, 'SizedBox()'),
        isNull,
      );
    });
  });
}
