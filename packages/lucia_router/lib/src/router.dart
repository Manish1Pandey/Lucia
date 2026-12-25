import 'dart:async';
import 'dart:convert' show Codec;
import 'dart:math' as math;
import 'dart:ui' show SemanticsHitTestBehavior;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia/src/core.dart' show Tracker;

import 'web_state.dart' if (dart.library.js_interop) 'web_state_web.dart';

part 'pages.dart';
part 'screens.dart';
part 'tree.dart';
part 'views.dart';

/// The app's router (FR-54..68): pass it to
/// `MaterialApp.router(routerConfig: nav)`, `CupertinoApp.router` or
/// `WidgetsApp.router`. lucia_router itself uses only
/// `package:flutter/widgets.dart`, so it works with any UI kit.
///
/// ```dart
/// final home = Screen('/', () => const HomePage());
/// final user = Screen1<int>('/users/:id', (id) => UserPage(id));
/// final nav = Nav(screens: [home, user]);
///
/// nav.go(user(42));
/// final saved = await nav.push<bool>(user(7));
/// ```
final class Nav implements RouterConfig<RouteInformation> {
  /// A router for [screens].
  ///
  /// [guard] runs before every screen; [notFound] builds the page for an
  /// unknown location; [loading] shows while the first screen's async
  /// guards answer; [transition] is the default page animation; [initial]
  /// is the first location when the platform gives none; [style] is the
  /// look of what the router draws itself (sheets, snack bars, the default
  /// not-found page). [detourKey] and [autoEndDetour] set how
  /// [NavRequest.detour] comes back. Every other option is described on
  /// its field.
  Nav({
    required List<NavItem> screens,
    this.guard,
    Widget Function(Uri uri)? notFound,
    this.errorPage,
    this.onError,
    this.loading,
    this.transition = ScreenTransition.platform,
    this.style = const NavStyle(),
    String initial = '/',
    this.initialExtra,
    this.detourKey = 'from',
    this.autoEndDetour = true,
    List<NavigatorObserver> observers = const [],
    GlobalKey<NavigatorState>? navigatorKey,
    this.extraCodec,
    this.caseSensitive = true,
    this.trailingSlash = true,
    this.preventDuplicates = false,
    this.debugRedirects = false,
    this.guardPriority = 0,
  }) : notFound = notFound ?? _defaultNotFound,
       _root = _Stack(
         key: navigatorKey,
         observe: observers.isEmpty ? null : () => observers,
       ) {
    _compile(screens);
    _screens = List.unmodifiable(screens);
    _delegate = _Delegate(this);
    _initial = initial;
  }

  late final String _initial;

  /// Returned by a guard: cancel this navigation, stay where you are.
  static final Destination stay = _Stay();

  /// The most redirects one navigation may follow (FR-58).
  static const redirectLimit = 10;

  /// Runs before every screen, before the screens' own guards.
  final Guard? guard;

  /// Builds the page for an unknown location or a bad parameter.
  final Widget Function(Uri uri) notFound;

  /// Builds the page shown when a navigation fails: a guard that throws,
  /// too many redirects, a guard that redirects to a screen this `Nav`
  /// does not have. [notFound] when null.
  final Widget Function(Uri uri, Object error)? errorPage;

  /// Called when a navigation fails (see [errorPage]), after the error is
  /// reported to `Lucia.recordError`. Return a destination to go there
  /// instead, or null to show the error page. Like go_router's
  /// `onException`.
  final Destination? Function(Object error, Uri uri)? onError;

  /// The `extra` of the first screen, when the app starts at [initial]
  /// (not from a link).
  final Object? initialExtra;

  /// Saves `extra` values in browser history and restoration, so they
  /// survive a refresh, back and forward, and process death (go_router's
  /// `extraCodec`). It turns an extra into a value made of `null`, `bool`,
  /// `num`, `String`, `List` and `Map` (JSON-like), and back. Without it,
  /// `extra` is null after a refresh or restore.
  final Codec<Object?, Object?>? extraCodec;

  /// Whether paths must match the screens' letter case. With false,
  /// `/Users/42` opens `/users/42` and the location shows `/users/42`.
  final bool caseSensitive;

  /// Whether a trailing or doubled slash still matches (`/users/42/` opens
  /// `/users/42`, and the location shows `/users/42`). With false such a
  /// path shows the not-found page.
  final bool trailingSlash;

  /// Whether a [push] to the location already on top is ignored (GetX's
  /// `preventDuplicates`); its future completes with null.
  final bool preventDuplicates;

  /// In debug builds, logs every navigation's guard decisions: each
  /// redirect hop and where the chain ended.
  final bool debugRedirects;

  /// Where [guard] runs among the screens' guards
  /// ([ScreenBase.guardPriority]): lower runs first.
  final int guardPriority;

  /// The root navigator's key, for code that needs a navigator or a
  /// context above every screen (dialogs from packages, Sentry). Pass your
  /// own with `Nav(navigatorKey: ...)`.
  GlobalKey<NavigatorState> get navigatorKey => _root.key;

  /// Shown while the first screen's async guards answer.
  final Widget? loading;

  /// The default page animation.
  final ScreenTransition transition;

  /// Colours, shapes and the transition platform of what the router draws
  /// itself.
  final NavStyle style;

  /// The query key where [NavRequest.detour] keeps the interrupted
  /// location (`/login?from=%2Forders%2F7`).
  final String detourKey;

  /// Whether a detour ends by itself: while a detour screen shows, when a
  /// store the guards read changes, the guards run again for the
  /// interrupted location. Once they no longer send it back to the detour
  /// screen, the detour ends (signing in is enough; the sign-in screen
  /// does not navigate): the router goes to the interrupted location when
  /// it is allowed, else to wherever its redirects lead (the next detour
  /// a guard sends it to with [NavRequest.detour], or any other screen),
  /// with the usual redirect loop limit. The detour screen stays while
  /// the interrupted location still resolves to it, and when that
  /// location is no screen of this app or its guard fails. Otherwise (or
  /// with this off) call [endDetour].
  final bool autoEndDetour;

  late final _Delegate _delegate;
  Widget? _rootView;
  // Created when the app starts, so a Nav can be made before runApp.
  _Provider? _providerOrNull;
  _Provider get _provider => _providerOrNull ??= _makeProvider();
  _Provider _makeProvider() {
    final platform = WidgetsBinding.instance.platformDispatcher;
    _startsAtInitial = platform.defaultRouteName == Navigator.defaultRouteName;
    final start = _startsAtInitial ? _initial : platform.defaultRouteName;
    return _Provider(
      this,
      RouteInformation(uri: Uri.parse(start), state: initialHistoryState()),
    );
  }

  // Whether the app started at [initial] rather than from a link, and
  // whether the platform has given the first location yet.
  bool _startsAtInitial = false;
  bool _started = false;

  final _parser = _Parser();

  @override
  RouteInformationProvider get routeInformationProvider => _provider;

  @override
  RouteInformationParser<RouteInformation> get routeInformationParser =>
      _parser;

  @override
  RouterDelegate<RouteInformation> get routerDelegate => _delegate;

  @override
  BackButtonDispatcher get backButtonDispatcher => _backButton;
  final _backButton = RootBackButtonDispatcher();

  // ---------------------------------------------------------------- screens

  late List<NavItem> _screens;
  final Map<ScreenBase, _Compiled> _compiled = Map.identity();
  final List<NavItem> _containers = [];
  _Trie _trie = _Trie();

  /// Screens by `name:`; null for a name two screens share.
  final Map<String, _Compiled?> _named = {};

  /// Whether a shell or tabs has an app-given navigator key, and whether a
  /// screen has lifecycle callbacks: when not, their work is skipped.
  bool _hasAppKeys = false;
  bool _hasHooks = false;

  /// Which stack holds each app-given navigator key.
  final Map<GlobalKey<NavigatorState>, _Stack> _keyOwners = Map.identity();

  /// The screens. Setting them re-matches the current location (FR-67).
  List<NavItem> get screens => _screens;
  set screens(List<NavItem> value) {
    _compile(value);
    _screens = List.unmodifiable(value);
    if (_root.nodes.isNotEmpty) {
      _request(
        _Request(_Op.go, uri: _current.peek, replaceHistory: true, force: true),
      );
    }
  }

  void _compile(List<NavItem> screens) {
    final compiled = <ScreenBase, _Compiled>{};
    final containers = <NavItem>[];
    final templates = <String, ScreenBase>{};
    final named = <String, _Compiled?>{};
    var hasAppKeys = false;
    var hasHooks = false;
    final trie = _Trie(caseSensitive: caseSensitive);

    void walk(
      List<NavItem> items,
      List<String> prefix,
      _Compiled? parent,
      List<_Step> steps,
    ) {
      for (final item in items) {
        switch (item) {
          case ScreenBase():
            final absolute = item.path.startsWith('/');
            if (parent == null && !absolute) {
              throw ArgumentError(
                'Lucia Nav: "${item.path}" is a top-level screen, so its path '
                'must start with "/".',
              );
            }
            if (parent != null && absolute) {
              throw ArgumentError(
                'Lucia Nav: "${item.path}" is under "${parent.template}", so '
                'its path must be relative (no leading "/").',
              );
            }
            if (compiled.containsKey(item)) {
              throw ArgumentError(
                'Lucia Nav: the screen ${item.path} is listed twice.',
              );
            }
            final segments = [
              ...prefix,
              ...item.path.split('/').where((s) => s.isNotEmpty),
            ];
            final names = [
              for (final s in segments)
                if (s.startsWith(':') || s.startsWith('*')) s.substring(1),
            ];
            final template = '/${segments.join('/')}';
            final rest = segments.indexWhere((s) => s.startsWith('*'));
            if (rest != -1 &&
                (rest != segments.length - 1 || item.children.isNotEmpty)) {
              throw ArgumentError(
                'Lucia Nav: in $template, a "*" segment takes the rest of '
                'the path, so it must come last, with no child screens.',
              );
            }
            if (names.length != item._arity) {
              throw ArgumentError(
                'Lucia Nav: $template has ${names.length} parameter(s) but '
                'its screen is a ${item.runtimeType} (${item._arity}). '
                'Use Screen${names.isEmpty ? '' : names.length}.',
              );
            }
            if (names.toSet().length != names.length) {
              throw ArgumentError(
                'Lucia Nav: $template uses a parameter name twice.',
              );
            }
            final params = item._params;
            for (var i = 0; i < params.length; i++) {
              if (params[i] == null) {
                throw ArgumentError(
                  'Lucia Nav: $template: parameter :${names[i]} has a type '
                  'without a built-in reader. Pass param: Param(parse: ..., '
                  'format: ...) or Param.of(MyEnum.values).',
                );
              }
            }
            final key = segments
                .map(
                  (s) => s.startsWith(':')
                      ? ':'
                      : s.startsWith('*')
                      ? '*'
                      : caseSensitive
                      ? s
                      : s.toLowerCase(),
                )
                .join('/');
            final clash = templates[key];
            if (clash != null) {
              throw ArgumentError(
                'Lucia Nav: two screens have the path $template.',
              );
            }
            templates[key] = item;
            final c = _Compiled(item, segments, parent, params);
            c.steps = [...steps, _Step.page(c)];
            compiled[item] = c;
            if (item._hooked) hasHooks = true;
            if (item.name case final name?) {
              named[name] = named.containsKey(name) ? null : c;
            }
            trie.add(segments, c);
            walk(item.children, segments, c, c.steps);
          case Shell():
            if (item.navigatorKey != null) hasAppKeys = true;
            final id = containers.length;
            containers.add(item);
            walk(item.children, prefix, parent, [
              ...steps,
              _Step.container(item, id, -1),
            ]);
          case Tabs():
            if (item.tabs.isEmpty) {
              throw ArgumentError('Lucia Nav: Tabs needs at least one tab.');
            }
            final keys = item.navigatorKeys;
            if (keys != null) {
              if (keys.length != item.tabs.length) {
                throw ArgumentError(
                  'Lucia Nav: Tabs has ${item.tabs.length} tabs but '
                  '${keys.length} navigatorKeys.',
                );
              }
              hasAppKeys = true;
            }
            final id = containers.length;
            containers.add(item);
            for (var i = 0; i < item.tabs.length; i++) {
              walk(
                [item.tabs[i]],
                prefix,
                parent,
                [...steps, _Step.container(item, id, i)],
              );
            }
        }
      }
    }

    walk(screens, const [], null, const []);
    _compiled
      ..clear()
      ..addAll(compiled);
    _containers
      ..clear()
      ..addAll(containers);
    _named
      ..clear()
      ..addAll(named);
    _hasAppKeys = hasAppKeys;
    _hasHooks = hasHooks;
    _trie = trie;
  }

  /// The screen for [uri] with its parsed parameters: a walk down the
  /// path tree, static segments before parameters at every level, so the
  /// cost follows the path's length, not the number of screens.
  _Match? _match(Uri uri) {
    final segments = uri.pathSegments;
    var parts = segments;
    for (final s in segments) {
      if (s.isEmpty) {
        if (!trailingSlash) return null;
        parts = [
          for (final s in segments)
            if (s.isNotEmpty) s,
        ];
        break;
      }
    }
    return _trie.match(parts, 0, <String>[], uri);
  }

  Uri _uriOf(Destination to) {
    if (to is _UrlDest) return to.uri;
    final c = _compiled[to._screen];
    if (c == null) {
      throw ArgumentError(
        'Lucia Nav: ${to._screen} is not one of this Nav\'s screens.',
      );
    }
    return c.uriFor(to._args, to._query, to._fragment);
  }

  /// [uri] with the screen's own path, when it matched only thanks to
  /// [caseSensitive] or [trailingSlash] being lenient: one URL per screen.
  Uri _canonical(Uri uri, _Match match) {
    final Uri path;
    try {
      path = match.c.uriFor(match.args);
    } on ArgumentError {
      // A format that refuses the value: keep the URL as it came.
      return uri;
    }
    final a = uri.pathSegments;
    final b = path.pathSegments;
    var same = a.length == b.length;
    for (var i = 0; same && i < a.length; i++) {
      same = a[i] == b[i];
    }
    return same ? uri : uri.replace(path: path.path);
  }

  // ---------------------------------------------------------------- state

  final _Stack _root;
  final _current = Cell<Uri>(Uri());
  _PageNode? _reported;

  /// The current location, as a store: `Watch` rebuilds when it changes
  /// (FR-64).
  Readable<Uri> get current => _current;

  /// The current location as text, such as `/users/42?tab=2`.
  String get location => current.state.toString();

  /// The query parameters of the current location.
  Map<String, String> get query => current.state.queryParameters;

  /// The typed query parameter [query] of the current location.
  T param<T>(Query<T> query) => query._value(current.state);

  /// The location a detour interrupted ([NavRequest.detour]), while the
  /// detour screen shows; null otherwise.
  Uri? get detourFrom => _detourOf(_current.peek);

  Uri? _detourOf(Uri uri) {
    final text = uri.queryParameters[detourKey];
    // Only a path in this app: never another site.
    if (text == null || !text.startsWith('/') || text.startsWith('//')) {
      return null;
    }
    return Uri.tryParse(text);
  }

  /// Whether the recheck answer [back] for the interrupted location
  /// [from] leaves the detour screen [here]: a different screen does; the
  /// same screen only as the next detour step for the same location, one
  /// with other path values or a query value [here] does not have. The
  /// same detour written differently (an extra query such as `mode=otp`,
  /// or `from` not percent-encoded) is this detour still, so it stays.
  bool _movesOn(_Decision back, Uri here, Uri? from) {
    final shown = _match(here);
    final to = back.match!;
    if (!identical(to.c, shown?.c)) return true;
    final uri = back.uri!;
    if (_detourOf(uri) != from) return false;
    // Compared as written, so a custom Param type without `==` is the
    // same value when it writes the same text.
    for (var i = 0; i < to.args.length; i++) {
      final param = to.c.params[i]!;
      if (param._format(to.args[i]) != param._format(shown!.args[i])) {
        return true;
      }
    }
    final have = here.queryParametersAll;
    for (final MapEntry(:key, :value) in uri.queryParametersAll.entries) {
      final had = have[key];
      if (had == null || !listEquals(had, value)) return true;
    }
    return false;
  }

  /// Ends a detour: goes to [detourFrom] (with its parent screens), or to
  /// [orElse] when no detour is showing, or to the initial location.
  void endDetour({Destination? orElse}) {
    final from = detourFrom;
    _request(
      _Request(
        _Op.go,
        uri: from ?? (orElse == null ? Uri.parse(_initial) : _uriOf(orElse)),
      ),
    );
  }

  /// The visible stack, bottom first, as locations (FR-68).
  List<String> get stack => [
    for (final page in _activePages()) page.uri.toString(),
  ];

  /// Whether back would do something inside the app.
  bool get canBack {
    for (final level in _activeLevels()) {
      if (level.stack.nodes.length > 1) return true;
      final tabs = level.tabs;
      if (tabs != null && tabs.tabs.backToFirst && tabs.index != 0) {
        return true;
      }
    }
    return false;
  }

  // ---------------------------------------------------------------- API

  /// Shows [to] with its parent screens, replacing the stack (FR-55).
  void go(Destination to, {Object? extra}) =>
      _request(_Request(_Op.go, uri: _uriOf(to), extra: extra));

  /// Shows the screen at [location] (a path with an optional query).
  void goUrl(String location, {Object? extra}) =>
      _request(_Request(_Op.go, uri: Uri.parse(location), extra: extra));

  /// Shows [to] on top and completes with what it is closed with.
  Future<T?> push<T extends Object?>(Destination to, {Object? extra}) {
    final uri = _uriOf(to);
    if (preventDuplicates && _root.nodes.isNotEmpty && uri == _current.peek) {
      return Future<T?>.value();
    }
    final done = Completer<Object?>();
    _request(_Request(_Op.push, uri: uri, extra: extra, done: done));
    return done.future.then((value) => value as T?);
  }

  /// Shows [to] in place of the top screen; the top screen's [push] gets
  /// null.
  Future<T?> replace<T extends Object?>(Destination to, {Object? extra}) {
    final done = Completer<Object?>();
    _request(
      _Request(
        _Op.replace,
        uri: _uriOf(to),
        extra: extra,
        done: done,
        replaceHistory: true,
      ),
    );
    return done.future.then((value) => value as T?);
  }

  /// Closes the top screen, dialog or sheet, giving [result] to whoever
  /// pushed it. Same as the system back button; `PopScope` can stop it.
  Future<bool> back([Object? result]) => _back(result);

  /// Closes screens above the nearest [screen] in the stack. Returns false
  /// when it is not in the visible stack.
  bool backTo(ScreenBase screen) =>
      _backTo((page) => identical(page.c?.screen, screen));

  /// Closes screens from the top until the top screen's location passes
  /// [stop] (GetX's `Get.until`, Flutter's `popUntil`). Returns false, and
  /// closes nothing, when no screen in the visible stack passes.
  ///
  /// ```dart
  /// nav.backUntil((location) => location.path == '/orders');
  /// ```
  bool backUntil(bool Function(Uri location) stop) =>
      _backTo((page) => stop(page.uri));

  bool _backTo(bool Function(_PageNode page) test) {
    final pages = _activePages();
    final at = pages.lastIndexWhere(test);
    if (at == -1) return false;
    if (at == pages.length - 1) return true;
    final target = pages[at];
    _transactThen(() => _cutAbove(target), target.uri);
    return true;
  }

  /// Closes the screens in the visible stack down to the nearest one whose
  /// location passes [keep], then shows [to] on top of it (GetX's
  /// `offNamedUntil`); with no [keep], or none passing, shows only [to]
  /// (GetX's `offAll`, with [to]'s parent screens). One history entry;
  /// completes with what [to] is closed with.
  Future<T?> pushAndClear<T extends Object?>(
    Destination to, {
    bool Function(Uri location)? keep,
    Object? extra,
  }) {
    final done = Completer<Object?>();
    _request(
      _Request(
        _Op.pushClear,
        uri: _uriOf(to),
        extra: extra,
        done: done,
        keep: keep,
      ),
    );
    return done.future.then((value) => value as T?);
  }

  /// Removes the nearest [screen] from the visible stack, wherever it is
  /// (GetX's `removeRoute`); its [push] gets null. Returns false when it is
  /// not there, or is the only screen of its stack.
  bool remove(ScreenBase screen) {
    final pages = _activePages();
    final at = pages.lastIndexWhere((p) => identical(p.c?.screen, screen));
    if (at == -1) return false;
    final target = pages[at];
    final stack = target.home;
    if (stack != null && stack.nodes.length == 1) return false;
    final below = at > 0 ? pages[at - 1].uri : null;
    _transactThen(
      () => _removeNode(target),
      at == pages.length - 1 ? below : pages.last.uri,
    );
    return true;
  }

  /// The destination for the screen called [name] (its `name:`), with its
  /// path parameters by name, for code that only knows names (plugins,
  /// server-driven menus). Values are typed (`{'id': 42}`) or URL text
  /// (`{'id': '42'}`). Throws when no screen, or more than one, has that
  /// name, or a parameter is missing or does not read.
  ///
  /// Typed destinations (`user(42)`) are checked by the compiler: prefer
  /// them where you can.
  Destination named(
    String name, {
    Map<String, Object?> params = const {},
    Map<String, String> query = const {},
    String? fragment,
  }) {
    if (!_named.containsKey(name)) {
      throw ArgumentError.value(name, 'name', 'Lucia Nav: no screen named');
    }
    final c = _named[name];
    if (c == null) {
      throw ArgumentError.value(
        name,
        'name',
        'Lucia Nav: more than one screen is named',
      );
    }
    final names = [
      for (final s in c.segments)
        if (s.startsWith(':') || s.startsWith('*')) s.substring(1),
    ];
    final args = <Object?>[];
    for (var i = 0; i < names.length; i++) {
      if (!params.containsKey(names[i])) {
        throw ArgumentError(
          'Lucia Nav: the screen named "$name" (${c.template}) needs the '
          'parameter "${names[i]}".',
        );
      }
      var value = params[names[i]];
      if (value is String) value = c.params[i]!._parse(value) ?? value;
      try {
        c.params[i]!._format(value);
      } on Object {
        throw ArgumentError(
          'Lucia Nav: the screen named "$name" (${c.template}): '
          '"${names[i]}" = $value does not fit its type.',
        );
      }
      args.add(value);
    }
    return _Dest(c.screen, args, query, fragment);
  }

  /// [go] to the screen called [name]; see [named].
  void goNamed(
    String name, {
    Map<String, Object?> params = const {},
    Map<String, String> query = const {},
    Object? extra,
  }) => go(
    named(name, params: params, query: query),
    extra: extra,
  );

  /// [push] the screen called [name]; see [named].
  Future<T?> pushNamed<T extends Object?>(
    String name, {
    Map<String, Object?> params = const {},
    Map<String, String> query = const {},
    Object? extra,
  }) => push<T>(
    named(name, params: params, query: query),
    extra: extra,
  );

  /// Runs the guards of the current location again now, as they run by
  /// themselves when a store they read changes; for guards that read
  /// something else (a plain field, a platform value).
  ///
  /// While a navigation still waits for an async guard, the check runs
  /// once it has landed (on the location it lands on), so it never cancels
  /// that navigation.
  void refresh() {
    if (_disposed || _root.nodes.isEmpty) return;
    if (_waiting) {
      _recheckWhenSettled = true;
      return;
    }
    _recheck();
  }

  /// The top screen as shown; null before the first screen.
  NavState? get state {
    final top = _topPage();
    return top == null ? null : NavState._(top);
  }

  /// The location back would show: the screen below the top one in the
  /// visible stack; null when there is none.
  Uri? get previous {
    final pages = _activePages();
    return pages.length < 2 ? null : pages[pages.length - 2].uri;
  }

  /// Dialogs and sheets open now, top last ([dialog], [sheet], and
  /// screens of those kinds).
  final List<Route<Object?>> _overlays = [];

  /// Whether a dialog ([dialog] or a `ScreenKind.dialog` screen) is open.
  bool get isDialogOpen => _overlays.any((r) => r is _DialogRoute);

  /// Whether a sheet ([sheet] or a `ScreenKind.sheet` screen) is open.
  bool get isSheetOpen => _overlays.any((r) => r is _SheetRoute);

  /// Whether a snack bar is on screen or waiting.
  bool get isSnackOpen => _snacks.isOpen;

  /// Closes every dialog and sheet (each completes with null) and every
  /// snack bar, on screen or waiting (GetX's `closeOverlays`).
  ///
  /// Dialog and sheet screens close together as one change: their leave
  /// checks are asked top first, and when one says no none of them close.
  void closeOverlays() {
    _snacks.clear();
    final nodes = <_PageNode>[];
    for (final route in _overlays.reversed.toList()) {
      final settings = route.settings;
      if (settings is _NavPage) {
        final node = settings.node;
        if (node is _PageNode) nodes.add(node);
        continue;
      }
      final navigator = route.navigator;
      if (navigator == null) continue;
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    }
    // One change, so removing one overlay does not cancel another whose
    // leave check is still answering.
    if (nodes.isNotEmpty) {
      _transactThen(() {
        for (final node in nodes) {
          _removeNode(node);
        }
      }, null);
    }
  }

  /// Shows a dialog over everything and completes with its result (FR-61).
  ///
  /// It fades in over a barrier; tapping the barrier closes it with null
  /// unless [barrierDismissible] is false.
  Future<T?> dialog<T extends Object?>(
    Widget dialog, {
    bool barrierDismissible = true,
  }) => _rootNavigator('dialog').push<T>(
    _DialogRoute<T>(
      builder: (_) => dialog,
      style: style,
      barrierDismissible: barrierDismissible,
    ),
  );

  /// Shows a modal bottom sheet and completes with its result (FR-61).
  ///
  /// The sheet is as tall as its content, up to the screen; the barrier or
  /// a drag down closes it with null. [NavStyle] sets its frame.
  Future<T?> sheet<T extends Object?>(Widget sheet) => _rootNavigator(
    'sheet',
  ).push<T>(_SheetRoute<T>(builder: (_) => sheet, style: style));

  /// Shows [message] in a snack bar at the bottom of the screen (FR-61).
  ///
  /// [message] is a `String`, a [Snack] (duration, action, colours) or any
  /// widget to show as the message. Snack bars show one at a time, in
  /// order, over every screen.
  void snack(Object message) {
    final snack = switch (message) {
      final Snack s => s,
      final String s => Snack(Text(s)),
      final Widget w => Snack(w),
      _ => throw ArgumentError.value(
        message,
        'message',
        'Lucia Nav: nav.snack() takes a String, a Snack or a Widget',
      ),
    };
    _snacks.show(snack, _rootNavigator('snack').overlay!, style);
  }

  /// Hides the snack bar on screen; the next one in line, if any, follows.
  void hideSnack() => _snacks.hide();

  final _snacks = _Snacks();

  NavigatorState _rootNavigator(String what) {
    final navigator = _root.key.currentState;
    if (navigator == null) {
      throw StateError(
        'Lucia Nav: nav.$what() needs the app to be showing '
        '(MaterialApp.router(routerConfig: nav) or WidgetsApp.router).',
      );
    }
    return navigator;
  }

  bool _disposed = false;

  /// Releases the router.
  void dispose() {
    _disposed = true;
    // A navigation still waiting for its guards is not applied.
    _token++;
    _ScreenReports.forget(this);
    _snacks.dispose();
    _watching?.close();
    _watching = null;
    for (final w in _openWatches.toList()) {
      w.close();
    }
    _openWatches.clear();
    _rootView = null;
    _drop(_RootMarker(_root));
    _delegate.dispose();
    _providerOrNull?.dispose();
    _current.dispose();
  }

  // ---------------------------------------------------------------- guards

  /// What the guards of the location shown read (and of the detour it
  /// interrupted): a change to any of it runs them again (FR-58).
  _GuardWatch? _watching;

  /// Watches of decisions not yet shown or dropped.
  final Set<_GuardWatch> _openWatches = {};

  _GuardWatch _newWatch() {
    final watch = _GuardWatch(_guardInputsChanged);
    _openWatches.add(watch);
    return watch;
  }

  /// The decision [watch] belongs to was shown (or confirmed the location
  /// shown): its reads are now what the router follows.
  void _adopt(_GuardWatch? watch) {
    if (watch == null || identical(watch, _watching)) return;
    _openWatches.remove(watch);
    if (_disposed || watch.closed) {
      watch.close();
      return;
    }
    _watching?.close();
    _watching = watch;
  }

  /// The decision [watch] belongs to did not change what is shown
  /// (refused with [Nav.stay], stopped by a leave check, replaced by a
  /// newer one): the guards of the location shown stay followed.
  void _discard(_GuardWatch? watch) {
    if (watch == null || identical(watch, _watching)) return;
    _openWatches.remove(watch);
    watch.close();
  }

  int _token = 0;

  /// How many waits (async guards, leave checks) are still open per token.
  /// Only those of the newest token ([_token]) hold a recheck back: one a
  /// newer navigation superseded will never land, so it must not.
  final Map<int, int> _pending = {};

  /// Whether a wait of the newest navigation is still open.
  bool get _waiting => _pending.containsKey(_token);

  /// Counts a wait for [token]; [_settled] closes it.
  void _wait(int token) => _pending[token] = (_pending[token] ?? 0) + 1;

  /// Bumped by every change to what is shown ([_changed]).
  int _changes = 0;
  bool _recheckScheduled = false;

  /// A recheck was asked for while a navigation waited for its guards: it
  /// runs once every waiting navigation has settled.
  bool _recheckWhenSettled = false;

  void _guardInputsChanged() {
    if (_recheckScheduled) return;
    _recheckScheduled = true;
    scheduleMicrotask(() {
      _recheckScheduled = false;
      if (_disposed || _root.nodes.isEmpty) return;
      // A navigation still waiting for its guards is not cancelled: the
      // check runs again once it has landed.
      if (_waiting) {
        _recheckWhenSettled = true;
        return;
      }
      _recheck();
    });
  }

  /// Starts a newer navigation's token. The one it replaces no longer
  /// holds a recheck back: one asked for meanwhile runs (scheduled, so it
  /// still waits if the new navigation itself waits for a guard).
  int _nextToken() {
    final token = ++_token;
    // What waits behind a leave check is of an older token now: it will
    // never land, so it ends now (its future completes) instead of when
    // that leave check answers.
    _releaseHeld();
    if (_recheckWhenSettled) {
      _recheckWhenSettled = false;
      _guardInputsChanged();
    }
    return token;
  }

  /// One navigation waiting for its guards (or a leave check) settled.
  /// Its result is applied in the same microtask, before a recheck asked
  /// for meanwhile runs (scheduled, on the location it landed on).
  void _settled(int token) {
    final left = (_pending[token] ?? 1) - 1;
    if (left > 0) {
      _pending[token] = left;
    } else {
      _pending.remove(token);
    }
    if (_waiting || !_recheckWhenSettled) return;
    _recheckWhenSettled = false;
    _guardInputsChanged();
  }

  /// Runs the guards of the current location again, and of the location a
  /// detour interrupted (in the same tracked run, so a change to anything
  /// either read comes back here). Only a changed answer moves: the end of
  /// the detour first, else a redirect away from here.
  void _recheck() {
    final here = _current.peek;
    final from = autoEndDetour ? _detourOf(here) : null;
    final token = ++_token;
    _releaseHeld();
    FutureOr<_Decision>? back;
    late FutureOr<_Decision> stay;
    final watch = _newWatch();
    watch.track(() {
      if (from != null) back = _decide(from, [from], watch: watch);
      stay = _decide(here, [here], watch: watch);
    });

    void settle(_Decision? back, _Decision stay) {
      if (token != _token || _disposed) {
        _discard(watch);
        return;
      }
      // The user left the location checked meanwhile (a pop, back, a tab
      // reset): this answer is for a screen no longer shown, so it is
      // dropped and the location now shown is checked instead.
      if (_current.peek != here) {
        _discard(watch);
        _guardInputsChanged();
        return;
      }
      // The detour ends as soon as the guards no longer send the
      // interrupted location back to this detour screen: it goes there
      // when it is allowed, else wherever its redirects lead (the next
      // detour, a home screen), all already checked by the guards. It
      // stays while the location still resolves to this detour screen
      // (unless as the next detour step for the same location:
      // [_movesOn]), and when
      // it is no screen of this app, or a guard failed (even when onError
      // sends it somewhere) or said stay: no answer to follow.
      if (back != null &&
          back.match != null &&
          !back.viaOnError &&
          back.uri != here &&
          _movesOn(back, here, from)) {
        _show(
          _Request(_Op.go, uri: back.uri!, force: true)..watch = watch,
          back,
        );
        return;
      }
      if (stay.stay) {
        _adopt(watch);
        return;
      }
      if (stay.uri == here && stay.match != null) {
        final top = _topPage();
        // Allowed here, and that screen is what shows: nothing changed.
        if (top == null || top.c != null) {
          _adopt(watch);
          return;
        }
        // The error (or not-found) page shows here, and the guards now
        // allow the screen: show it in place of that page only, so the
        // stack below it stays.
        _show(
          _Request(
            _Op.replace,
            uri: here,
            extra: top.extra,
            force: true,
            replaceHistory: true,
            recovered: true,
          )..watch = watch,
          stay,
        );
        return;
      }
      // Still not found (or still the error page), as shown: nothing
      // changed, so the stack below it stays.
      if (stay.uri == here && stay.match == null) {
        final top = _topPage();
        if (top != null &&
            top.c == null &&
            (top.error == null) == (stay.error == null)) {
          _adopt(watch);
          return;
        }
      }
      _show(_Request(_Op.go, uri: stay.uri!, force: true)..watch = watch, stay);
    }

    final b = back;
    final s = stay;
    if (b is! Future<_Decision> && s is! Future<_Decision>) {
      settle(b, s);
      return;
    }
    _wait(token);
    Future.wait<_Decision?>([
          Future<_Decision?>.value(b),
          Future<_Decision?>.value(s),
        ])
        .whenComplete(() => _settled(token))
        .then((d) => _holdForLeave(token, () => settle(d[0], d[1]!)));
  }

  List<Guard> _guardsFor(_Compiled c) {
    final guards = <(int, Guard)>[
      if (guard != null) (guardPriority, guard!),
      for (final step in c.steps)
        if (step.page?.screen case final screen? when screen.guard != null)
          (screen.guardPriority, screen.guard!),
    ];
    if (guards.every((g) => g.$1 == guards.first.$1)) {
      return [for (final g in guards) g.$2];
    }
    // Lower priority first; equal ones keep their order.
    final order = List<int>.generate(guards.length, (i) => i)
      ..sort((a, b) {
        final byPriority = guards[a].$1.compareTo(guards[b].$1);
        return byPriority != 0 ? byPriority : a.compareTo(b);
      });
    return [for (final i in order) guards[i].$2];
  }

  /// Decides a navigation to [target]. What the guards read, along the
  /// whole redirect chain, goes into [watch]: each guard's reads up to its
  /// own first `await` (also for guards that run after another guard's
  /// `await`), and what the redirect chain reads after an `await`. Reads a
  /// guard makes after its own `await` are not followed. Once the
  /// navigation is shown the guards run again when any of it changes
  /// (FR-58).
  FutureOr<_Decision> _decideTracked(Uri target, _GuardWatch watch) =>
      watch.track(() => _decide(target, [target], watch: watch));

  /// Decides without tracking (opening tabs ahead of time).
  FutureOr<_Decision> _decideQuietly(Uri target) => Tracker(
    _ignore,
  ).track(() => _decide(target, [target], track: false), subscribe: false);

  static void _ignore() {}

  FutureOr<_Decision> _decide(
    Uri target,
    List<Uri> chain, {
    bool track = true,
    bool recovering = false,
    _GuardWatch? watch,
  }) {
    final match = _match(target);
    if (match == null) return _traced(chain, _Decision.missing(target));
    final path = target.path;
    final uri =
        !caseSensitive ||
            path.contains('//') ||
            (path.length > 1 && path.endsWith('/'))
        ? _canonical(target, match)
        : target;
    final guards = match.c.guards ??= _guardsFor(match.c);
    if (guards.isEmpty) {
      return _traced(
        chain,
        _Decision.allowed(
          uri,
          match,
          redirected: chain.length > 1,
          viaOnError: recovering,
        ),
      );
    }
    final request = NavRequest._(
      this,
      uri,
      match.c.screen,
      List.unmodifiable(match.args),
      _root.nodes.isEmpty ? null : _current.peek,
    );
    final FutureOr<Destination?> answer;
    try {
      answer = _runGuards(guards, request, track ? watch : null);
    } on Object catch (e, s) {
      return _failed(uri, chain, e, s, track, recovering, watch);
    }
    FutureOr<_Decision> next(Destination? to) {
      if (to == null) {
        return _traced(
          chain,
          _Decision.allowed(
            uri,
            match,
            redirected: chain.length > 1,
            viaOnError: recovering,
          ),
        );
      }
      if (to is _Stay) return _traced(chain, const _Decision.stay());
      final Uri redirect;
      try {
        redirect = _uriOf(to);
      } on Object catch (e, s) {
        return _failed(uri, chain, e, s, track, recovering, watch);
      }
      if (chain.length > redirectLimit) {
        final loop = [...chain, redirect].join(' → ');
        return _failed(
          uri,
          chain,
          StateError('Lucia Nav: too many redirects: $loop'),
          StackTrace.current,
          track,
          recovering,
          watch,
        );
      }
      Lucia.logger.log(
        LogLevel.debug,
        'redirect ${_nameOf(uri)} → ${_nameOf(redirect)}',
        tag: 'nav',
      );
      return _decide(
        redirect,
        [...chain, redirect],
        track: track,
        recovering: recovering,
        watch: watch,
      );
    }

    if (answer is Future<Destination?>) {
      return answer.then(
        // After an await: what the rest of the chain reads is followed
        // too, next to what was read before the await (not in its place),
        // while this run is still the latest one.
        (to) => track && watch != null && !_disposed
            ? watch.track(() => next(to))
            : next(to),
        onError: (Object e, StackTrace s) =>
            _failed(uri, chain, e, s, track, recovering, watch),
      );
    }
    return next(answer);
  }

  /// [decision], after logging the chain that led to it when
  /// [debugRedirects] is on (debug builds only).
  _Decision _traced(List<Uri> chain, _Decision decision) {
    if (kDebugMode && debugRedirects) {
      final end = decision.stay
          ? 'stay'
          : decision.error != null
          ? 'error: ${decision.error}'
          : decision.match == null
          ? 'not found'
          : 'show ${decision.match!.c.name}';
      Lucia.logger.log(
        LogLevel.debug,
        'route ${chain.map(_nameOf).join(' → ')}: $end',
        tag: 'nav',
      );
    }
    return decision;
  }

  /// A failed navigation: reported, then [onError] may send it elsewhere
  /// (once: a failure while recovering shows the error page).
  FutureOr<_Decision> _failed(
    Uri target,
    List<Uri> chain,
    Object error,
    StackTrace stack,
    bool track,
    bool recovering,
    _GuardWatch? watch,
  ) {
    Lucia.recordError(
      error,
      stack,
      reason: 'navigation to ${_nameOf(target)} failed',
    );
    final handler = onError;
    if (handler != null && !recovering) {
      Destination? to;
      try {
        to = handler(error, target);
      } on Object catch (e, s) {
        Lucia.recordError(e, s, reason: 'Nav.onError failed');
      }
      if (to is _Stay) return _traced(chain, const _Decision.stay());
      if (to != null) {
        try {
          final redirect = _uriOf(to);
          return _decide(
            redirect,
            [...chain, redirect],
            track: track,
            recovering: true,
            watch: watch,
          );
        } on Object catch (e, s) {
          Lucia.recordError(e, s, reason: 'Nav.onError failed');
        }
      }
    }
    return _traced(chain, _Decision.missing(target, error));
  }

  /// Runs [guards] in order, until one answers. Guards that run after an
  /// `await` are called inside [watch] (when given and still open), so what
  /// they read before their own first `await` is followed too.
  FutureOr<Destination?> _runGuards(
    List<Guard> guards,
    NavRequest to, [
    _GuardWatch? watch,
  ]) {
    var i = 0;
    Object? first;
    for (; i < guards.length; i++) {
      final answer = guards[i](to);
      if (answer is Future || answer != null) {
        first = answer;
        break;
      }
    }
    if (first is! Future) return first as Destination?;
    return () async {
      final answer = await (first as Future<Object?>);
      if (answer != null) return answer as Destination;
      for (i++; i < guards.length; i++) {
        final guard = guards[i];
        final next = await (watch != null && !watch.closed && !_disposed
            ? watch.track(() => guard(to))
            : guard(to));
        if (next != null) return next;
      }
      return null;
    }();
  }

  String _nameOf(Uri uri) => _match(uri)?.c.name ?? uri.path;

  // ---------------------------------------------------------------- requests

  void _request(_Request request) {
    final token = _nextToken();
    request.token = token;
    final watch = request.watch = _newWatch();
    final decision = _decideTracked(request.uri, watch);
    if (decision is Future<_Decision>) {
      _wait(token);
      decision
          .whenComplete(() => _settled(token))
          .then(
            (d) => _holdForLeave(token, () {
              if (token != _token || _disposed) {
                request.done?.complete(null);
                request.land();
                _discard(watch);
                return;
              }
              _apply(request, d);
            }),
          );
    } else {
      _apply(request, decision);
    }
  }

  void _apply(_Request request, _Decision decision) {
    if (decision.stay) {
      request.done?.complete(null);
      if (_root.nodes.isEmpty) {
        _show(request, _Decision.missing(request.uri));
      } else {
        _discard(request.watch);
      }
      request.land();
      return;
    }
    _show(request, decision);
  }

  void _show(_Request request, _Decision decision) {
    final leaf = _PageNode(
      decision.match?.c,
      decision.match?.args ?? const [],
      decision.uri!,
      request.extra,
      decision.error,
    )..result = request.done;
    void change() {
      switch (request.op) {
        case _Op.restore:
          if (decision.uri == request.uri &&
              _restore(request.state, decision)) {
            return;
          }
          _goTo(leaf);
        case _Op.go || _Op.tab:
          _goTo(leaf);
        case _Op.push:
          _pushNode(leaf, replaceTop: false);
        case _Op.replace:
          final top = request.recovered ? _topPage() : null;
          if (top != null && top.c == null && _activePages().length <= 1) {
            // The error page is the whole visible stack: there is nothing
            // below it to keep, so the screen shows as go shows it, with
            // its parent screens (FR-55).
            _goTo(leaf);
          } else if (top != null && top.c == null && _removeNode(top)) {
            _pushNode(leaf, replaceTop: false);
          } else {
            _pushNode(leaf, replaceTop: true);
          }
        case _Op.pushClear:
          final keep = request.keep;
          _PageNode? kept;
          if (keep != null) {
            for (final page in _activePages().reversed) {
              if (keep(page.uri)) {
                kept = page;
                break;
              }
            }
          }
          if (kept == null) {
            _goTo(leaf);
          } else {
            _cutAbove(kept);
            _pushNode(leaf, replaceTop: false);
          }
      }
    }

    void done(bool applied) {
      if (!applied) {
        // A screen would not leave: stay, and put the URL back.
        request.done?.complete(null);
        _delegate.notify();
        request.land();
        _discard(request.watch);
        return;
      }
      _adopt(request.watch);
      if (request.replaceHistory) _provider.replaceNext = true;
      _changed();
      request.land();
    }

    if (request.force || _leaveGuards == 0) {
      change();
      done(true);
      return;
    }
    final answer = _transact(change, decision.uri);
    if (answer is bool) {
      done(answer);
      return;
    }
    final token = request.token;
    final waitToken = _token;
    _wait(waitToken);
    answer.whenComplete(() => _settled(waitToken)).then((ok) {
      if (_disposed) {
        request.done?.complete(null);
        request.land();
        _discard(request.watch);
        return;
      }
      if (!ok || token != _token) {
        done(false);
        return;
      }
      change();
      done(true);
    });
  }

  // ---------------------------------------------------------------- leave

  /// Leave checks registered by screens and [LeaveGuard]s, so a navigation
  /// with none to ask skips the check entirely.
  int _leaveGuards = 0;

  /// While a change runs inside [_transact]: the nodes it dropped, dropped
  /// for real only once the change is kept.
  List<_Node>? _deferred;

  /// Applies [change], or, when it removes screens with leave checks,
  /// undoes it and asks them first: true when it was applied, false when a
  /// screen said no; a future when one answers later (then [change] has
  /// not been applied yet and the caller applies it).
  FutureOr<bool> _transact(void Function() change, Uri? to) {
    final snapshot = _snapshot();
    final removed = <_Node>[];
    _deferred = removed;
    try {
      change();
    } finally {
      _deferred = null;
    }
    final asked = <_PageNode>[];
    void collect(_Node node) {
      switch (node) {
        case _PageNode():
          if (node.leaves.any((e) => e.enabled)) asked.add(node);
        case _ShellNode():
          node.stack.nodes.reversed.forEach(collect);
        case _TabsNode():
          for (final stack in node.stacks.reversed) {
            stack?.nodes.reversed.forEach(collect);
          }
        case _RootMarker():
          node.stack.nodes.reversed.forEach(collect);
      }
    }

    for (final node in removed.reversed) {
      collect(node);
    }
    if (asked.isEmpty) {
      removed.forEach(_drop);
      return true;
    }
    _restoreSnapshot(snapshot);
    final answer = _askLeave(asked, to);
    if (answer is bool) {
      if (answer) change();
      return answer;
    }
    return answer;
  }

  /// Bumped by every [_transactThen] that waits for a leave check, so only
  /// the newest of those still waiting is applied.
  int _leaveAsks = 0;

  /// The token current when the newest [_transactThen] still waiting for
  /// its leave check started, else null. A navigation or recheck of that
  /// token whose guards answer meanwhile is held back ([_holdForLeave])
  /// until the leave check answers: replaced when it says yes, landing
  /// when it says no.
  int? _leaveHoldToken;
  final List<void Function()> _heldForLeave = [];

  /// Runs [land] now, or once the leave check of a newer backTo, remove or
  /// tab reset answers when [token]'s navigation is waiting behind one.
  void _holdForLeave(int token, void Function() land) {
    if (_leaveHoldToken == token && !_disposed) {
      _heldForLeave.add(land);
    } else {
      land();
    }
  }

  /// Lands what [_holdForLeave] held back; each checks its token again.
  void _releaseHeld() {
    _leaveHoldToken = null;
    if (_heldForLeave.isEmpty) return;
    final held = List.of(_heldForLeave);
    _heldForLeave.clear();
    for (final land in held) {
      land();
    }
  }

  /// [_transact] for changes that complete on their own (backTo, a tab
  /// reset).
  void _transactThen(void Function() change, Uri? to) {
    // It reveals a screen lower in the stack: its guards run (as on back).
    void applied(Object? before) {
      _changed();
      _guardRevealed(before);
    }

    if (_leaveGuards == 0) {
      // Applied at once: it replaces a navigation still waiting for its
      // guards, as when a leave check says yes.
      _nextToken();
      final before = _topPage();
      change();
      applied(before);
      return;
    }
    // The token moves only once the change is applied: a change a leave
    // check refuses changes nothing, so it cancels no navigation or
    // recheck still waiting for its guards.
    final token = _token;
    final changes = _changes;
    final before = _topPage();
    final answer = _transact(change, to);
    if (answer is bool) {
      if (answer) {
        _nextToken();
        applied(before);
      }
      return;
    }
    // Counted as waiting, so a recheck meanwhile does not cancel it.
    final asked = ++_leaveAsks;
    // An older navigation or recheck still waiting for its guards does not
    // land before the answer (it would change what is shown and drop this
    // change): held back, it is replaced on a yes and lands on a no.
    _leaveHoldToken = token;
    _wait(token);
    answer.whenComplete(() => _settled(token)).then((ok) {
      // A newer leave check took over the held navigations.
      if (asked != _leaveAsks) return;
      // Dropped when refused, or when another navigation (a newer backTo,
      // remove or tab reset included) started or changed what is shown
      // meanwhile.
      try {
        if (ok && token == _token && changes == _changes && !_disposed) {
          _nextToken();
          final before = _topPage();
          change();
          applied(before);
        }
      } finally {
        _releaseHeld();
      }
    });
  }

  /// Asks the leave checks of [nodes], top screen first; stops at the
  /// first no.
  FutureOr<bool> _askLeave(List<_PageNode> nodes, Uri? to) {
    final checks = [
      for (final node in nodes)
        for (final entry in node.leaves.reversed)
          if (entry.enabled) entry,
    ];
    for (var i = 0; i < checks.length; i++) {
      final FutureOr<bool> answer;
      try {
        answer = checks[i].check(to);
      } on Object catch (e, s) {
        Lucia.recordError(e, s, reason: 'a leave check failed');
        return false;
      }
      if (answer is Future<bool>) {
        return () async {
          try {
            if (!await answer) return false;
            for (var j = i + 1; j < checks.length; j++) {
              if (!await checks[j].check(to)) return false;
            }
            return true;
          } on Object catch (e, s) {
            Lucia.recordError(e, s, reason: 'a leave check failed');
            return false;
          }
        }();
      }
      if (!answer) return false;
    }
    return true;
  }

  /// Back on a screen whose [LeaveGuard] said "ask first" (its `PopScope`
  /// stopped the pop): asks, then pops with [result].
  void _popAsked(_PageNode node, Object? result) {
    if (node.asking) return; // every PopScope of the page calls this
    node.asking = true;
    final pages = _activePages();
    final at = pages.indexOf(node);
    final to = at > 0 ? pages[at - 1].uri : null;
    void finish(bool ok) {
      node.asking = false;
      final route = node.route;
      if (ok && route != null && route.isCurrent) {
        route.navigator?.pop(result);
      }
    }

    final answer = _askLeave([node], to);
    if (answer is bool) {
      finish(answer);
    } else {
      answer.then(finish);
    }
  }

  Future<void> _fromPlatform(RouteInformation info) {
    final state = info.state;
    final first = _root.nodes.isEmpty && !_started;
    _started = true;
    final request = state is Map && state['lucia'] == 1
        ? _Request(_Op.restore, uri: info.uri, state: state)
        : _Request(
            _Op.go,
            uri: info.uri,
            extra: first && _startsAtInitial ? initialExtra : null,
          );
    final landed = request.landed = Completer<void>();
    _request(request);
    // Synchronous guards finished already: show it in this frame.
    if (landed.isCompleted) return SynchronousFuture<void>(null);
    // An async guard or leave check: the Router reports the location only
    // once it has landed, so the old one is not written back to the browser
    // meanwhile.
    return landed.future;
  }

  void _changed() {
    _changes++;
    if (_hasAppKeys) _claimKeys();
    if (_hasHooks) _enterScreens();
    final top = _topPage();
    if (top != null) {
      _current.value = top.uri;
      if (!identical(top, _reported)) {
        _reported = top;
        _report(top.c?.name ?? 'not found');
      }
    }
    _delegate.notify();
  }

  /// Reports a screen view (FR-64) with the frame after the one that shows
  /// the screen: logging, analytics and crash breadcrumbs (an analytics
  /// SDK may call into the platform) never delay the screen's first frame.
  /// While frames are off (the app is in the background) it reports at
  /// once.
  void _report(String name) {
    final binding = WidgetsBinding.instance;
    if (!binding.framesEnabled) {
      Lucia.screen(name);
      return;
    }
    _ScreenReports.add(this, name);
  }

  // ---------------------------------------------------------------- tabs

  void _selectTab(_TabsNode node, int i, [Destination? to]) {
    RangeError.checkValidIndex(i, node.tabs.tabs);
    if (to != null) {
      final c = to is _UrlDest ? _match(to.uri)?.c : _compiled[to._screen];
      final inTab =
          c != null &&
          c.steps.any((s) => identical(s.container, node.tabs) && s.tab == i);
      if (!inTab) {
        throw ArgumentError(
          'Lucia Nav: tabs.select($i, $to): that screen is not in tab $i.',
        );
      }
      _request(_Request(_Op.go, uri: _uriOf(to)));
      return;
    }
    if (i == node.index) {
      final stack = node.stacks[i];
      if (stack == null || stack.nodes.length <= 1) return;
      _transactThen(() {
        final dropped = stack.nodes.sublist(1);
        stack.nodes.removeRange(1, stack.nodes.length);
        dropped.forEach(_drop);
      }, (stack.nodes.first as _PageNode).uri);
      return;
    }
    final stack = node.stacks[i];
    final top = stack == null
        ? _uriOf(_tabStart(node.tabs, i))
        : (stack.nodes.last as _PageNode).uri;
    final token = _nextToken();
    final watch = _newWatch();
    final decision = _decideTracked(top, watch);
    void apply(_Decision d) {
      if (token != _token || d.stay) {
        _discard(watch);
        return;
      }
      if (d.uri == top && d.match != null && stack != null) {
        _adopt(watch);
        node.index = i;
        _changed();
      } else {
        _show(
          _Request(_Op.tab, uri: d.uri!)
            ..token = token
            ..watch = watch,
          d,
        );
      }
    }

    if (decision is Future<_Decision>) {
      // Counted as waiting, so a recheck meanwhile does not cancel it.
      _wait(token);
      decision
          .whenComplete(() => _settled(token))
          .then(
            (d) => _holdForLeave(token, () {
              if (_disposed) {
                _discard(watch);
              } else {
                apply(d);
              }
            }),
          );
    } else {
      apply(decision);
    }
  }

  /// Where tab [i] starts: its first screen, or [Tabs.initialOf] for a
  /// first screen with parameters.
  Destination _tabStart(Tabs tabs, int i) {
    final root = tabs.tabs[i];
    final start = tabs.initialOf?.call(i);
    if (start != null) return start;
    if (root is Screen) return root;
    throw StateError(
      'Lucia Nav: tab $i starts with ${root.path}, which has parameters. '
      'Give Tabs(initialOf: (i) => ...) or open it with '
      'tabs.select($i, screen(...)).',
    );
  }

  // ---------------------------------------------------------------- back

  Future<bool> _back(Object? result) async {
    // A dialog or sheet on the root navigator is over every screen, those
    // in tabs and shells included: it closes first.
    final root = _root.key.currentState;
    for (final route in _overlays.reversed) {
      if (identical(route.navigator, root) && route.isCurrent) {
        WidgetsBinding.instance.ensureVisualUpdate();
        return root!.maybePop(result);
      }
    }
    for (final level in _activeLevels().toList().reversed) {
      final state = level.stack.key.currentState;
      if (state != null) {
        // The frame that shows the pop, asked for now: maybePop decides
        // after an async hop, and a frame already scheduled draws it.
        WidgetsBinding.instance.ensureVisualUpdate();
        if (await state.maybePop(result)) return true;
      } else if (level.stack.nodes.length > 1) {
        final top = level.stack.nodes.removeLast();
        if (top is _PageNode) top.finish(result);
        _drop(top);
        _changed();
        _guardRevealed(top);
        return true;
      }
      final tabs = level.tabs;
      if (tabs != null && tabs.tabs.backToFirst && tabs.index != 0) {
        _selectTab(tabs, 0);
        return true;
      }
    }
    return false;
  }

  void _removed(_Stack stack, Page<Object?> page) {
    final at = stack.nodes.indexWhere((n) => identical(n.page, page));
    if (at == -1) return;
    final before = _topPage();
    final node = stack.nodes.removeAt(at);
    // A popped screen's result arrives through its route (`popped`).
    if (node is _PageNode) {
      _left(node);
      _release(node);
    } else {
      _drop(node);
    }
    _changed();
    _guardRevealed(before);
  }

  /// A pop (or backTo, remove, a tab reset) revealed a screen that no
  /// navigation decided just now (it was lower in the stack, its guards not
  /// followed): its guards run, as on [refresh], so a screen the stores no
  /// longer allow does not stay.
  void _guardRevealed(Object? before) {
    if (_disposed || identical(_topPage(), before)) return;
    _guardInputsChanged();
  }

  // ---------------------------------------------------------------- history

  RouteInformation? _configuration() {
    if (_root.nodes.isEmpty) return null;
    return RouteInformation(
      uri: _current.peek,
      state: {'lucia': 1, 's': _encode(_root)},
    );
  }

  /// The stacks in the tree, every tab's included.
  void _eachStack(void Function(_Stack stack) visit) {
    void walk(_Stack stack) {
      visit(stack);
      for (final node in stack.nodes) {
        switch (node) {
          case _ShellNode():
            walk(node.stack);
          case _TabsNode():
            for (final s in node.stacks) {
              if (s != null) walk(s);
            }
          default:
            break;
        }
      }
    }

    walk(_root);
  }

  /// Gives each app-given navigator key to the stack in the tree that asks
  /// for it. A shell or tabs that left and still animates out gives its key
  /// up and takes an internal one, so the key always reaches the navigator
  /// on screen and is never held by two navigators at once.
  void _claimKeys() {
    _eachStack((stack) {
      final key = stack.appKey;
      if (key == null) return;
      final owner = _keyOwners[key];
      if (identical(owner, stack)) return;
      if (owner != null) {
        // A new navigator: it needs observers no navigator holds.
        owner
          ..key = GlobalKey<NavigatorState>()
          .._observers = null;
      }
      stack.key = key;
      _keyOwners[key] = stack;
    });
  }

  /// Calls `onEnter` for the screens that joined the tree.
  void _enterScreens() {
    _eachStack((stack) {
      for (final node in stack.nodes) {
        if (node is! _PageNode || node.entered) continue;
        node.entered = true;
        final hook = node.c?.screen.onEnter;
        if (hook != null) _hook(hook, node, 'onEnter');
      }
    });
  }

  /// Calls `onLeave` for [node], and `onDispose` once its route is gone.
  void _left(_PageNode node) {
    if (node.left) return;
    node.left = true;
    final screen = node.c?.screen;
    if (screen == null || !screen._hooked) return;
    if (screen.onLeave case final hook?) _hook(hook, node, 'onLeave');
    final dispose = screen.onDispose;
    if (dispose == null) return;
    final route = node.route;
    // A route completes once it is disposed, after any exit animation.
    if (route is TransitionRoute<Object?>) {
      route.completed.then((_) => _hook(dispose, node, 'onDispose'));
    } else {
      _hook(dispose, node, 'onDispose');
    }
  }

  void _hook(void Function(NavState state) hook, _PageNode node, String name) {
    try {
      hook(NavState._(node));
    } on Object catch (e, s) {
      Lucia.recordError(e, s, reason: '$name of ${node.uri.path} failed');
    }
  }

  /// [node]'s extra for a history entry, through [extraCodec].
  Object? _encodeExtra(_PageNode node) {
    final codec = extraCodec;
    final extra = node.extra;
    if (codec == null || extra == null) return null;
    try {
      return codec.encode(extra);
    } on Object catch (e, s) {
      Lucia.recordError(e, s, reason: 'Nav.extraCodec could not encode');
      return null;
    }
  }

  Object? _decodeExtra(Object? encoded) {
    final codec = extraCodec;
    if (codec == null || encoded == null) return null;
    try {
      return codec.decode(encoded);
    } on Object catch (e, s) {
      Lucia.recordError(e, s, reason: 'Nav.extraCodec could not decode');
      return null;
    }
  }

  static Widget _defaultNotFound(Uri uri) => _NotFoundPage(uri);
}

/// Screen views waiting for the frame after the one that shows them. One
/// persistent frame callback serves every router: it is never removed, so
/// it holds no router, only this list.
abstract final class _ScreenReports {
  static final _queue = <({Nav nav, String name, int frame})>[];
  static int _frames = 0;
  static bool _hooked = false;

  static void add(Nav nav, String name) {
    final binding = WidgetsBinding.instance;
    if (!_hooked) {
      _hooked = true;
      binding.addPersistentFrameCallback(_onFrame);
    }
    _queue.add((nav: nav, name: name, frame: _frames));
    binding.ensureVisualUpdate();
  }

  static void forget(Nav nav) => _queue.removeWhere((r) => r.nav == nav);

  static void _onFrame(Duration _) {
    _frames++;
    if (_queue.isEmpty) return;
    // Queued before the previous frame began: that frame showed the screen.
    var due = 0;
    while (due < _queue.length && _queue[due].frame <= _frames - 2) {
      due++;
    }
    if (due > 0) {
      final reports = _queue.sublist(0, due);
      _queue.removeRange(0, due);
      for (final r in reports) {
        // A router whose app is gone (replaced, not disposed) stays quiet.
        if (r.nav._root.key.currentContext != null) Lucia.screen(r.name);
      }
    }
    if (_queue.isNotEmpty) {
      // Make sure that next frame comes, even on a still screen.
      final binding = WidgetsBinding.instance;
      binding.addPostFrameCallback((_) => binding.ensureVisualUpdate());
    }
  }
}

final class _Delegate extends RouterDelegate<RouteInformation>
    with ChangeNotifier {
  _Delegate(this.nav);
  final Nav nav;

  void notify() => notifyListeners();

  @override
  RouteInformation? get currentConfiguration => nav._configuration();

  @override
  Widget build(BuildContext context) => nav._buildRoot(context);

  @override
  Future<bool> popRoute() => nav._back(null);

  @override
  Future<void> setNewRoutePath(RouteInformation configuration) =>
      nav._fromPlatform(configuration);
}

final class _Parser extends RouteInformationParser<RouteInformation> {
  @override
  Future<RouteInformation> parseRouteInformation(RouteInformation info) =>
      SynchronousFuture(info);

  @override
  RouteInformation restoreRouteInformation(RouteInformation configuration) =>
      configuration;
}

/// Reports locations to the platform (the browser's address bar and
/// history) and hears the ones it sends: Flutter's own provider, except
/// that the multi-entry history is selected once instead of before every
/// report, so each navigation sends one platform message, not two.
final class _Provider extends RouteInformationProvider
    with WidgetsBindingObserver, ChangeNotifier {
  _Provider(this.nav, RouteInformation initial) : _value = initial;
  final Nav nav;

  /// The next report replaces the history entry (FR-57).
  bool replaceNext = false;

  bool _multiEntry = false;

  @override
  RouteInformation get value => _value;
  RouteInformation _value;

  RouteInformation _valueInEngine = RouteInformation(
    uri: Uri.parse(WidgetsBinding.instance.platformDispatcher.defaultRouteName),
  );

  @override
  void routerReportsNewRouteInformation(
    RouteInformation routeInformation, {
    RouteInformationReportingType type = RouteInformationReportingType.none,
  }) {
    final replace = replaceNext;
    replaceNext = false;
    _value = routeInformation;
    // Only a browser hears locations: the platform ignores them elsewhere
    // (`SystemNavigator.routeInformationUpdated`), so other platforms skip
    // encoding and sending a message on every navigation.
    if (!kIsWeb) return;
    if (!_multiEntry) {
      _multiEntry = true;
      SystemNavigator.selectMultiEntryHistory();
    }
    SystemNavigator.routeInformationUpdated(
      uri: routeInformation.uri,
      state: routeInformation.state,
      replace:
          replace ||
          switch (type) {
            RouteInformationReportingType.neglect => true,
            RouteInformationReportingType.navigate => false,
            RouteInformationReportingType.none => _sameLocation(
              _valueInEngine.uri,
              routeInformation.uri,
            ),
          },
    );
    _valueInEngine = routeInformation;
  }

  /// Same path, fragment and query (in any order).
  static bool _sameLocation(Uri a, Uri b) {
    if (a.path != b.path || a.fragment != b.fragment) return false;
    final qa = a.queryParametersAll;
    final qb = b.queryParametersAll;
    if (qa.length != qb.length) return false;
    for (final MapEntry(:key, value: va) in qa.entries) {
      final vb = qb[key];
      if (vb == null || vb.length != va.length) return false;
      final counts = <String, int>{};
      for (final v in va) {
        counts[v] = (counts[v] ?? 0) + 1;
      }
      for (final v in vb) {
        final n = counts[v];
        if (n == null || n == 0) return false;
        counts[v] = n - 1;
      }
    }
    return true;
  }

  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) WidgetsBinding.instance.addObserver(this);
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void dispose() {
    if (hasListeners) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async {
    if (_value != routeInformation) {
      _value = routeInformation;
      _valueInEngine = routeInformation;
      notifyListeners();
    }
    return true;
  }
}
