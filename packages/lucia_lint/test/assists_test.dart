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

    ruleTest('not offered on a Watch itself', ReadOutsideWatch.new, (t) async {
      final code = _widget.replaceFirst(
        'const SizedBox()',
        'Watch((c) => const SizedBox())',
      );
      expect(await applyAssist(t, WrapWithWatch.new, code, 'Watch(('), isNull);
    });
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

    ruleTest('not offered inside the body', ReadOutsideWatch.new, (t) async {
      expect(
        await applyAssist(t, ConvertToWatchWidget.new, _widget, 'SizedBox()'),
        isNull,
      );
    });
  });
}
