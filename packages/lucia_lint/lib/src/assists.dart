// Editor assists (the light-bulb menu, no diagnostic needed), like the
// "Wrap with BlocBuilder" / "Convert to ConsumerWidget" assists of the
// flutter_bloc and riverpod_lint tools.
import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/range_factory.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer_plugin/utilities/assist/assist.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';

import 'types.dart';

/// Whether flutter_lucia's class [name] (`Watch`, `WatchWidget`) is in
/// scope without a prefix: imported from `flutter_lucia` itself or from a
/// library that re-exports it, such as `lucia_prime`.
bool _importsFlutterLucia(AstNode node, String name) {
  final unit = node.thisOrAncestorOfType<CompilationUnit>();
  if (unit == null) return false;
  return unit.directives.whereType<ImportDirective>().any(
    (d) =>
        d.prefix == null &&
        isClass(d.libraryImport?.namespace.get2(name), name, 'flutter_lucia'),
  );
}

/// The widget creation the cursor is on: `Text(...)` when the cursor is on
/// `Text`, its arguments' parentheses or `new`/`const`.
InstanceCreationExpression? _widgetAt(AstNode node) {
  final creation = node.thisOrAncestorOfType<InstanceCreationExpression>();
  if (creation == null) return null;
  // Only when the cursor is on the constructor name, not deep in an
  // argument (that argument's own widget is the better target).
  final name = creation.constructorName;
  final onName =
      node == creation ||
      (node.offset >= creation.offset && node.end <= name.end);
  if (!onName) return null;
  if (!isTypeOf(creation.staticType, 'Widget', 'flutter')) return null;
  return creation;
}

/// "Wrap with Watch": `Text(...)` → `Watch((context) => Text(...))`.
class WrapWithWatch extends ResolvedCorrectionProducer {
  /// Creates the assist.
  WrapWithWatch({required super.context});

  /// The kind of this assist.
  static const kind = AssistKind(
    'lucia.assist.wrapWithWatch',
    30,
    'Wrap with Watch',
  );

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  AssistKind get assistKind => kind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (!_importsFlutterLucia(node, 'Watch')) return;
    final widget = _widgetAt(node);
    if (widget == null) return;
    if (isClass(widget.staticType?.element, 'Watch', 'flutter_lucia')) return;
    // `const Column(children: [SizedBox()])`: a closure is not constant.
    if (widget.inConstantContext) return;
    // `Scaffold(appBar: AppBar())` needs a `PreferredSizeWidget`, which a
    // `Watch` is not. A place of unknown type is offered, as before.
    final widgetType = widgetTypeOf(widget.staticType);
    if (widgetType == null) return;
    final slot = slotTypeOf(widget);
    if (slot != null && !typeSystem.isSubtypeOf(widgetType, slot)) return;
    await builder.addDartFileEdit(file, (edit) {
      edit.addSimpleInsertion(widget.offset, 'Watch((context) => ');
      edit.addSimpleInsertion(widget.end, ')');
    });
  }
}

/// "Convert to WatchWidget": `class X extends StatelessWidget` →
/// `class X extends WatchWidget`, so its whole `build` is tracked.
class ConvertToWatchWidget extends ResolvedCorrectionProducer {
  /// Creates the assist.
  ConvertToWatchWidget({required super.context});

  /// The kind of this assist.
  static const kind = AssistKind(
    'lucia.assist.convertToWatchWidget',
    30,
    'Convert to WatchWidget',
  );

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  AssistKind get assistKind => kind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (!_importsFlutterLucia(node, 'WatchWidget')) return;
    final declaration = node.thisOrAncestorOfType<ClassDeclaration>();
    if (declaration == null) return;
    // Only from the class header (name or extends clause), not its body.
    final body = declaration.body;
    final headerEnd = body is BlockClassBody
        ? body.leftBracket.offset
        : declaration.end;
    if (node.offset >= headerEnd) return;
    final superclass = declaration.extendsClause?.superclass;
    if (superclass == null ||
        !isClass(superclass.element, 'StatelessWidget', 'flutter')) {
      return;
    }
    await builder.addDartFileEdit(file, (edit) {
      // `w.StatelessWidget`: the prefix goes too, as `WatchWidget` comes
      // from the unprefixed flutter_lucia import.
      final prefix = superclass.importPrefix;
      edit.addSimpleReplacement(
        prefix == null
            ? range.token(superclass.name)
            : range.startEnd(prefix, superclass.name),
        'WatchWidget',
      );
    });
  }
}
