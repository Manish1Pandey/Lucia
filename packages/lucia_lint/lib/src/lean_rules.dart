// Hints that point at Lucia's opt-in lean cells where a plain store
// cell uses nothing a lean one lacks.
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

import 'types.dart';

// ---------------------------------------------------------------------------
// lucia_prefer_lean_int_cell

/// `final count = Cell(0);` where the code only reads, sets, selects,
/// listens to and disposes `count`: a `LeanIntCell` does all of that with
/// a smaller object and a shorter change path.
///
/// Reported only when every use of the variable can be seen and each one
/// is a member `LeanIntCell` also has: the variable is `final`, has no
/// written type, and is local or library-private in a library without
/// part files; the `Cell` gets one `int` and no named argument (no label
/// or `equals`); and the variable is never passed on, returned or used as
/// a whole (so no `persist`, undo, `StoreRef` or other store use reaches
/// it).
///
/// It is a hint: a `LeanIntCell` is not a `Store`, so it has no DevTools
/// entry, no log, observer or breadcrumb reports, and takes no part in
/// time travel. Keep the `Cell` if you want those for this value.
class PreferLeanIntCell extends AnalysisRule {
  /// Creates the rule.
  PreferLeanIntCell()
    : super(
        name: 'lucia_prefer_lean_int_cell',
        description:
            'A Cell<int> that only uses what LeanIntCell has can be a '
            'LeanIntCell.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_prefer_lean_int_cell',
    'This Cell<int> only uses what LeanIntCell has. LeanIntCell(...) is '
        'smaller and changes faster.',
    correctionMessage:
        'LeanIntCell is not a Store: no DevTools entry, log or observer '
        'reports, undo, time travel or saving. Keep Cell if you want those '
        'for this value.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addVariableDeclaration(this, _LeanIntVisitor(this));
  }
}

/// The members of `Cell<int>` that `LeanIntCell` has with the same
/// meaning.
const _leanMembers = {
  'value',
  'state',
  'peek',
  'select',
  'set',
  'update',
  'notify',
  'addListener',
  'removeListener',
  'dispose',
  'isDisposed',
};

/// The `Cell(...)` of [declaration] when it can be a `LeanIntCell`, or
/// null.
InstanceCreationExpression? leanIntCellCandidate(
  VariableDeclaration declaration,
) {
  final creation = declaration.initializer?.unParenthesized;
  if (creation is! InstanceCreationExpression) return null;
  final constructor = creation.constructorName;
  if (constructor.name != null ||
      !isClass(constructor.type.element, 'Cell', 'lucia')) {
    return null;
  }
  final type = creation.staticType;
  if (type is! InterfaceType ||
      type.typeArguments.length != 1 ||
      !type.typeArguments.single.isDartCoreInt) {
    return null;
  }
  final arguments = creation.argumentList.arguments;
  if (arguments.length != 1 || arguments.single is NamedArgument) return null;

  final list = declaration.parent;
  if (list is! VariableDeclarationList || !list.isFinal || list.type != null) {
    return null;
  }
  final variable = declaration.declaredFragment?.element;
  if (variable == null) return null;
  final unit = declaration.root;
  if (unit is! CompilationUnit) return null;
  if (variable is! LocalVariableElement) {
    // Every use must be in this file: a private name, one-file library.
    if (!variable.name!.startsWith('_')) return null;
    if (unit.directives.any(
      (d) => d is PartDirective || d is PartOfDirective,
    )) {
      return null;
    }
  }
  if (!_leanInScope(unit, constructor.type.importPrefix?.name.lexeme)) {
    return null;
  }
  final uses = _UseChecker(variable);
  unit.accept(uses);
  return uses.ok ? creation : null;
}

/// Whether `LeanIntCell` (behind [prefix], if any) names Lucia's class in
/// [unit].
bool _leanInScope(CompilationUnit unit, String? prefix) {
  final fragment = unit.declaredFragment;
  if (fragment == null) return false;
  for (final import in fragment.libraryImports) {
    if ((import.prefix?.name) != prefix) continue;
    // A prefixed import's namespace holds `prefix.Name` keys.
    final key = prefix == null ? 'LeanIntCell' : '$prefix.LeanIntCell';
    final found =
        import.namespace.get2(key) ?? import.namespace.get2('LeanIntCell');
    if (isClass(found, 'LeanIntCell', 'lucia')) return true;
  }
  return false;
}

class _UseChecker extends RecursiveAstVisitor<void> {
  _UseChecker(this.variable);
  final Element variable;
  bool ok = true;

  bool _isVariable(Element? element) {
    if (element == null) return false;
    if (element == variable) return true;
    return element is PropertyAccessorElement && element.variable == variable;
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (!ok || !_isVariable(node.element)) return;
    // `x`, `this.x` or `obj.x` as a whole.
    AstNode ref = node;
    final parent = node.parent;
    if (parent is PrefixedIdentifier && identical(parent.identifier, node) ||
        parent is PropertyAccess && identical(parent.propertyName, node)) {
      ref = parent!;
    }
    final use = ref.parent;
    final member = switch (use) {
      PrefixedIdentifier(:final prefix, :final identifier)
          when identical(prefix, ref) =>
        identifier.name,
      PropertyAccess(:final target, :final propertyName)
          when identical(target, ref) =>
        propertyName.name,
      MethodInvocation(:final target, :final methodName)
          when identical(target, ref) =>
        methodName.name,
      _ => null,
    };
    if (member == null || !_leanMembers.contains(member)) ok = false;
  }
}

class _LeanIntVisitor extends SimpleAstVisitor<void> {
  _LeanIntVisitor(this.rule);
  final PreferLeanIntCell rule;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (isTestFile(node)) return;
    final creation = leanIntCellCandidate(node);
    if (creation == null) return;
    rule.reportAtNode(creation.constructorName);
  }
}
