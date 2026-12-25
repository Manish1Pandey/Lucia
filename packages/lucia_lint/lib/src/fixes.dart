import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analysis_server_plugin/edit/range_factory.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_dart.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

import 'build_rules.dart';
import 'lean_rules.dart';
import 'rules.dart';
import 'types.dart';

/// The library a missing `Watch` or `WatchText` is imported from.
final _flutterLuciaUri = Uri.parse('package:flutter_lucia/flutter_lucia.dart');

/// How flutter_lucia's class [name] is written in the file of [node]:
/// `Watch` from an unprefixed import (of flutter_lucia or a library that
/// re-exports it, such as lucia_prime), `fl.Watch` from `as fl`, or `null`
/// when no import brings it into scope. In a `part of` file the imports of
/// the enclosing library (and of any part in between) count too.
String? _flutterLuciaName(AstNode node, String name) {
  final unit = node.thisOrAncestorOfType<CompilationUnit>();
  String? prefixed;
  for (
    LibraryFragment? fragment = unit?.declaredFragment;
    fragment != null;
    fragment = fragment.enclosingFragment
  ) {
    for (final import in fragment.libraryImports) {
      final prefix = import.prefix?.name;
      // A prefixed import's namespace may hold `prefix.Name` keys.
      final element =
          import.namespace.definedNames2[name] ??
          (prefix == null
              ? null
              : import.namespace.definedNames2['$prefix.$name']);
      if (!isClass(element, name, 'flutter_lucia')) continue;
      if (prefix == null) return name;
      prefixed ??= '$prefix.$name';
    }
  }
  return prefixed;
}

/// Writes flutter_lucia's class [name] for an edit in the file of [node]:
/// its in-scope spelling, or the bare name with an import added through
/// [edit] (see [_importUriFor]). `null` when it is not in scope and no
/// library can be imported, so no fix should be offered.
String? _useFlutterLuciaName(
  ResolvedCorrectionProducer producer,
  DartFileEditBuilder edit,
  String name,
) {
  final known = _flutterLuciaName(producer.node, name);
  if (known != null) return known;
  final uri = _importUriFor(producer);
  if (uri == null) return null;
  edit.importLibrary(uri, showName: name);
  return name;
}

/// The library a missing `Watch` or `WatchText` is imported from when the
/// package's pubspec lists lucia_prime but not flutter_lucia.
final _luciaPrimeUri = Uri.parse('package:lucia_prime/lucia_prime.dart');

/// Whether the file of [producer] can import flutter_lucia's classes.
bool _canImportFlutterLucia(ResolvedCorrectionProducer producer) =>
    _importUriFor(producer) != null;

/// The library that brings flutter_lucia's classes into the file of
/// [producer], or `null` when there is none to import.
///
/// Read from the nearest `pubspec.yaml`: flutter_lucia when it is a direct
/// dependency, else lucia_prime (which re-exports it). A package that
/// reaches them only transitively gets no import, since importing an
/// undeclared package trips `depend_on_referenced_packages`.
/// `dev_dependencies` count only for files outside `lib/` and `bin/`. With no
/// pubspec (a non-pub build), flutter_lucia is used when it resolves.
Uri? _importUriFor(ResolvedCorrectionProducer producer) {
  final session = producer.unitResult.session;
  bool resolves(Uri uri) => session.uriConverter.uriToPath(uri) != null;
  final deps = _directDependencies(producer);
  if (deps == null) {
    return resolves(_flutterLuciaUri) ? _flutterLuciaUri : null;
  }
  if (deps.contains('flutter_lucia') && resolves(_flutterLuciaUri)) {
    return _flutterLuciaUri;
  }
  if (deps.contains('lucia_prime') && resolves(_luciaPrimeUri)) {
    return _luciaPrimeUri;
  }
  return null;
}

/// The direct dependencies named in the nearest `pubspec.yaml` above the
/// file of [producer] (plus `dev_dependencies` when the file is not under
/// `lib/` or `bin/`), or `null` when no pubspec is found.
Set<String>? _directDependencies(ResolvedCorrectionProducer producer) {
  final provider = producer.unitResult.session.resourceProvider;
  final context = provider.pathContext;
  final path = producer.unitResult.path;
  var dir = context.dirname(path);
  while (true) {
    final pubspec = provider.getFile(context.join(dir, 'pubspec.yaml'));
    if (pubspec.exists) {
      final String content;
      try {
        content = pubspec.readAsStringSync();
      } on Exception {
        return null;
      }
      // As depend_on_referenced_packages: lib/ and bin/ ship, so only
      // `dependencies` count there.
      final shipped =
          context.isWithin(context.join(dir, 'lib'), path) ||
          context.isWithin(context.join(dir, 'bin'), path);
      return _pubspecDependencies(content, includeDev: !shipped);
    }
    final parent = context.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}

/// The package names under the top-level `dependencies:` section of the
/// pubspec [content] (and `dev_dependencies:` when [includeDev]). Handles
/// block style (`  name: ^1.0.0`) and flow style (`dependencies: {a: 1}`).
Set<String> _pubspecDependencies(String content, {bool includeDev = false}) {
  final names = <String>{};
  final sections = {'dependencies', if (includeDev) 'dev_dependencies'};
  final topKey = RegExp(r'^([A-Za-z_][\w-]*)\s*:(.*)$');
  final entry = RegExp(r"""^\s+["']?([A-Za-z_]\w*)["']?\s*:""");
  final flowKey = RegExp(r"""(?:^|[{,])\s*["']?([A-Za-z_]\w*)["']?\s*:""");
  var inSection = false;
  int? indent;
  for (final raw in content.split(RegExp(r'\r?\n'))) {
    final line = raw.replaceFirst(RegExp(r'\s+#.*$'), '');
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
    final top = topKey.firstMatch(line);
    if (top != null) {
      inSection = sections.contains(top.group(1));
      indent = null;
      final rest = top.group(2)!.trim();
      if (inSection && rest.startsWith('{')) {
        for (final m in flowKey.allMatches(rest)) {
          names.add(m.group(1)!);
        }
        inSection = false;
      }
      continue;
    }
    if (!inSection) continue;
    final lineIndent = line.length - line.trimLeft().length;
    indent ??= lineIndent;
    if (lineIndent != indent) continue;
    final m = entry.firstMatch(line);
    if (m != null) names.add(m.group(1)!);
  }
  return names;
}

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
    // `Watch` must be in scope (or importable), else the result would not
    // compile.
    if (_flutterLuciaName(node, 'Watch') == null &&
        !_canImportFlutterLucia(this)) {
      return;
    }
    await builder.addDartFileEdit(file, (edit) {
      final watch = _useFlutterLuciaName(this, edit, 'Watch')!;
      edit.addSimpleInsertion(widget.offset, '$watch((context) => ');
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
    if (_flutterLuciaName(node, 'WatchText') == null &&
        !_canImportFlutterLucia(this)) {
      return;
    }
    await builder.addDartFileEdit(file, (edit) {
      final watchText = _useFlutterLuciaName(this, edit, 'WatchText')!;
      edit.addSimpleReplacement(
        range.node(watch),
        '$watchText(${arguments.join(', ')})',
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
