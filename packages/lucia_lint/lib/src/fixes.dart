import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analysis_server_plugin/edit/range_factory.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

import 'build_rules.dart';
import 'lean_rules.dart';
import 'rules.dart';
import 'types.dart';

/// `state.add(x)` → `set([...state, x])` (FR-76).
class ReplaceAddWithSet extends ResolvedCorrectionProducer {
  /// Creates the fix.
  ReplaceAddWithSet({required super.context});

  /// The kind of this fix.
  static const kind = FixKind(
    'lucia.fix.replaceAddWithSet',
    DartFixKindPriority.standard,
    'Replace with set([...state, item])',
  );

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => kind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final invocation = node.thisOrAncestorOfType<MethodInvocation>();
    if (invocation == null || invocation.methodName.name != 'add') return;
    // `state..add(x)`: only the `..add(x)` section would be replaced.
    if (invocation.isCascaded) return;
    final target = invocation.realTarget;
    // Only the store's own `state` (implicit this) and a list.
    if (target is! SimpleIdentifier || !isStateRead(target)) return;
    if (!(target.staticType?.isDartCoreList ?? false)) return;
    final arguments = invocation.argumentList.arguments;
    if (arguments.length != 1) return;
    final item = utils.getNodeText(arguments.single);
    await builder.addDartFileEdit(file, (edit) {
      edit.addSimpleReplacement(
        range.node(invocation),
        'set([...state, $item])',
      );
    });
  }
}

/// `void plus() => set(x);` → `void plus() => action('plus', () => set(x));`
/// (FR-76).
class WrapInAction extends ResolvedCorrectionProducer {
  /// Creates the fix.
  WrapInAction({required super.context});

  /// The kind of this fix.
  static const kind = FixKind(
    'lucia.fix.wrapInAction',
    DartFixKindPriority.standard,
    "Wrap the method body in action('{0}', ...)",
  );

  String _method = '';

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => kind;

  @override
  List<String> get fixArguments => [_method];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final method = node.thisOrAncestorOfType<MethodDeclaration>();
    final body = method?.body;
    if (method == null || body is! ExpressionFunctionBody) return;
    _method = method.name.lexeme;
    final expression = utils.getNodeText(body.expression);
    // `$` would start an interpolation in the string literal.
    final name = _method.replaceAll(r'$', r'\$');
    // An `await` in the body needs an async closure.
    final closure = body.isAsynchronous ? '() async =>' : '() =>';
    await builder.addDartFileEdit(file, (edit) {
      edit.addSimpleReplacement(
        range.node(body.expression),
        "action('$name', $closure $expression)",
      );
    });
  }
}

/// `Derived(() => items.state)` → `Derived(() => items.state.toList())`
/// (`.toSet()` for a set, `Map.of(...)` for a map).
class ReturnCopy extends ResolvedCorrectionProducer {
  /// Creates the fix.
  ReturnCopy({required super.context});

  /// The kind of this fix.
  static const kind = FixKind(
    'lucia.fix.returnCopy',
    DartFixKindPriority.standard,
    'Return a copy: {0}',
  );

  String _copy = '';

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => kind;

  @override
  List<String> get fixArguments => [_copy];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final found = DerivedReturnsView.flagged(node);
    if (found == null) return;
    final (expression, kind) = found;
    final text = utils.getNodeText(expression);
    final needsParens =
        expression is! Identifier &&
        expression is! PropertyAccess &&
        expression is! ParenthesizedExpression;
    final String replacement;
    if (kind == 'map') {
      replacement = 'Map.of($text)';
      _copy = replacement;
    } else {
      final call = kind == 'set' ? '.toSet()' : '.toList()';
      replacement = needsParens ? '($text)$call' : '$text$call';
      _copy = replacement;
    }
    await builder.addDartFileEdit(file, (edit) {
      edit.addSimpleReplacement(range.node(expression), replacement);
    });
  }
}

/// `Text('${count.value}')` → `Watch((context) => Text('${count.value}'))`:
/// wraps the widget that holds the read, so it rebuilds when the value
/// changes.
class WrapInWatch extends ResolvedCorrectionProducer {
  /// Creates the fix.
  WrapInWatch({required super.context});

  /// The kind of this fix.
  static const kind = FixKind(
    'lucia.fix.wrapInWatch',
    DartFixKindPriority.standard,
    'Wrap the widget in Watch((context) => ...)',
  );

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => kind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final site = buildSiteOf(node);
    if (site == null) return;
    final widget = _wrappableWidget(node, site.method);
    if (widget == null) return;
    await builder.addDartFileEdit(file, (edit) {
      edit.addSimpleInsertion(widget.offset, 'Watch((context) => ');
      edit.addSimpleInsertion(widget.end, ')');
    });
  }

  /// The widget closest around [node] inside [method] whose place takes
  /// any `Widget`, so a `Watch` can stand there. `Scaffold(appBar:
  /// AppBar(...))` needs a `PreferredSizeWidget`: the `AppBar` is skipped
  /// and the widget around it is wrapped instead. When no widget's place
  /// is known to take a `Widget`, the closest one whose place is unknown
  /// is wrapped. The climb never leaves the closure that holds the read
  /// (an `itemBuilder` or `Builder` closure runs outside the wrapping
  /// `Watch`), unless no widget lies inside that closure at all.
  InstanceCreationExpression? _wrappableWidget(
    AstNode node,
    MethodDeclaration method,
  ) {
    InstanceCreationExpression? unknown;
    InstanceCreationExpression? last;
    for (
      var widget = enclosingWidget(node, method);
      widget != null;
      last = widget, widget = enclosingWidget(widget, method)
    ) {
      // A closure between the widgets already seen and this one: wrapping
      // it would not track the read. Keep the closest unknown-slot widget
      // found inside the closure instead.
      if (last != null && _closureBetween(last, widget)) break;
      final widgetType = widgetTypeOf(widget.staticType);
      if (widgetType == null) continue;
      final slot = slotTypeOf(widget);
      if (slot == null) {
        unknown ??= widget;
      } else if (typeSystem.isSubtypeOf(widgetType, slot)) {
        return widget;
      }
    }
    return unknown;
  }

  /// Whether a closure lies between [inner] and its ancestor [outer].
  static bool _closureBetween(AstNode inner, AstNode outer) {
    for (
      AstNode? at = inner.parent;
      at != null && at != outer;
      at = at.parent
    ) {
      if (at is FunctionExpression) return true;
    }
    return false;
  }
}

/// `Watch((context) => Text(s, style: x))` → `WatchText(() => s, style: x)`.
class UseWatchText extends ResolvedCorrectionProducer {
  /// Creates the fix.
  UseWatchText({required super.context});

  /// The kind of this fix.
  static const kind = FixKind(
    'lucia.fix.useWatchText',
    DartFixKindPriority.standard,
    'Change to WatchText(() => ...)',
  );

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => kind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final watch = node.thisOrAncestorOfType<InstanceCreationExpression>();
    if (watch == null) return;
    final parts = watchTextParts(watch);
    if (parts == null) return;
    final arguments = [
      '() => ${utils.getNodeText(parts.data)}',
      for (final named in parts.named) utils.getNodeText(named),
    ];
    await builder.addDartFileEdit(file, (edit) {
      edit.addSimpleReplacement(
        range.node(watch),
        'WatchText(${arguments.join(', ')})',
      );
    });
  }
}

/// `final count = Cell(0);` → `final count = LeanIntCell(0);`.
class UseLeanIntCell extends ResolvedCorrectionProducer {
  /// Creates the fix.
  UseLeanIntCell({required super.context});

  /// The kind of this fix.
  static const kind = FixKind(
    'lucia.fix.useLeanIntCell',
    DartFixKindPriority.standard,
    'Change to LeanIntCell(...)',
  );

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => kind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final declaration = node.thisOrAncestorOfType<VariableDeclaration>();
    if (declaration == null) return;
    final creation = leanIntCellCandidate(declaration);
    if (creation == null) return;
    final type = creation.constructorName.type;
    final prefix = type.importPrefix;
    final name = prefix == null
        ? 'LeanIntCell'
        : '${prefix.name.lexeme}.LeanIntCell';
    await builder.addDartFileEdit(file, (edit) {
      edit.addSimpleReplacement(range.node(type), name);
    });
  }
}
