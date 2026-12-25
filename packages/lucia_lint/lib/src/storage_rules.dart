import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import 'types.dart';

// ---------------------------------------------------------------------------
// lucia_storage_after_run_app

/// `Lucia.storage = ...` after `runApp(...)` in the same function body.
///
/// The first screen may read a saved value before the line runs; Lucia then
/// opens its default storage, and setting another one afterwards throws a
/// `StateError` (saved values would be split over two storages).
class StorageAfterRunApp extends AnalysisRule {
  /// Creates the rule.
  StorageAfterRunApp()
    : super(
        name: 'lucia_storage_after_run_app',
        description: 'Set Lucia.storage before runApp(), not after it.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_storage_after_run_app',
    'Lucia.storage is set after runApp(): the first screen can read a saved '
        'value before this line, and setting a storage then throws.',
    correctionMessage:
        'Move this line above runApp(...), or delete it to keep the default '
        'storage.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addAssignmentExpression(this, _StorageAfterRunAppVisitor(this));
  }
}

class _StorageAfterRunAppVisitor extends SimpleAstVisitor<void> {
  _StorageAfterRunAppVisitor(this.rule);
  final StorageAfterRunApp rule;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final setter = node.writeElement;
    if (setter is! PropertyAccessorElement ||
        setter.name != 'storage' ||
        !setter.isStatic ||
        !isClass(setter.enclosingElement, 'Lucia', 'lucia')) {
      return;
    }
    // Each statement holding the assignment directly inside a block, from
    // the innermost block out to the function body (`runApp(...); if (x)
    // { Lucia.storage = ...; }`), and the statements before it there.
    for (AstNode? at = node; at != null; at = at.parent) {
      if (at is FunctionBody) return;
      final parent = at.parent;
      if (at is! Statement || parent is! Block) continue;
      for (final earlier in parent.statements) {
        if (identical(earlier, at)) break;
        final finder = _RunAppFinder();
        earlier.accept(finder);
        if (finder.found) {
          rule.reportAtNode(node);
          return;
        }
      }
    }
  }
}

/// Finds a call to Flutter's `runApp`.
class _RunAppFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final callee = node.methodName.element;
    if (node.methodName.name == 'runApp' &&
        callee is TopLevelFunctionElement &&
        callee.library.uri.toString().startsWith('package:flutter/')) {
      found = true;
      return;
    }
    super.visitMethodInvocation(node);
  }
}
