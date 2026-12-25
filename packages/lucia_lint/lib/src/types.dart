import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// Whether [element] is the class [name] declared in package [package]
/// (any library of it, such as `package:lucia/src/core.dart`).
bool isClass(Element? element, String name, String package) {
  if (element is! InterfaceElement || element.name != name) return false;
  return element.library.uri.toString().startsWith('package:$package/');
}

/// Whether [element] is, or is a subtype of, the class [name] from
/// [package].
bool isSubclassOf(Element? element, String name, String package) {
  if (element is! InterfaceElement) return false;
  if (isClass(element, name, package)) return true;
  return element.allSupertypes.any((t) => isClass(t.element, name, package));
}

/// Whether [type] is, or is a subtype of, the class [name] from [package].
bool isTypeOf(DartType? type, String name, String package) =>
    type is InterfaceType && isSubclassOf(type.element, name, package);

/// The class whose body contains [node], if any.
InterfaceElement? enclosingClass(AstNode node) =>
    node.thisOrAncestorOfType<ClassDeclaration>()?.declaredFragment?.element;

/// Whether [expression] reads `state` or `peek` of a Lucia `Readable`
/// (`state`, `this.state`, `store.state`).
bool isStateRead(Expression? expression) {
  final SimpleIdentifier? name = switch (expression) {
    SimpleIdentifier() => expression,
    PropertyAccess() => expression.propertyName,
    PrefixedIdentifier() => expression.identifier,
    _ => null,
  };
  if (name == null || (name.name != 'state' && name.name != 'peek')) {
    return false;
  }
  final owner = name.element?.enclosingElement;
  return isSubclassOf(owner, 'Readable', 'lucia');
}

/// Whether [state], a [isStateRead] expression, reads a collection cell's
/// read-only view (declared by Lucia's internal `_InPlace` mixin).
bool isCellStateRead(Expression? state) {
  final SimpleIdentifier? name = switch (state) {
    SimpleIdentifier() => state,
    PropertyAccess() => state.propertyName,
    PrefixedIdentifier() => state.identifier,
    _ => null,
  };
  return isClass(name?.element?.enclosingElement, '_InPlace', 'lucia');
}

/// Whether [node] is in a test file: named `*_test.dart`, or under a
/// `test/`, `integration_test/` or `test_driver/` folder at the top of its
/// package. With [packageRoot] the path is judged relative to it, so the
/// folders the package itself sits in never count; without one, code under
/// `lib/` never is a test and any such folder in the path makes it one.
bool isTestFile(AstNode node, {String? packageRoot}) {
  final unit = node.root;
  if (unit is! CompilationUnit) return false;
  final path = (unit.declaredFragment?.source.fullName ?? '').replaceAll(
    r'\',
    '/',
  );
  if (path.endsWith('_test.dart')) return true;
  const testDirs = ['test', 'integration_test', 'test_driver'];
  if (packageRoot != null) {
    var root = packageRoot.replaceAll(r'\', '/');
    if (!root.endsWith('/')) root = '$root/';
    if (path.startsWith(root)) {
      // Only folders inside the package count, not the ones it sits in.
      return testDirs.contains(path.substring(root.length).split('/').first);
    }
  }
  final lib = path.lastIndexOf('/lib/');
  if (lib >= 0) return false;
  return testDirs.any((dir) => path.contains('/$dir/'));
}

/// Whether [element] declares store methods: `Store`, its internal base
/// `_StoreCore` (where `set` and the task helpers live), or a subclass.
bool isStoreType(Element? element) =>
    isSubclassOf(element, 'Store', 'lucia') ||
    isSubclassOf(element, '_StoreCore', 'lucia');

/// The field a getter, setter or field element stands for, if any.
Element? fieldOf(Element? element) => switch (element) {
  PropertyAccessorElement(:final variable) => variable,
  FieldElement() => element,
  _ => null,
};

/// Whether [annotation] is Lucia's own `@protected`: the top-level constant
/// `protected` declared in a library of package `lucia` (matched by element,
/// so a same-named constant from any other package never counts, and an
/// import prefix such as `@lucia.protected` does).
bool isLuciaProtectedAnnotation(ElementAnnotation annotation) {
  var element = annotation.element;
  if (element is PropertyAccessorElement) element = element.variable;
  return element is TopLevelVariableElement &&
      element.name == 'protected' &&
      element.library.uri.toString().startsWith('package:lucia/');
}

bool _hasLuciaProtected(Element element) =>
    element.metadata.annotations.any(isLuciaProtectedAnnotation);

/// Whether [element] is a member made protected by Lucia's `@protected`,
/// with the analyzer's own rules for `package:meta`'s `@protected`: a
/// method, or a getter or setter (annotated itself or through its field),
/// declared in a class, mixin, enum or extension type. Top-level members
/// and constructors never are; extension members only when the extension
/// is on a class type (Lucia's `StoreFields`), protected for that class.
bool isLuciaProtectedMember(Element? element) {
  final base = element?.baseElement;
  if (base is PropertyAccessorElement &&
      base.enclosingElement is InterfaceElement) {
    return _hasLuciaProtected(base) || _hasLuciaProtected(base.variable);
  }
  if (base is MethodElement && base.enclosingElement is InterfaceElement) {
    return _hasLuciaProtected(base);
  }
  // Lucia's own extension members on a store type (`StoreFields.cell`):
  // protected for that type, see [luciaProtectedOwner].
  if (base is MethodElement && base.enclosingElement is ExtensionElement) {
    return _hasLuciaProtected(base) && luciaProtectedOwner(base) != null;
  }
  return false;
}

/// The class whose subclasses may use the protected member [member]: its
/// class, or for an extension member the type the extension is on (the
/// bound of its type parameter for `extension E<S extends Store> on S`).
InterfaceElement? luciaProtectedOwner(Element member) {
  final enclosing = member.enclosingElement;
  if (enclosing is InterfaceElement) return enclosing;
  if (enclosing is! ExtensionElement) return null;
  final on = enclosing.extendedType;
  if (on is InterfaceType) return on.element;
  if (on is TypeParameterType) {
    final bound = on.bound;
    if (bound is InterfaceType) return bound.element;
  }
  return null;
}

/// Whether [element] is the class [name] from the core library
/// `dart:[library]` (such as `Timer` from `dart:async`).
bool isDartClass(Element? element, String name, String library) =>
    element is InterfaceElement &&
    element.name == name &&
    element.library.uri.toString() == 'dart:$library';

/// Which collection cell [type] is: `'list'` (`ListCell`), `'set'`
/// (`SetCell`), `'map'` (`MapCell`), or null.
String? cellKindOf(DartType? type) {
  if (isTypeOf(type, 'ListCell', 'lucia')) return 'list';
  if (isTypeOf(type, 'SetCell', 'lucia')) return 'set';
  if (isTypeOf(type, 'MapCell', 'lucia')) return 'map';
  return null;
}

/// The collection a collection cell's live object stands for, when
/// [expression] is one: the cell itself (`items`) or its read-only view
/// (`items.state`, `items.peek`). Returns `'list'`, `'set'`, `'map'` or
/// null.
String? liveCellKind(Expression? expression) {
  final e = expression?.unParenthesized;
  if (e == null) return null;
  final cell = cellKindOf(e.staticType);
  if (cell != null) return cell;
  if (!isStateRead(e) || !isCellStateRead(e)) return null;
  final type = e.staticType;
  if (type == null) return null;
  if (type.isDartCoreList) return 'list';
  if (type.isDartCoreSet) return 'set';
  if (type.isDartCoreMap) return 'map';
  return null;
}

/// For `cell.state` / `cell.peek` of a collection cell, `cell`; otherwise
/// [expression] itself (unparenthesized).
Expression cellOwner(Expression expression) {
  final e = expression.unParenthesized;
  if (cellKindOf(e.staticType) == null &&
      isStateRead(e) &&
      isCellStateRead(e)) {
    final owner = switch (e) {
      PropertyAccess() => e.realTarget,
      PrefixedIdentifier() => e.prefix,
      _ => null, // implicit `this.state`
    };
    if (owner != null) return owner.unParenthesized;
  }
  return e;
}

/// A comparable path for a plain reference such as `items`, `this.items`,
/// `store.items` or `a.b.items`: the elements it goes through (a getter and
/// its field count as one). Null for anything else (calls, literals, ...).
List<Element>? referencePath(Expression expression) {
  final e = expression.unParenthesized;
  Element? one(SimpleIdentifier id) {
    final element = id.element;
    return fieldOf(element) ?? element;
  }

  switch (e) {
    case SimpleIdentifier():
      final element = one(e);
      return element == null ? null : [element];
    case PrefixedIdentifier():
      final head = referencePath(e.prefix);
      final last = one(e.identifier);
      return head == null || last == null ? null : [...head, last];
    case PropertyAccess():
      final last = one(e.propertyName);
      if (last == null) return null;
      final target = e.target;
      if (target == null || target is ThisExpression) return [last];
      final head = referencePath(target);
      return head == null ? null : [...head, last];
    default:
      return null;
  }
}

/// Whether [a] and [b] are the same plain reference ([referencePath]).
bool sameReference(Expression a, Expression b) {
  final pa = referencePath(a);
  final pb = referencePath(b);
  if (pa == null || pb == null || pa.length != pb.length) return false;
  for (var i = 0; i < pa.length; i++) {
    if (pa[i].baseElement != pb[i].baseElement) return false;
  }
  return true;
}

/// The expressions [body] returns: an `=>` body's expression, or the
/// `return` values of a block body (not those of nested functions).
List<Expression> returnedExpressions(FunctionBody body) {
  if (body is ExpressionFunctionBody) return [body.expression];
  if (body is! BlockFunctionBody) return const [];
  final found = _Returns();
  body.block.accept(found);
  return found.values;
}

class _Returns extends RecursiveAstVisitor<void> {
  final List<Expression> values = [];

  @override
  void visitFunctionExpression(FunctionExpression node) {} // nested: skip

  @override
  void visitFunctionDeclarationStatement(FunctionDeclarationStatement node) {}

  @override
  void visitReturnStatement(ReturnStatement node) {
    final value = node.expression;
    if (value != null) values.add(value);
  }
}

/// The parameter [argument] is passed to, by position or by name.
FormalParameterElement? parameterOf(Expression argument) {
  final parent = argument.parent;
  return parent is NamedArgument
      ? parent.correspondingParameter
      : argument.correspondingParameter;
}

/// The `Widget` type among [type] and its supertypes.
DartType? widgetTypeOf(DartType? type) {
  if (type is! InterfaceType) return null;
  for (final t in [type, ...type.allSupertypes]) {
    if (isClass(t.element, 'Widget', 'flutter')) return t;
  }
  return null;
}

/// The type the place of [expression] takes, or null when unknown (callers
/// then accept any widget there, as before slots were checked).
DartType? slotTypeOf(Expression expression) {
  AstNode child = expression;
  var parent = expression.parent;
  // `cond ? A() : B()`, `(A())`, `[if (c) A()]`, `switch (m) { _ => A() }`,
  // `x ?? A()`: the place around.
  while (parent is ParenthesizedExpression ||
      (parent is ConditionalExpression && parent.condition != child) ||
      parent is IfElement ||
      parent is ForElement ||
      (parent is SwitchExpressionCase && parent.expression == child) ||
      (parent is BinaryExpression &&
          parent.operator.type == TokenType.QUESTION_QUESTION &&
          parent.rightOperand == child)) {
    if (parent is IfElement && parent.expression == child) return null;
    if (parent is SwitchExpressionCase) {
      // The case's own place is the switch expression's.
      child = parent.parent!;
      parent = child.parent;
      continue;
    }
    child = parent!;
    parent = parent.parent;
  }
  // `w = Text('x');`: the type the assigned variable or property takes.
  if (parent is AssignmentExpression && parent.rightHandSide == child) {
    final operator = parent.operator.type;
    return operator == TokenType.EQ ||
            operator == TokenType.QUESTION_QUESTION_EQ
        ? parent.writeType
        : null;
  }
  if (parent is NamedArgument || parent is ArgumentList) {
    if (child is! Expression) return null;
    final parameter = parameterOf(child);
    // `foo<T>(T x)`: T is inferred from the argument itself, so unknown.
    if (parameter == null || parameter.baseElement.type is TypeParameterType) {
      return null;
    }
    return parameter.type;
  }
  if (parent is ListLiteral) {
    // `<Widget>[Text('x')]`: the written element type.
    final written = parent.typeArguments?.arguments;
    if (written != null && written.length == 1) return written.single.type;
    // `[Text('x')]`: the element type was inferred, from the list's own
    // place when it has one (`children: [...]`), else from the elements.
    final outer = slotTypeOf(parent);
    if (outer is InterfaceType && outer.typeArguments.length == 1) {
      return outer.typeArguments.single;
    }
    return null;
  }
  // `Widget w = Text('x');`: the variable's written type. An untyped
  // `final w = Text('x')` takes its type from the widget, so unknown.
  if (parent is VariableDeclaration && parent.initializer == child) {
    final list = parent.parent;
    if (list is! VariableDeclarationList || list.type == null) return null;
    return parent.declaredFragment?.element.type;
  }
  if (parent is ExpressionFunctionBody || parent is ReturnStatement) {
    final function = parent!.thisOrAncestorMatching(
      (n) => n is FunctionExpression || n is MethodDeclaration,
    );
    final body = switch (function) {
      FunctionExpression() => function.body,
      MethodDeclaration() => function.body,
      _ => null,
    };
    if (body == null || body.isAsynchronous || body.isGenerator) return null;
    // `Widget header() => Text('x');`: a function declaration (top-level or
    // local) has its own return type.
    final declaration = function?.parent;
    if (declaration is FunctionDeclaration) {
      // A local function without a written return type infers it from
      // its body: unknown.
      if (declaration.returnType == null) return null;
      return declaration.declaredFragment?.element.returnType;
    }
    return switch (function) {
      // A closure's own return type is inferred from its body (`AppBar`),
      // so use the return type of the parameter it is passed to, unless
      // that is a type parameter inferred from the closure itself
      // (`items.map((s) => Text(s))`).
      FunctionExpression() => switch (parameterOf(function)) {
        final parameter? => switch ((
          parameter.baseElement.type,
          parameter.type,
        )) {
          (FunctionType(returnType: TypeParameterType()), _) => null,
          (_, FunctionType(:final returnType)) => returnType,
          _ => null,
        },
        _ => null,
      },
      MethodDeclaration() => function.declaredFragment?.element.returnType,
      _ => null,
    };
  }
  return null;
}
