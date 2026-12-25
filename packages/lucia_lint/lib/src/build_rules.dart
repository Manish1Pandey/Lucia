// Beginner-mistake rules for widget `build` methods. Each message is plain
// words: what is wrong, then what to do.
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

import 'rules.dart' show StateMutated;
import 'types.dart';

const _warning = DiagnosticSeverity.WARNING;

// ---------------------------------------------------------------------------
// Where a node sits inside a widget's `build` method

/// A node inside a widget's `build` method: the method, and the closures
/// between the node and it (innermost first).
class BuildSite {
  /// Creates the description.
  BuildSite(this.method, this.closures, this.inLocalFunction);

  /// The `build` method of a `StatelessWidget` or `State`.
  final MethodDeclaration method;

  /// The function expressions between the node and [method].
  final List<FunctionExpression> closures;

  /// Whether a local function declaration lies in between.
  final bool inLocalFunction;

  /// Whether everything in between runs while the widget is built: no
  /// closure is a callback (`onPressed`), a factory (`create: [...]`) or
  /// anything else that runs later or elsewhere. A closure that returns a
  /// widget (`Builder`, `itemBuilder`, `Watch`) does run while building.
  bool get runsWhileBuilding =>
      !inLocalFunction && closures.every(_returnsWidget);
}

/// The `build` method of a widget or `State` that contains [node], and what
/// lies between. Null when [node] is not inside one, or is in a test file.
BuildSite? buildSiteOf(AstNode node) {
  if (isTestFile(node)) return null;
  final closures = <FunctionExpression>[];
  var local = false;
  for (AstNode? at = node.parent; at != null; at = at.parent) {
    if (at is FunctionExpression) {
      closures.add(at);
    } else if (at is FunctionDeclarationStatement) {
      local = true;
    } else if (at is MethodDeclaration) {
      if (at.name.lexeme != 'build' || at.isStatic) return null;
      final owner = enclosingClass(at);
      if (!isSubclassOf(owner, 'Widget', 'flutter') &&
          !isSubclassOf(owner, 'State', 'flutter')) {
        return null;
      }
      return BuildSite(at, closures, local);
    } else if (at is FunctionDeclaration && at.parent is CompilationUnit) {
      return null;
    }
  }
  return null;
}

bool _returnsWidget(FunctionExpression closure) {
  final body = closure.body;
  if (body.isAsynchronous || body.isGenerator) return false;
  final type = closure.declaredFragment?.element.returnType;
  return isTypeOf(type, 'Widget', 'flutter');
}

/// The call a closure is an argument of, and the name of its parameter
/// when it is passed by name.
(AstNode?, String?) _callOf(FunctionExpression closure) {
  AstNode? parent = closure.parent;
  String? name;
  if (parent is NamedArgument) {
    name = parent.name.lexeme;
    parent = parent.parent;
  }
  if (parent is ArgumentList) return (parent.parent, name);
  return (null, null);
}

/// Whether the reads in [closure] are tracked: it is the builder of
/// `Watch` / `Scope.watch`, the `watch:` of `React`, the body of `Derived`
/// or `Effect`, or a `select(...)` / `effect(...)` argument.
bool _isTrackedClosure(FunctionExpression closure) {
  final (call, name) = _callOf(closure);
  if (call is InstanceCreationExpression) {
    final type = call.constructorName.type.element;
    if (isClass(type, 'Watch', 'flutter_lucia')) return true;
    if (isClass(type, 'React', 'flutter_lucia')) return name == 'watch';
    return isClass(type, 'Derived', 'lucia') ||
        isClass(type, 'Effect', 'lucia');
  }
  if (call is MethodInvocation) {
    final method = call.methodName.name;
    final owner = call.methodName.element?.enclosingElement;
    if (method == 'watch') {
      // `Scope.watch(create, builder)`: only the builder is tracked.
      final target = call.target;
      return target is SimpleIdentifier &&
          isClass(target.element, 'Scope', 'flutter_lucia') &&
          call.argumentList.arguments.indexOf(closure) == 1;
    }
    if (method == 'select') return isSubclassOf(owner, 'Readable', 'lucia');
    if (method == 'effect') return isStoreType(owner);
  }
  return false;
}

/// Whether the read at [site] is tracked: a tracked closure lies between
/// it and the build method, with no closure handed to a constructor in
/// between. `Watch((c) => Builder(builder: (c) => Text('${x.value}')))` is
/// not tracked: the `Builder` closure runs in the `Builder`'s own build,
/// after the `Watch` builder has returned. A closure handed to a method
/// (`items.mapIndexed(...)`, an app's own extension) is taken to run in
/// place, inside the tracked builder.
bool _insideTracked(BuildSite site) {
  for (final closure in site.closures) {
    if (_isTrackedClosure(closure)) return true;
    if (_storedByConstructor(closure)) return false;
  }
  return false;
}

/// Whether [closure] is handed to a constructor that keeps it to run later
/// or elsewhere (`Builder(builder: ...)`, `ListView.builder(itemBuilder:
/// ...)`, `SliverChildBuilderDelegate(...)`). `dart:core` constructors that
/// run it on the spot (`List.generate(...)`) do not count.
bool _storedByConstructor(FunctionExpression closure) {
  final (call, _) = _callOf(closure);
  return call is InstanceCreationExpression &&
      !_ReadVisitor._runsInPlace(closure);
}

/// Whether [node] is written to: the left side of an assignment, or the
/// operand of `++` / `--`.
bool _isWritten(AstNode node) {
  final parent = node.parent;
  if (parent is AssignmentExpression) return parent.leftHandSide == node;
  if (parent is PostfixExpression) {
    return parent.operand == node && _isIncrement(parent.operator);
  }
  if (parent is PrefixExpression) {
    return parent.operand == node && _isIncrement(parent.operator);
  }
  return false;
}

bool _isIncrement(Token operator) =>
    operator.type == TokenType.PLUS_PLUS ||
    operator.type == TokenType.MINUS_MINUS;

/// The identifier naming the member in `a.b` / `a.b` property accesses.
SimpleIdentifier? _memberOf(AstNode node) => switch (node) {
  PrefixedIdentifier() => node.identifier,
  PropertyAccess() => node.propertyName,
  _ => null,
};

Expression? _targetOf(AstNode node) => switch (node) {
  PrefixedIdentifier() => node.prefix,
  PropertyAccess() => node.realTarget,
  _ => null,
};

/// Whether [id] names `value` or `state` declared by a Lucia store.
bool _isStoreValueMember(SimpleIdentifier id) {
  if (id.name != 'value' && id.name != 'state') return false;
  final owner = id.element?.enclosingElement;
  return isSubclassOf(owner, 'Readable', 'lucia');
}

/// Whether [call] is `context.of<T>(...)` from flutter_lucia.
bool isContextOf(MethodInvocation call) {
  if (call.methodName.name != 'of') return false;
  final owner = call.methodName.element?.enclosingElement;
  return owner is ExtensionElement &&
      owner.name == 'LuciaContext' &&
      owner.library.uri.toString().startsWith('package:flutter_lucia/');
}

/// The widget-creating expression closest around [node] inside the build
/// method [m], which a quick fix can wrap.
InstanceCreationExpression? enclosingWidget(AstNode node, MethodDeclaration m) {
  for (AstNode? at = node.parent; at != null && at != m; at = at.parent) {
    if (at is InstanceCreationExpression &&
        isTypeOf(at.staticType, 'Widget', 'flutter')) {
      return at;
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// lucia_read_outside_watch

/// A store value read in `build` outside `Watch`: it is read once and the
/// screen never updates.
class ReadOutsideWatch extends AnalysisRule {
  /// Creates the rule.
  ReadOutsideWatch()
    : super(
        name: 'lucia_read_outside_watch',
        description: 'A store value read while building must be in a Watch.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_read_outside_watch',
    "This won't update the screen. Wrap it in Watch((context) => ...).",
    correctionMessage:
        'Watch rebuilds its widget every time a value it reads changes.',
    severity: _warning,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _ReadVisitor(this);
    registry
      ..addPrefixedIdentifier(this, visitor)
      ..addPropertyAccess(this, visitor)
      ..addMethodInvocation(this, visitor);
  }
}

class _ReadVisitor extends SimpleAstVisitor<void> {
  _ReadVisitor(this.rule);
  final ReadOutsideWatch rule;

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) => _check(node);

  @override
  void visitPropertyAccess(PropertyAccess node) => _check(node);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // `store.select(...)` outside Watch is not followed either.
    if (node.methodName.name != 'select') return;
    final owner = node.methodName.element?.enclosingElement;
    if (!isSubclassOf(owner, 'Readable', 'lucia')) return;
    _report(node);
  }

  void _check(Expression node) {
    final member = _memberOf(node);
    if (member == null || _isWritten(node)) return;
    if (_isStoreValueMember(member)) {
      _report(node);
      return;
    }
    // `context.of<Counter>().count`: a getter of a store read through the
    // context, which is not tracked either.
    final target = _targetOf(node)?.unParenthesized;
    if (target is! MethodInvocation || !isContextOf(target)) return;
    final element = member.element;
    if (element is! GetterElement ||
        !element.isOriginDeclaration ||
        !isSubclassOf(element.enclosingElement, 'Readable', 'lucia')) {
      return;
    }
    // A store handed on (`context.of<Cart>().items`) is not a value read.
    if (isTypeOf(member.staticType, 'Readable', 'lucia')) return;
    _report(node);
  }

  void _report(AstNode node) {
    final site = buildSiteOf(node);
    if (site == null || _insideTracked(site)) return;
    // A read in a callback or factory (onPressed, create: ...) is not part
    // of building.
    if (!site.runsWhileBuilding) return;
    if (_isInitialValue(node)) return;
    if (_trackedByWatchWidget(site)) return;
    rule.reportAtNode(node);
  }

  /// Whether [site] is in the `build` of a `WatchWidget`, or of the `State`
  /// of a `WatchStatefulWidget`, where every read is tracked. A builder
  /// closure handed to another widget (`Builder(builder: ...)`) runs in
  /// that widget's build, which is not tracked.
  static bool _trackedByWatchWidget(BuildSite site) {
    final owner = enclosingClass(site.method);
    if (owner == null) return false;
    var tracked = isSubclassOf(owner, 'WatchWidget', 'flutter_lucia');
    if (!tracked) {
      for (final type in [owner.thisType, ...owner.allSupertypes]) {
        if (isClass(type.element, 'State', 'flutter') &&
            type.typeArguments.length == 1 &&
            isTypeOf(
              type.typeArguments.single,
              'WatchStatefulWidget',
              'flutter_lucia',
            )) {
          tracked = true;
          break;
        }
      }
    }
    if (!tracked) return false;
    return site.closures.every(_runsInPlace);
  }

  /// Whether [closure] runs right where it stands, inside the tracked
  /// build: it is called on the spot, or handed to a `dart:core` collection
  /// helper (`items.map(...)`, `List.generate(...)`). A closure handed to
  /// anything else (a `Builder`, a `SliverChildBuilderDelegate`, a route)
  /// may run later, in another build or during layout, which is not
  /// tracked.
  static bool _runsInPlace(FunctionExpression closure) {
    if (closure.parent is FunctionExpressionInvocation) return true;
    final (call, _) = _callOf(closure);
    // Stored (`final b = (c) => ...;`) and handed on later, maybe to a
    // `Builder`: not known to run here.
    if (call == null) return false;
    final Element? callee = switch (call) {
      InstanceCreationExpression() => call.constructorName.type.element,
      MethodInvocation() => call.methodName.element?.enclosingElement,
      _ => null,
    };
    final uri = callee?.library?.uri;
    if (uri == null || uri.scheme != 'dart') return false;
    if (uri.path == 'core') return true;
    // `listCell.map(...)`: ListCell and SetCell mix in ListMixin and
    // SetMixin, whose `map`, `where`, ... live in dart:collection
    // (ListBase, SetBase). Accept those when they override a dart:core
    // member of the same name (an Iterable, List, Set or Map helper).
    if (uri.path != 'collection' ||
        call is! MethodInvocation ||
        callee is! InterfaceElement) {
      return false;
    }
    final name = call.methodName.name;
    return callee.allSupertypes.any((t) {
      final library = t.element.library.uri;
      return library.scheme == 'dart' &&
          library.path == 'core' &&
          t.element.getMethod(name) != null;
    });
  }

  /// `initialValue: search.query.value`: the widget reads it once on
  /// purpose, so nothing is expected to follow later changes.
  static bool _isInitialValue(AstNode node) {
    for (AstNode? at = node.parent; at != null; at = at.parent) {
      if (at is NamedArgument) return at.name.lexeme.startsWith('initial');
      if (at is Statement || at is FunctionExpression) return false;
    }
    return false;
  }
}

// ---------------------------------------------------------------------------
// lucia_change_during_build

/// A store changed while building: `x.value = 1`, `x.value++`, `set(...)`.
class ChangeDuringBuild extends AnalysisRule {
  /// Creates the rule.
  ChangeDuringBuild()
    : super(
        name: 'lucia_change_during_build',
        description: 'A store must not be changed while a widget builds.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_change_during_build',
    "Don't change state while building. Move it into onPressed or initState.",
    correctionMessage:
        'Building runs again and again, so the change would repeat.',
    severity: _warning,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _ChangeVisitor(this);
    registry
      ..addAssignmentExpression(this, visitor)
      ..addPostfixExpression(this, visitor)
      ..addPrefixExpression(this, visitor)
      ..addMethodInvocation(this, visitor);
  }
}

class _ChangeVisitor extends SimpleAstVisitor<void> {
  _ChangeVisitor(this.rule);
  final ChangeDuringBuild rule;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final left = node.leftHandSide;
    if (_isValueWrite(left, node.writeElement) || _isCellIndex(left)) {
      _report(node);
    }
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    if (_isIncrement(node.operator) &&
        _isValueWrite(node.operand, node.writeElement)) {
      _report(node);
    }
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    if (_isIncrement(node.operator) &&
        _isValueWrite(node.operand, node.writeElement)) {
      _report(node);
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    final owner = node.methodName.element?.enclosingElement;
    final target = node.realTarget;
    if (target == null) return;
    if (name == 'set' || name == 'update') {
      if (isStoreType(owner)) _report(node);
    } else if (StateMutated.mutators.contains(name) &&
        cellKindOf(target.staticType) != null) {
      _report(node);
    }
  }

  /// `x.value` where `x` is a store.
  bool _isValueWrite(Expression expression, Element? written) {
    final member = _memberOf(expression.unParenthesized);
    if (member == null || member.name != 'value') return false;
    final element = written ?? member.element;
    return isSubclassOf(element?.enclosingElement, 'Readable', 'lucia');
  }

  /// `items[0] = x` on a collection cell.
  bool _isCellIndex(Expression expression) =>
      expression is IndexExpression &&
      cellKindOf(expression.realTarget.staticType) != null;

  void _report(AstNode node) {
    final site = buildSiteOf(node);
    if (site == null || !site.runsWhileBuilding) return;
    rule.reportAtNode(node);
  }
}

// ---------------------------------------------------------------------------
// lucia_created_in_build

/// A store made inside `build`: it is made again, empty, on every rebuild.
class CreatedInBuild extends AnalysisRule {
  /// Creates the rule.
  CreatedInBuild()
    : super(
        name: 'lucia_created_in_build',
        description: 'A store created in build is recreated on every rebuild.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_created_in_build',
    'This is created again on every rebuild. Create it in '
        'Scope(create: ...) or as a field.',
    correctionMessage: 'A new store starts empty, so what it held is lost.',
    severity: _warning,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _CreatedVisitor(this);
    registry
      ..addInstanceCreationExpression(this, visitor)
      ..addPrefixedIdentifier(this, visitor)
      ..addPropertyAccess(this, visitor);
  }
}

class _CreatedVisitor extends SimpleAstVisitor<void> {
  _CreatedVisitor(this.rule);
  final CreatedInBuild rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (isTypeOf(node.staticType, 'Readable', 'lucia')) _report(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) => _cell(node);

  @override
  void visitPropertyAccess(PropertyAccess node) => _cell(node);

  /// `0.cell`, `''.cell`: a new `Cell`.
  void _cell(Expression node) {
    final member = _memberOf(node);
    if (member == null || member.name != 'cell') return;
    final owner = member.element?.enclosingElement;
    if (owner is ExtensionElement &&
        owner.name == 'CellOf' &&
        owner.library.uri.toString().startsWith('package:lucia/')) {
      _report(node);
    }
  }

  void _report(AstNode node) {
    final site = buildSiteOf(node);
    if (site == null || !site.runsWhileBuilding) return;
    if (_keptInField(node)) return;
    rule.reportAtNode(node);
  }

  /// `_cell ??= Cell(0)` and `_cell = Cell(0)`: stored in a field, so it
  /// is not made again.
  bool _keptInField(AstNode node) {
    final parent = node.parent;
    if (parent is! AssignmentExpression || parent.rightHandSide != node) {
      return false;
    }
    final written = parent.writeElement;
    return written is PropertyAccessorElement &&
        written.variable is FieldElement;
  }
}

// ---------------------------------------------------------------------------
// lucia_context_beside_scope

/// `context.of<X>()` in the same `build` that makes `Scope(create: [X.new])`:
/// that `context` is the one above the Scope.
class ContextBesideScope extends AnalysisRule {
  /// Creates the rule.
  ContextBesideScope()
    : super(
        name: 'lucia_context_beside_scope',
        description: 'context.of<T>() cannot see the Scope built next to it.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_context_beside_scope',
    'This widget is beside the Scope, not below it. Use Scope.watch or a '
        'Builder.',
    correctionMessage:
        'Read it with the context of a widget inside the Scope, for '
        'example Builder((context) => ...).',
    severity: _warning,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _BesideVisitor(this));
  }
}

class _BesideVisitor extends SimpleAstVisitor<void> {
  _BesideVisitor(this.rule);
  final ContextBesideScope rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (!isContextOf(node)) return;
    final site = buildSiteOf(node);
    if (site == null) return;
    final requested = node.staticType;
    if (requested is! InterfaceType || requested.isDartCoreObject) return;
    // Only the `context` the build method received: a closure's own
    // `context` parameter is a different, lower one.
    final target = node.realTarget;
    final buildContext = _contextParameter(site.method);
    if (target is! SimpleIdentifier ||
        buildContext == null ||
        target.element?.baseElement != buildContext.baseElement) {
      return;
    }
    final scopes = _ScopesIn();
    site.method.body.accept(scopes);
    for (final scope in scopes.found) {
      if (_isWithin(node, scope.factoryNodes)) {
        continue; // reading an ancestor's value to build this one
      }
      if (scope.provides.any((t) => _isSame(t, requested))) {
        rule.reportAtNode(node);
        return;
      }
    }
  }

  static FormalParameterElement? _contextParameter(MethodDeclaration method) {
    final parameters = method.parameters?.parameters;
    if (parameters == null || parameters.isEmpty) return null;
    return parameters.first.declaredFragment?.element;
  }

  static bool _isWithin(AstNode node, List<AstNode> parents) {
    for (AstNode? at = node; at != null; at = at.parent) {
      if (parents.contains(at)) return true;
    }
    return false;
  }

  static bool _isSame(InterfaceType provided, InterfaceType requested) =>
      provided.element == requested.element ||
      provided.allSupertypes.any((s) => s.element == requested.element);
}

/// A `Scope(create: [...])` or `Scope.watch(create, ...)`: the types it
/// makes and the factory expressions that make them.
class _ScopeInfo {
  _ScopeInfo(this.provides, this.factoryNodes);
  final List<InterfaceType> provides;
  final List<AstNode> factoryNodes;
}

class _ScopesIn extends RecursiveAstVisitor<void> {
  final List<_ScopeInfo> found = [];

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final name = node.constructorName;
    if (name.name == null &&
        isClass(name.type.element, 'Scope', 'flutter_lucia')) {
      for (final argument in node.argumentList.arguments) {
        if (argument is NamedArgument && argument.name.lexeme == 'create') {
          final list = argument.argumentExpression;
          if (list is ListLiteral) {
            final factories = list.elements.whereType<Expression>().toList();
            found.add(_ScopeInfo(_madeTypes(factories), [list]));
          }
        }
      }
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.target;
    if (node.methodName.name == 'watch' &&
        target is SimpleIdentifier &&
        isClass(target.element, 'Scope', 'flutter_lucia')) {
      final arguments = node.argumentList.arguments.whereType<Expression>();
      if (arguments.isNotEmpty) {
        found.add(_ScopeInfo(_madeTypes([arguments.first]), [arguments.first]));
      }
    }
    super.visitMethodInvocation(node);
  }

  static List<InterfaceType> _madeTypes(List<Expression> factories) => [
    for (final factory in factories)
      if (factory.staticType case FunctionType(:final returnType)
          when returnType is InterfaceType)
        returnType,
  ];
}

// ---------------------------------------------------------------------------
// lucia_prefer_watch_text

/// `Watch((context) => Text('${x.state}'))`: `WatchText` shows the same
/// string without rebuilding the widget on a change (it updates the shown
/// text in place), so each change costs less.
///
/// Reported only when the conversion keeps behaviour: the builder returns
/// a plain `Text` and nothing else; its other arguments are ones
/// `WatchText` takes, read no store and do not use the builder's
/// `context`.
class PreferWatchText extends AnalysisRule {
  /// Creates the rule.
  PreferWatchText()
    : super(
        name: 'lucia_prefer_watch_text',
        description: 'A Watch that only shows text can be a WatchText.',
      );

  /// The diagnostic this rule reports.
  static const code = LintCode(
    'lucia_prefer_watch_text',
    'This Watch only shows text. WatchText(() => ...) updates it faster.',
    correctionMessage:
        'WatchText changes the shown string in place instead of rebuilding '
        'the widget.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addInstanceCreationExpression(this, _WatchTextVisitor(this));
  }
}

/// What [watchTextParts] found in a `Watch` that can be a `WatchText`.
class WatchTextParts {
  WatchTextParts._(this.data, this.named);

  /// The string expression shown by the `Text`.
  final Expression data;

  /// The named arguments to keep: the `Text`'s, and the `Watch`'s `key`.
  final List<NamedArgument> named;
}

const _watchTextNamed = {
  'key',
  'style',
  'strutStyle',
  'textAlign',
  'textDirection',
  'locale',
  'softWrap',
  'overflow',
  'textScaler',
  'maxLines',
  'semanticsLabel',
  'textWidthBasis',
  'textHeightBehavior',
  'selectionColor',
};

/// The parts of [watch] that make up the same `WatchText`, or null when
/// [watch] is not a `Watch` whose builder only returns a convertible
/// `Text`.
WatchTextParts? watchTextParts(InstanceCreationExpression watch) {
  if (!isClass(watch.constructorName.type.element, 'Watch', 'flutter_lucia') ||
      watch.constructorName.name != null) {
    return null;
  }
  final arguments = watch.argumentList.arguments;
  final builder = arguments.whereType<FunctionExpression>().firstOrNull;
  if (builder == null) return null;
  final named = <NamedArgument>[];
  for (final argument in arguments) {
    if (identical(argument, builder)) continue;
    if (argument is NamedArgument && argument.name.lexeme == 'key') {
      named.add(argument);
    } else {
      return null;
    }
  }
  final text = switch (builder.body) {
    ExpressionFunctionBody(:final expression) => expression,
    BlockFunctionBody(:final block)
        when block.statements.length == 1 &&
            block.statements.single is ReturnStatement =>
      (block.statements.single as ReturnStatement).expression,
    _ => null,
  }?.unParenthesized;
  if (text is! InstanceCreationExpression ||
      text.constructorName.name != null ||
      !isClass(text.constructorName.type.element, 'Text', 'flutter')) {
    return null;
  }
  final context =
      builder.parameters?.parameters.firstOrNull?.declaredFragment?.element;
  Expression? data;
  for (final argument in text.argumentList.arguments) {
    if (argument is NamedArgument) {
      final name = argument.name.lexeme;
      if (!_watchTextNamed.contains(name)) return null;
      if (name == 'key' && named.isNotEmpty) return null;
      // Outside the builder these are read once: a store read or the
      // builder's context there would change what they mean.
      if (_readsStoreOrUses(argument.argumentExpression, context)) return null;
      named.add(argument);
    } else if (data == null && argument is Expression) {
      data = argument;
    } else {
      return null;
    }
  }
  if (data == null || _uses(data, context)) return null;
  return WatchTextParts._(data, named);
}

bool _readsStoreOrUses(Expression expression, Element? context) {
  final finder = _ReadFinder(context)..visit(expression);
  return finder.found;
}

bool _uses(Expression expression, Element? context) {
  if (context == null) return false;
  final finder = _ReadFinder(context, storeReads: false)..visit(expression);
  return finder.found;
}

class _ReadFinder extends RecursiveAstVisitor<void> {
  _ReadFinder(this.context, {this.storeReads = true});
  final Element? context;
  final bool storeReads;
  bool found = false;

  void visit(AstNode node) => node.accept(this);

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (context != null && node.element == context) found = true;
    if (storeReads && (_isStoreValueMember(node) || _isStoreMember(node))) {
      found = true;
    }
  }

  /// A getter or method declared on a store (`looks.style`,
  /// `store.colorFor(x)`) may read its state, and a store handed on
  /// (`styleOf(looks)`) may be read by the callee: both are tracked inside
  /// `Watch` but not outside it.
  static bool _isStoreMember(SimpleIdentifier node) {
    final element = node.element;
    if (element is ExecutableElement &&
        !element.isStatic &&
        isSubclassOf(element.enclosingElement, 'Readable', 'lucia')) {
      return true;
    }
    return isTypeOf(node.staticType, 'Readable', 'lucia');
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (storeReads && node.methodName.name == 'select') {
      final owner = node.methodName.element?.enclosingElement;
      if (isSubclassOf(owner, 'Readable', 'lucia')) found = true;
    }
    super.visitMethodInvocation(node);
  }
}

class _WatchTextVisitor extends SimpleAstVisitor<void> {
  _WatchTextVisitor(this.rule);
  final PreferWatchText rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (isTestFile(node)) return;
    if (watchTextParts(node) == null) return;
    rule.reportAtNode(node.constructorName);
  }
}
