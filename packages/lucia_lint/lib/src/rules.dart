import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

import 'types.dart';

const _warning = DiagnosticSeverity.WARNING;

// ---------------------------------------------------------------------------
// lucia_state_mutated

/// Changing state in place: no notification happens (FR-76).
class StateMutated extends MultiAnalysisRule {
  /// Creates the rule.
  StateMutated()
    : super(
        name: 'lucia_state_mutated',
        description: 'State changed in place is never seen by widgets.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_state_mutated',
    'State is changed in place, so nothing is notified.',
    correctionMessage:
        'Replace it instead, for example set([...state, item]), or use a '
        'ListCell / SetCell / MapCell.',
    severity: _warning,
  );

  /// The same mistake on a `ListCell`/`SetCell`/`MapCell`, whose `state` is
  /// a read-only view: the change throws instead of being lost.
  static const cellCode = LintCode(
    'lucia_state_mutated',
    "This cell's state is a read-only view, so this change throws.",
    correctionMessage:
        'Change the cell itself, for example items.add(x) or items[i] = y.',
    uniqueName: 'LintCode.lucia_state_mutated_cell',
    severity: _warning,
  );

  /// Methods that change a collection in place.
  static const mutators = {
    'add', 'addAll', 'insert', 'insertAll', 'remove', 'removeAt', //
    'removeLast', 'removeWhere', 'retainWhere', 'removeRange', 'clear',
    'sort', 'shuffle', 'fillRange', 'setAll', 'setRange', 'replaceRange',
    'putIfAbsent', 'update', 'updateAll', 'addEntries', 'removeAll',
    'retainAll',
  };

  @override
  List<DiagnosticCode> get diagnosticCodes => const [code, cellCode];

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _StateMutatedVisitor(this);
    registry
      ..addMethodInvocation(this, visitor)
      ..addAssignmentExpression(this, visitor)
      ..addPostfixExpression(this, visitor)
      ..addPrefixExpression(this, visitor);
  }
}

class _StateMutatedVisitor extends SimpleAstVisitor<void> {
  _StateMutatedVisitor(this.rule);
  final StateMutated rule;

  static bool _isCollection(DartType? type) =>
      type != null &&
      (type.isDartCoreList || type.isDartCoreSet || type.isDartCoreMap);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.realTarget;
    if (!StateMutated.mutators.contains(node.methodName.name)) return;
    if (!isStateRead(target) || !_isCollection(target?.staticType)) return;
    _report(node, target);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final state = _stateWritten(node.leftHandSide);
    if (state != null) _report(node, state);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    final state = _isStep(node.operator) ? _stateWritten(node.operand) : null;
    if (state != null) _report(node, state);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    final state = _isStep(node.operator) ? _stateWritten(node.operand) : null;
    if (state != null) _report(node, state);
  }

  static bool _isStep(Token operator) =>
      operator.type == TokenType.PLUS_PLUS ||
      operator.type == TokenType.MINUS_MINUS;

  void _report(AstNode node, Expression? state) => rule.reportAtNode(
    node,
    diagnosticCode: isCellStateRead(state)
        ? StateMutated.cellCode
        : StateMutated.code,
  );

  /// The state read in `state[i]`, `state.field`, `store.state.field`.
  static Expression? _stateWritten(Expression target) {
    final Expression owner = switch (target) {
      IndexExpression() => target.realTarget,
      PropertyAccess() => target.realTarget,
      PrefixedIdentifier() => target.prefix,
      _ => target,
    };
    return owner != target && isStateRead(owner) ? owner : null;
  }
}

// ---------------------------------------------------------------------------
// lucia_store_ref_not_top_level

/// `StoreRef(...)` created where it runs more than once (FR-76).
class StoreRefNotTopLevel extends AnalysisRule {
  /// Creates the rule.
  StoreRefNotTopLevel()
    : super(
        name: 'lucia_store_ref_not_top_level',
        description: 'A StoreRef must be a top-level or static final value.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_store_ref_not_top_level',
    'This StoreRef is created every time this code runs, so each one has '
        'its own store.',
    correctionMessage: 'Declare it once: a top-level or static final value.',
    severity: _warning,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _StoreRefVisitor(this, context.package?.root.path);
    registry
      ..addInstanceCreationExpression(this, visitor)
      ..addMethodInvocation(this, visitor);
  }
}

class _StoreRefVisitor extends SimpleAstVisitor<void> {
  _StoreRefVisitor(this.rule, this.packageRoot);
  final StoreRefNotTopLevel rule;

  /// The root folder of the analysed library's package, if known.
  final String? packageRoot;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (isClass(node.constructorName.type.element, 'StoreRef', 'lucia')) {
      _check(node);
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.target;
    if (node.methodName.name == 'family' &&
        target is SimpleIdentifier &&
        isClass(target.element, 'StoreRef', 'lucia')) {
      _check(node);
    }
  }

  void _check(Expression node) {
    // Lucia's own private constructors, and refs made per test on purpose.
    if (node is InstanceCreationExpression &&
        (node.constructorName.name?.name.startsWith('_') ?? false)) {
      return;
    }
    if (isTestFile(node, packageRoot: packageRoot)) return;
    if (node.thisOrAncestorOfType<FunctionBody>() != null) {
      rule.reportAtNode(node);
      return;
    }
    final field = node.thisOrAncestorOfType<FieldDeclaration>();
    if (field != null && !field.isStatic) rule.reportAtNode(node);
  }
}

// ---------------------------------------------------------------------------
// lucia_scope_read_outside_factory

/// `Scope.read()` in widget code, where it always throws (FR-76).
class ScopeReadOutsideFactory extends AnalysisRule {
  /// Creates the rule.
  ScopeReadOutsideFactory()
    : super(
        name: 'lucia_scope_read_outside_factory',
        description: 'Scope.read() works only inside a Scope create factory.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_scope_read_outside_factory',
    'Scope.read() only works inside a Scope(create: [...]) factory; here it '
        'throws.',
    correctionMessage: 'In widgets use context.of<T>() or ref.of(context).',
    severity: _warning,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _ScopeReadVisitor(this));
  }
}

class _ScopeReadVisitor extends SimpleAstVisitor<void> {
  _ScopeReadVisitor(this.rule);
  final ScopeReadOutsideFactory rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.target;
    if (node.methodName.name != 'read' ||
        target is! SimpleIdentifier ||
        !isClass(target.element, 'Scope', 'flutter_lucia')) {
      return;
    }
    for (AstNode? at = node.parent; at != null; at = at.parent) {
      if (_isCreateList(at)) return; // inside a factory: fine
      if (at is MethodDeclaration) {
        final owner = enclosingClass(at);
        if (isSubclassOf(owner, 'Widget', 'flutter') ||
            isSubclassOf(owner, 'State', 'flutter')) {
          rule.reportAtNode(node);
        }
        return;
      }
      if (at is FunctionDeclaration && at.parent is CompilationUnit) {
        // A top-level function that builds widgets.
        if (isTypeOf(at.returnType?.type, 'Widget', 'flutter')) {
          rule.reportAtNode(node);
        }
        return;
      }
    }
  }

  /// The list passed as `create:` to a `Scope`.
  static bool _isCreateList(AstNode node) {
    if (node is! ListLiteral) return false;
    final named = node.parent;
    if (named is! NamedArgument || named.name.lexeme != 'create') {
      return false;
    }
    final creation = named.parent?.parent;
    return creation is InstanceCreationExpression &&
        isClass(
          creation.constructorName.type.element,
          'Scope',
          'flutter_lucia',
        );
  }
}

// ---------------------------------------------------------------------------
// lucia_store_not_disposed

/// A store made in a `State` field and never disposed (FR-76).
class StoreNotDisposed extends AnalysisRule {
  /// Creates the rule.
  StoreNotDisposed()
    : super(
        name: 'lucia_store_not_disposed',
        description: 'Stores created by a State must be disposed by it.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_store_not_disposed',
    "'{0}' is created here but never disposed.",
    correctionMessage:
        "Call {0}.dispose() in dispose(), or let a Scope create it.",
    severity: _warning,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addClassDeclaration(this, _NotDisposedVisitor(this));
  }
}

class _NotDisposedVisitor extends SimpleAstVisitor<void> {
  _NotDisposedVisitor(this.rule);
  final StoreNotDisposed rule;

  static bool _createsDisposable(Expression? e) =>
      e is InstanceCreationExpression &&
      isTypeOf(e.staticType, 'Disposable', 'lucia');

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final element = node.declaredFragment?.element;
    if (!isSubclassOf(element, 'State', 'flutter')) return;
    final body = node.body;
    final members = body is BlockClassBody ? body.members : <ClassMember>[];

    // Fields given a newly created store: at declaration or by assignment.
    final created = <Element, (AstNode, String)>{};
    for (final member in members) {
      if (member is FieldDeclaration && !member.isStatic) {
        for (final variable in member.fields.variables) {
          final field = variable.declaredFragment?.element;
          if (field != null && _createsDisposable(variable.initializer)) {
            created[field] = (variable, variable.name.lexeme);
          }
        }
      }
    }
    final assigned = _Assignments();
    node.accept(assigned);
    assigned.found.forEach((field, at) {
      created.putIfAbsent(field, () => (at, field.name ?? '?'));
    });
    if (created.isEmpty) return;

    // Fields disposed in dispose(), following this class's own methods
    // that dispose() calls.
    final methods = {
      for (final m in members)
        if (m is MethodDeclaration) m.declaredFragment?.element: m,
    };
    final disposed = _DisposeCalls();
    final visited = <MethodDeclaration>{};
    void visit(MethodDeclaration method) {
      if (!visited.add(method)) return;
      method.accept(disposed);
      for (final callee in disposed.takeCallees()) {
        final next = methods[callee];
        if (next != null) visit(next);
      }
    }

    for (final m in members) {
      if (m is MethodDeclaration && m.name.lexeme == 'dispose') visit(m);
    }
    created.forEach((field, info) {
      if (!disposed.fields.contains(field)) {
        rule.reportAtNode(info.$1, arguments: [info.$2]);
      }
    });
  }
}

/// `_field = Store()` / `this._field = Store()` assignments.
class _Assignments extends RecursiveAstVisitor<void> {
  final Map<Element, AstNode> found = {};

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final field = fieldOf(node.writeElement);
    if (field is FieldElement &&
        !field.isStatic &&
        _NotDisposedVisitor._createsDisposable(node.rightHandSide)) {
      found.putIfAbsent(field, () => node);
    }
    super.visitAssignmentExpression(node);
  }
}

/// Fields in `x.dispose()`, `x?.dispose()`, `this.x.dispose()`,
/// `x..dispose()`; and plain calls to this class's methods.
class _DisposeCalls extends RecursiveAstVisitor<void> {
  final Set<Element> fields = {};
  final List<Element> _callees = [];

  List<Element> takeCallees() {
    final list = List.of(_callees);
    _callees.clear();
    return list;
  }

  static Element? _fieldIn(Expression? target) => switch (target) {
    SimpleIdentifier() => fieldOf(target.element),
    PropertyAccess(:final propertyName) => fieldOf(propertyName.element),
    PrefixedIdentifier(:final identifier) => fieldOf(identifier.element),
    _ => null,
  };

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'dispose') {
      final field = _fieldIn(node.realTarget);
      if (field != null) fields.add(field);
    } else if (node.target == null || node.target is ThisExpression) {
      final callee = node.methodName.element;
      if (callee != null) _callees.add(callee);
    }
    super.visitMethodInvocation(node);
  }
}

// ---------------------------------------------------------------------------
// lucia_change_outside_action (opt-in)

/// The static form of `Lucia.actionRule = ActionRule.required` (FR-75,
/// FR-76).
class ChangeOutsideAction extends AnalysisRule {
  /// Creates the rule.
  ChangeOutsideAction()
    : super(
        name: 'lucia_change_outside_action',
        description: 'Store changes must happen inside action(...).',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_change_outside_action',
    "'{0}' changes state outside an action.",
    correctionMessage: "Wrap it: action('{1}', () => ...).",
    severity: _warning,
  );

  /// Store methods that change state.
  static const changes = {'set', 'update', 'load'};

  /// Store task helpers.
  static const tasks = {
    'droppable', 'restartable', 'sequential', 'debounced', 'throttled', //
  };

  /// Calls whose bodies may change state.
  static const allowedWrappers = {'action', 'effect', 'once'};

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _OutsideActionVisitor(this));
  }
}

class _OutsideActionVisitor extends SimpleAstVisitor<void> {
  _OutsideActionVisitor(this.rule);
  final ChangeOutsideAction rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    final isChange = ChangeOutsideAction.changes.contains(name);
    final isTask = ChangeOutsideAction.tasks.contains(name);
    if (!isChange && !isTask) return;
    final target = node.target;
    if (target != null && target is! ThisExpression) return;
    final declaredIn = node.methodName.element?.enclosingElement;
    if (!isStoreType(declaredIn)) return;

    String? method;
    for (AstNode? at = node.parent; at != null; at = at.parent) {
      if (at is FunctionExpression) {
        final call = at.parent?.parent;
        if (call is MethodInvocation) {
          final wrapper = call.methodName.name;
          if (ChangeOutsideAction.allowedWrappers.contains(wrapper)) return;
          // A change inside a task body: the task call is reported instead.
          if (isChange && ChangeOutsideAction.tasks.contains(wrapper)) return;
        }
      }
      if (at is MethodDeclaration) {
        // `action('save', _save)`: `_save` always runs inside the action.
        if (_isTornOffIntoWrapper(at, isChange: isChange)) return;
        method = at.name.lexeme;
        break;
      }
      if (at is ConstructorDeclaration) {
        method = '<init>';
        break;
      }
    }
    if (method == null) return;
    rule.reportAtNode(node.methodName, arguments: [name, method]);
  }

  /// Whether [method] is private, is passed as a tear-off to `action` /
  /// `effect` / `once` (or, for a change, to a task helper, which is
  /// reported itself), and is used nowhere else in its file: every
  /// reference to it is such a tear-off. A direct call (`_save()`), a
  /// tear-off handed to anything else (`stream.listen(_save)`) or stored
  /// (`final f = _save;`) runs it outside the action. A public method, or
  /// one in a library with parts, may be called where this cannot see.
  static bool _isTornOffIntoWrapper(
    MethodDeclaration method, {
    required bool isChange,
  }) {
    final element = method.declaredFragment?.element;
    if (element == null || method.isStatic || !element.isPrivate) {
      return false;
    }
    final unit = method.thisOrAncestorOfType<CompilationUnit>();
    if (unit == null ||
        unit.directives.any(
          (d) => d is PartDirective || d is PartOfDirective,
        )) {
      return false;
    }
    final finder = _TearOffFinder(element, isChange: isChange);
    unit.accept(finder);
    return finder.found && !finder.otherUse;
  }
}

class _TearOffFinder extends RecursiveAstVisitor<void> {
  _TearOffFinder(this.method, {required this.isChange});
  final Element method;
  final bool isChange;

  /// A tear-off passed to a wrapper was seen.
  bool found = false;

  /// Any other reference was seen.
  bool otherUse = false;

  // `/// Runs [_save].`: a doc comment reference is not a use.
  @override
  void visitComment(Comment node) {}

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.element != method) return;
    if (_isWrapperTearOff(node)) {
      found = true;
    } else {
      otherUse = true;
    }
  }

  bool _isWrapperTearOff(SimpleIdentifier node) {
    AstNode argument = node;
    final parent = node.parent;
    if (parent is MethodInvocation && parent.methodName == node) return false;
    if (parent is PropertyAccess && parent.propertyName == node) {
      if (parent.target is! ThisExpression) return false;
      argument = parent;
    } else if (parent is PrefixedIdentifier) {
      return false;
    }
    var holder = argument.parent;
    if (holder is NamedArgument) holder = holder.parent;
    if (holder is! ArgumentList) return false;
    final call = holder.parent;
    if (call is! MethodInvocation) return false;
    final target = call.target;
    if (target != null && target is! ThisExpression) return false;
    final wrapper = call.methodName.name;
    return ChangeOutsideAction.allowedWrappers.contains(wrapper) ||
        (isChange && ChangeOutsideAction.tasks.contains(wrapper));
  }
}

// ---------------------------------------------------------------------------
// lucia_protected_member

/// A member marked with Lucia's `@protected` used outside the class that
/// declares it and its subtypes: the same check, with the same rules, as
/// the analyzer's `invalid_use_of_protected_member` for `package:meta`.
///
/// A use is allowed:
/// - in the library that declares the member;
/// - anywhere inside the declaration of a class or mixin that is, or is a
///   subtype of, the declaring class (through `extends`, `with`,
///   `implements` or a mixin's `on`), on any receiver, in static members
///   too.
///
/// Everywhere else it is reported, including in extensions, enums and
/// extension types (even on the declaring class) and in test files.
/// Operators used as operators (`a + b`, `a[i]`) and doc comment
/// references are not checked, as with the analyzer.
class ProtectedMember extends AnalysisRule {
  /// Creates the rule.
  ProtectedMember()
    : super(
        name: 'lucia_protected_member',
        description:
            "A member marked @protected is used outside its class's "
            'subclasses.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_protected_member',
    "The member '{0}' can only be used within instance members of "
        "subclasses of '{1}'.",
    correctionMessage:
        'Call it from a subclass of {1}, or use a public member instead.',
    severity: _warning,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _ProtectedMemberVisitor(this, context.libraryElement);
    registry
      ..addSimpleIdentifier(this, visitor)
      ..addPatternField(this, visitor);
  }
}

class _ProtectedMemberVisitor extends SimpleAstVisitor<void> {
  _ProtectedMemberVisitor(this.rule, this.library);
  final ProtectedMember rule;

  /// The library being analysed.
  final LibraryElement? library;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.inDeclarationContext()) return;
    if (node.thisOrAncestorOfType<CommentReference>() != null) return;
    if (node.parent is HideCombinator) return;
    for (final element in _elementsOf(node)) {
      if (_check(
        node,
        element,
        (owner) => rule.reportAtNode(node, arguments: [node.name, owner]),
      )) {
        return;
      }
    }
  }

  @override
  void visitPatternField(PatternField node) {
    final element = node.element;
    final name = node.name?.name;
    _check(node, element, (owner) {
      final arguments = [node.effectiveName ?? element!.displayName, owner];
      if (name != null) {
        rule.reportAtToken(name, arguments: arguments);
      } else {
        rule.reportAtNode(node.pattern, arguments: arguments);
      }
    });
  }

  /// Reports through [report] when [element] is a Lucia-protected member
  /// used where it is not allowed. Returns whether it reported.
  bool _check(
    AstNode node,
    Element? element,
    void Function(String owner) report,
  ) {
    if (!isLuciaProtectedMember(element)) return false;
    final member = element!.baseElement;
    if (library != null && member.library == library) return false;
    final definingClass = luciaProtectedOwner(member);
    if (definingClass == null || _inSubtypeOf(node, definingClass)) {
      return false;
    }
    report(definingClass.displayName);
    return true;
  }

  /// The elements [node] reads or writes: for the target of an assignment
  /// or `++`/`--`, both the getter and the setter.
  static Iterable<Element?> _elementsOf(SimpleIdentifier node) sync* {
    final parent = node.parent;
    final Expression target = switch (parent) {
      PrefixedIdentifier(:final identifier) when identifier == node => parent,
      PropertyAccess(:final propertyName) when propertyName == node => parent,
      _ => node,
    };
    final assignment = target.parent;
    final isTarget = switch (assignment) {
      AssignmentExpression(:final leftHandSide) => leftHandSide == target,
      PrefixExpression(:final operand) => operand == target,
      PostfixExpression(:final operand) => operand == target,
      _ => false,
    };
    if (isTarget && assignment is CompoundAssignmentExpression) {
      yield assignment.writeElement;
      yield assignment.readElement;
    }
    yield node.element;
  }

  /// Whether [node] is inside a class or mixin declaration whose type is,
  /// or is a subtype of, [definingClass].
  static bool _inSubtypeOf(AstNode node, InterfaceElement definingClass) {
    final declaration = node.thisOrAncestorMatching(
      (n) => n is ClassDeclaration || n is MixinDeclaration,
    );
    final InterfaceElement? enclosing = switch (declaration) {
      ClassDeclaration() => declaration.declaredFragment?.element,
      MixinDeclaration() => declaration.declaredFragment?.element,
      _ => null,
    };
    return enclosing != null &&
        enclosing.thisType.asInstanceOf(definingClass) != null;
  }
}

const _info = DiagnosticSeverity.INFO;

// ---------------------------------------------------------------------------
// lucia_derived_returns_view

/// `Derived(() => items.state)` / `Derived(() => items)` on a collection
/// cell: the derived value is the same live object every time, so it never
/// looks changed and its listeners are never told.
class DerivedReturnsView extends AnalysisRule {
  /// Creates the rule.
  DerivedReturnsView()
    : super(
        name: 'lucia_derived_returns_view',
        description:
            'A Derived must not return a collection cell or its live view.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_derived_returns_view',
    'This Derived returns the live {0} of a collection cell: it is the same '
        'object every time, so the Derived never looks changed.',
    correctionMessage:
        'Return a copy ({1}) or a value computed from it, such as a length '
        'or a filtered list.',
    severity: _warning,
  );

  /// The copy that fixes each kind of collection.
  static String copyHint(String kind) => switch (kind) {
    'list' => '.toList()',
    'set' => '.toSet()',
    _ => 'Map.of(...)',
  };

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addInstanceCreationExpression(this, _DerivedViewVisitor(this));
  }

  /// The returned expression [node] (or one of its ancestors) that this
  /// rule flags, with its kind; used by the quick fix.
  static (Expression, String)? flagged(AstNode node) {
    for (AstNode? at = node; at is Expression; at = at.parent) {
      final kind = liveCellKind(at);
      if (kind == null) continue;
      final parent = at.parent;
      if (parent is ExpressionFunctionBody || parent is ReturnStatement) {
        return (at, kind);
      }
    }
    return null;
  }
}

class _DerivedViewVisitor extends SimpleAstVisitor<void> {
  _DerivedViewVisitor(this.rule);
  final DerivedReturnsView rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (!isClass(node.constructorName.type.element, 'Derived', 'lucia')) {
      return;
    }
    final arguments = node.argumentList.arguments.whereType<Expression>();
    if (arguments.isEmpty) return;
    final compute = arguments.first;
    if (compute is! FunctionExpression) return;
    for (final value in returnedExpressions(compute.body)) {
      final kind = liveCellKind(value);
      if (kind == null) continue;
      final what = cellKindOf(value.unParenthesized.staticType) != null
          ? 'cell'
          : 'view';
      rule.reportAtNode(
        value,
        arguments: [what, DerivedReturnsView.copyHint(kind)],
      );
    }
  }
}

// ---------------------------------------------------------------------------
// lucia_collection_self_alias

/// `items.addAll(items)`, `items.insertAll(0, items.state)` and the like on
/// a `ListCell`: the source is the list being changed, so the copy loops
/// over a list that grows (or shifts) under it.
class CollectionSelfAlias extends AnalysisRule {
  /// Creates the rule.
  CollectionSelfAlias()
    : super(
        name: 'lucia_collection_self_alias',
        description:
            "A ListCell bulk change must not read from the same "
            'cell.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_collection_self_alias',
    "'{0}' reads from the same ListCell it changes.",
    correctionMessage: 'Pass a copy: {1}.toList().',
    severity: _warning,
  );

  /// The bulk changes and the position of their source argument.
  static const sources = {
    'addAll': 0,
    'insertAll': 1,
    'setAll': 1,
    'setRange': 2,
    'replaceRange': 2,
  };

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _SelfAliasVisitor(this));
  }
}

class _SelfAliasVisitor extends SimpleAstVisitor<void> {
  _SelfAliasVisitor(this.rule);
  final CollectionSelfAlias rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final index = CollectionSelfAlias.sources[node.methodName.name];
    if (index == null) return;
    final target = node.realTarget;
    if (target == null || cellKindOf(target.staticType) != 'list') return;
    final positional = node.argumentList.arguments
        .whereType<Expression>()
        .toList();
    if (positional.length <= index) return;
    final source = positional[index];
    if (liveCellKind(source) != 'list') return;
    if (!sameReference(cellOwner(source), target)) return;
    rule.reportAtNode(
      source,
      arguments: [node.methodName.name, source.toSource()],
    );
  }
}

// ---------------------------------------------------------------------------
// lucia_async_cell_unawaited_in_test (info)

/// In a test, `cell.load(...)` / `reload()` not awaited (nor pumped) before
/// an `expect` on that cell: the expect sees the loading state.
class AsyncCellUnawaitedInTest extends AnalysisRule {
  /// Creates the rule.
  AsyncCellUnawaitedInTest()
    : super(
        name: 'lucia_async_cell_unawaited_in_test',
        description:
            'In tests, await an async load before expecting its result.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_async_cell_unawaited_in_test',
    "'{0}' is not awaited before the test checks '{1}', so it still sees "
        'the loading state.',
    correctionMessage:
        "Write 'await {1}.{0}(...)', or pump / pumpAndSettle before expect.",
    severity: _info,
  );

  /// The async store calls this rule follows.
  static const loads = {'load', 'reload', 'loadDebounced'};

  /// Calls that let pending async work finish (fakeAsync, widget tests).
  static const settles = {
    'pump', 'pumpAndSettle', 'elapse', 'flushMicrotasks', 'flushTimers', //
    'runAsync', 'idle', 'pumpEventQueue',
  };

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(
      this,
      _UnawaitedLoadVisitor(this, context.package?.root.path),
    );
  }
}

class _UnawaitedLoadVisitor extends SimpleAstVisitor<void> {
  _UnawaitedLoadVisitor(this.rule, this.packageRoot);
  final AsyncCellUnawaitedInTest rule;
  final String? packageRoot;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (!AsyncCellUnawaitedInTest.loads.contains(node.methodName.name)) {
      return;
    }
    final target = node.realTarget;
    if (target == null) return;
    final declaredIn = node.methodName.element?.enclosingElement;
    if (!isSubclassOf(declaredIn, 'AsyncStore', 'lucia')) return;
    final statement = node.parent;
    if (statement is! ExpressionStatement) return; // awaited, kept, passed
    final block = statement.parent;
    if (block is! Block) return;
    if (!isTestFile(node, packageRoot: packageRoot)) return;

    final receiver = target.toSource();
    final after = block.statements.skip(
      block.statements.indexOf(statement) + 1,
    );
    for (final next in after) {
      final scan = _Settles(receiver);
      next.accept(scan);
      if (scan.settled) return;
      if (scan.expectsReceiver) {
        rule.reportAtNode(node, arguments: [node.methodName.name, receiver]);
        return;
      }
    }
  }
}

/// Whether a statement awaits or settles async work, or expects on
/// [receiver] (not on its loading state).
class _Settles extends RecursiveAstVisitor<void> {
  _Settles(this.receiver);
  final String receiver;
  bool settled = false;
  bool expectsReceiver = false;

  @override
  void visitAwaitExpression(AwaitExpression node) => settled = true;

  @override
  void visitFunctionExpression(FunctionExpression node) {} // runs later

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (AsyncCellUnawaitedInTest.settles.contains(name)) settled = true;
    if (name == 'expect' || name == 'expectLater') {
      final text = node.argumentList.toSource();
      if (_mentions(text, receiver) &&
          !text.toLowerCase().contains('loading')) {
        expectsReceiver = true;
      }
    }
    super.visitMethodInvocation(node);
  }

  static bool _mentions(String text, String name) =>
      RegExp('(^|[^A-Za-z0-9_\$])${RegExp.escape(name)}(?![A-Za-z0-9_\$])')
          .hasMatch(text);
}

// ---------------------------------------------------------------------------
// lucia_scope_create_instance

/// `Scope(create: [() => ref.instance])` or `() => existingStore`: the
/// Scope disposes what its factories return, so it disposes a store it
/// does not own.
class ScopeCreateInstance extends AnalysisRule {
  /// Creates the rule.
  ScopeCreateInstance()
    : super(
        name: 'lucia_scope_create_instance',
        description: 'A Scope create factory must create a new object.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_scope_create_instance',
    'This factory returns an existing store; the Scope will dispose it when '
        'it goes away, though it does not own it.',
    correctionMessage:
        'Create a new one here, or provide the existing one with '
        'Scope.value(values: [...]), which never disposes it.',
    severity: _warning,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _ScopeCreateVisitor(this);
    registry
      ..addInstanceCreationExpression(this, visitor)
      ..addMethodInvocation(this, visitor);
  }
}

class _ScopeCreateVisitor extends SimpleAstVisitor<void> {
  _ScopeCreateVisitor(this.rule);
  final ScopeCreateInstance rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final name = node.constructorName;
    if (name.name != null ||
        !isClass(name.type.element, 'Scope', 'flutter_lucia')) {
      return;
    }
    for (final argument in node.argumentList.arguments) {
      if (argument is NamedArgument && argument.name.lexeme == 'create') {
        final list = argument.argumentExpression;
        if (list is ListLiteral) {
          for (final element in list.elements) {
            if (element is Expression) _checkFactory(element);
          }
        }
      }
    }
  }

  /// `Scope.watch(() => existing, builder)`.
  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.target;
    if (node.methodName.name != 'watch' ||
        target is! SimpleIdentifier ||
        !isClass(target.element, 'Scope', 'flutter_lucia')) {
      return;
    }
    final arguments = node.argumentList.arguments.whereType<Expression>();
    if (arguments.isNotEmpty) _checkFactory(arguments.first);
  }

  void _checkFactory(Expression factory) {
    if (factory is! FunctionExpression) return;
    if (factory.parameters?.parameters.isNotEmpty ?? false) return;
    for (final value in returnedExpressions(factory.body)) {
      if (_existing(value.unParenthesized)) rule.reportAtNode(value);
    }
  }

  /// `ref.instance`, `ref.read()`, `family(key).instance`, or a variable,
  /// parameter or field holding a store.
  static bool _existing(Expression value) {
    if (!isTypeOf(value.staticType, 'Disposable', 'lucia')) return false;
    switch (value) {
      case MethodInvocation(:final methodName, :final realTarget)
          when methodName.name == 'read' && realTarget != null:
        return _isRef(realTarget.staticType);
      case PropertyAccess(:final propertyName, :final realTarget)
          when propertyName.name == 'instance':
        return _isRef(realTarget.staticType);
      case PrefixedIdentifier(:final identifier, :final prefix)
          when identifier.name == 'instance' && _isRef(prefix.staticType):
        return true;
      default:
        return _isStoredValue(value);
    }
  }

  static bool _isRef(DartType? type) => isTypeOf(type, 'StoreRef', 'lucia');

  /// A local variable, parameter or real field (not a computed getter).
  static bool _isStoredValue(Expression value) {
    final SimpleIdentifier? id = switch (value) {
      SimpleIdentifier() => value,
      PrefixedIdentifier() => value.identifier,
      PropertyAccess() => value.propertyName,
      _ => null,
    };
    final element = id?.element;
    if (element is LocalVariableElement || element is FormalParameterElement) {
      return true;
    }
    if (element is PropertyAccessorElement) {
      final variable = element.variable;
      return !variable.isOriginGetterSetter;
    }
    return false;
  }
}

// ---------------------------------------------------------------------------
// lucia_debounce_without_dispose (info)

/// A `State` that debounces a Lucia store call with its own `Timer`
/// (`_t?.cancel(); _t = Timer(d, () => store.search(q))`), instead of the
/// built-in `AsyncCell.loadDebounced` / `Store.debounced`, which also stop
/// with the store.
class DebounceWithoutDispose extends AnalysisRule {
  /// Creates the rule.
  DebounceWithoutDispose()
    : super(
        name: 'lucia_debounce_without_dispose',
        description: "Use Lucia's built-in debounce instead of a Timer.",
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_debounce_without_dispose',
    'This Timer debounces a Lucia store call by hand.',
    correctionMessage:
        'Use the built-in: AsyncCell.loadDebounced(wait, fetch) or '
        "debounced(key, wait, body) in the store; it keeps the latest call "
        'and stops when the store is disposed.',
    severity: _info,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addInstanceCreationExpression(this, _DebounceVisitor(this));
  }
}

class _DebounceVisitor extends SimpleAstVisitor<void> {
  _DebounceVisitor(this.rule);
  final DebounceWithoutDispose rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final name = node.constructorName;
    if (name.name != null ||
        !isDartClass(name.type.element, 'Timer', 'async')) {
      return;
    }
    // `_field = Timer(...)`: kept so that the next call can cancel it.
    final assignment = node.parent;
    if (assignment is! AssignmentExpression ||
        assignment.rightHandSide != node) {
      return;
    }
    final field = fieldOf(assignment.writeElement);
    if (field is! FieldElement) return;
    final owner = node.thisOrAncestorOfType<ClassDeclaration>();
    if (owner == null ||
        !isSubclassOf(owner.declaredFragment?.element, 'State', 'flutter')) {
      return;
    }
    final arguments = node.argumentList.arguments
        .whereType<Expression>()
        .toList();
    if (arguments.length < 2) return;
    final callback = arguments[1];
    if (!_callsStore(callback)) return;
    final cancels = _Cancels(field);
    owner.accept(cancels);
    if (!cancels.found) return;
    rule.reportAtNode(node);
  }

  static bool _callsStore(Expression callback) {
    if (callback is FunctionExpression) {
      final calls = _StoreCalls();
      callback.body.accept(calls);
      return calls.found;
    }
    // A tear-off: `Timer(d, store.search)`.
    final SimpleIdentifier? id = switch (callback) {
      PrefixedIdentifier() => callback.identifier,
      PropertyAccess() => callback.propertyName,
      _ => null,
    };
    return id != null && isStoreType(id.element?.enclosingElement);
  }
}

class _StoreCalls extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.realTarget != null &&
        isStoreType(node.methodName.element?.enclosingElement)) {
      found = true;
    }
    super.visitMethodInvocation(node);
  }
}

/// Whether `field.cancel()` / `field?.cancel()` appears.
class _Cancels extends RecursiveAstVisitor<void> {
  _Cancels(this.field);
  final Element field;
  bool found = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'cancel') {
      final target = node.realTarget;
      final SimpleIdentifier? id = switch (target) {
        SimpleIdentifier() => target,
        PropertyAccess() => target.propertyName,
        PrefixedIdentifier() => target.identifier,
        _ => null,
      };
      if (id != null && fieldOf(id.element) == field) found = true;
    }
    super.visitMethodInvocation(node);
  }
}
