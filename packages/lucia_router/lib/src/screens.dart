part of 'router.dart';

/// Reads and writes one path or query parameter of type [T] (FR-54).
///
/// `String`, `int`, `double`, `num` and `bool` work without one. For an
/// enum use [Param.of]; for any other type give [parse] and [format].
///
/// The built-in readers accept only the text they write themselves (the
/// canonical form): `/items/16` opens item 16, while `/items/0x10`,
/// `/items/+16`, `/items/016` and `/items/%2016` show the not-found page.
/// So every screen has exactly one URL. Doubles are written by Dart's
/// `toString` (`1.5`, `2.0`), and `NaN` and infinities are refused.
///
/// A path parameter whose text is empty, `.` or `..` (or a `*rest` value
/// with such a piece, such as `a/../b` or `dir/`) is written escaped, as
/// `%25`, `%252E` and `%252E%252E` in the URL (a plain `%2E` would be read
/// as a dot segment by `Uri` and by browsers), and read back to the same
/// value: `/tags/%252E%252E` opens `tag('..')`, never another screen. A
/// value that itself starts with `%` has its `%` signs written as `%2525`.
final class Param<T> {
  /// A parameter read with [parse] (null when the text is not valid) and
  /// written with [format].
  const Param({required this.parse, required this.format});

  /// An enum parameter, written as the value's name.
  static Param<E> of<E extends Enum>(List<E> values) {
    final byName = values.asNameMap();
    return Param<E>(parse: (text) => byName[text], format: (e) => e.name);
  }

  /// Reads the value from the URL text, or returns null when it is not
  /// valid (the URL then shows the not-found screen).
  final T? Function(String text) parse;

  /// Writes the value into the URL.
  final String Function(T value) format;

  Object? _parse(String text) => parse(text);
  String _format(Object? value) => format(value as T);

  static Param<T>? _builtIn<T>() {
    final Object? param = switch (T) {
      const (String) => _string,
      const (int) => _int,
      const (double) => _double,
      const (num) => _num,
      const (bool) => _bool,
      _ => null,
    };
    return param as Param<T>?;
  }

  /// The built-in reader for [T] or `T?` (used by [Query]).
  static Param<Object?>? _builtInNullable<T>() {
    // `int?` has no type literal, so test what a list of T may hold.
    final list = <T>[];
    if (list is List<String?>) return _string;
    if (list is List<int?>) return _int;
    if (list is List<double?>) return _double;
    if (list is List<num?>) return _num;
    if (list is List<bool?>) return _bool;
    return null;
  }

  static const _string = Param<String>(parse: _identity, format: _identity);
  static const _int = Param<int>(parse: _parseInt, format: _str);
  static const _double = Param<double>(parse: _parseDouble, format: _str);
  static const _num = Param<num>(parse: _parseNum, format: _str);
  static const _bool = Param<bool>(parse: _parseBool, format: _str);

  static String _identity(String s) => s;
  static String _str(Object value) => '$value';

  static int? _parseInt(String s) {
    final value = int.tryParse(s);
    return value != null && '$value' == s ? value : null;
  }

  static double? _parseDouble(String s) {
    final value = double.tryParse(s);
    return value != null && value.isFinite && '$value' == s ? value : null;
  }

  static num? _parseNum(String s) {
    final value = num.tryParse(s);
    return value != null && value.isFinite && '$value' == s ? value : null;
  }

  static bool? _parseBool(String s) => switch (s) {
    'true' => true,
    'false' => false,
    _ => null,
  };
}

/// A typed query parameter, such as `?page=2` or `?tag=a&tag=b` (FR-56).
///
/// Declare it once, list it in the screen's `query:` so the router checks
/// it, and read it with `context.param(page)`, `nav.param(page)` or, in a
/// guard, `to.param(page)`. Write it with `screen.withParam(page, 2)`.
///
/// ```dart
/// final page = Query<int>('page', defaultValue: 1);
/// final search = Query<String?>('q'); // null when missing
/// final tags = Query.list<String>('tag');
/// ```
///
/// The value is read with the same canonical readers as path parameters
/// (`String`, `int`, `double`, `num`, `bool`; [param] for enums and other
/// types). On a screen that lists it, a value that does not read (`?page=x`,
/// `?page=02`) or a missing value without a default (a non-nullable [T]
/// without [defaultValue]) shows the not-found page. A value equal to the
/// default is left out of the URL.
final class Query<T> {
  /// A query parameter called [name]. When it is missing it reads as
  /// [defaultValue]; with no default, a nullable [T] reads as null and a
  /// non-nullable [T] is required.
  Query(this.name, {this.defaultValue, Param<T>? param})
    : _param = param ?? Param._builtInNullable<T>(),
      _list = false {
    if (_param == null) {
      throw ArgumentError(
        'Lucia Query "$name": $T has no built-in reader. Pass param: '
        'Param(parse: ..., format: ...) or Param.of(MyEnum.values).',
      );
    }
  }

  Query._list(this.name, this._param, T empty)
    : defaultValue = empty,
      _list = true;

  /// A parameter that may repeat (`?tag=a&tag=b`), read as a list of [E]
  /// (empty when missing).
  static Query<List<E>> list<E>(String name, {Param<E>? param}) {
    final reader = param ?? Param._builtInNullable<E>();
    if (reader == null) {
      throw ArgumentError(
        'Lucia Query "$name": $E has no built-in reader. Pass param: '
        'Param(parse: ..., format: ...) or Param.of(MyEnum.values).',
      );
    }
    return Query<List<E>>._list(name, reader, List<E>.unmodifiable(<E>[]));
  }

  /// The key in the URL.
  final String name;

  /// The value when the parameter is missing.
  final T? defaultValue;

  final Param<Object?>? _param;
  final bool _list;

  bool get _required => defaultValue == null && null is! T;

  /// The value in [uri], or [_invalid] when it does not read.
  Object? _read(Uri uri) {
    if (_list) {
      final texts = uri.queryParametersAll[name];
      if (texts == null || texts.isEmpty) return defaultValue;
      final values = (defaultValue as List).toList()..clear();
      for (final text in texts) {
        final value = _param!._parse(text);
        if (value == null) return _invalid;
        values.add(value);
      }
      return values; // a List<E>, made from the typed default
    }
    final text = uri.queryParameters[name];
    if (text == null) return _required ? _invalid : defaultValue;
    return _param!._parse(text) ?? _invalid;
  }

  /// The value in [uri]: the default when it is missing or does not read on
  /// a screen that does not list it. Throws when it is required and
  /// missing.
  T _value(Uri uri) {
    final value = _read(uri);
    if (!identical(value, _invalid)) return value as T;
    final fallback = defaultValue;
    if (fallback != null || null is T) return fallback as T;
    throw StateError(
      'Lucia Query "$name": $uri has no valid value. List the query in the '
      "screen's query: so a bad URL shows the not-found page, or give it a "
      'default.',
    );
  }

  /// [value] as URL text: null (left out) when it is the default or null,
  /// a list of texts for a list parameter.
  Object? _write(T value) {
    if (value == null) return null;
    if (_list) {
      final list = value as List;
      if (list.isEmpty) return null;
      return [for (final v in list) _param!._format(v)];
    }
    if (value == defaultValue) return null;
    return _param!._format(value);
  }

  static const _invalid = _Invalid();

  @override
  String toString() => 'Query<$T>($name)';
}

final class _Invalid {
  const _Invalid();
}

/// Asked before a screen leaves: true lets it go, false keeps it (FR-66).
/// May be async, to ask the user. [to] is where the app is going, or null
/// when it is going back.
typedef LeaveCheck = FutureOr<bool> Function(Uri? to);

/// A guard: returns null to go on, a destination to go there instead (a
/// screen, `Destination.url('/login')`, or `to.detour(login)` to come back
/// afterwards), or [Nav.stay] to cancel (FR-58). May be async.
typedef Guard = FutureOr<Destination?> Function(NavRequest to);

/// Where a navigation is going, as seen by a [Guard].
final class NavRequest {
  NavRequest._(this._nav, this.uri, this.screen, this.args, this.from);

  final Nav _nav;

  /// The location asked for.
  final Uri uri;

  /// The screen that matched it.
  final ScreenBase screen;

  /// Its typed path parameters, in path order.
  final List<Object?> args;

  /// The location shown before, or null on first launch.
  final Uri? from;

  /// The query parameters of [uri].
  Map<String, String> get query => uri.queryParameters;

  /// The typed query parameter [query] of [uri].
  T param<T>(Query<T> query) => query._value(uri);

  /// Redirects to [to] and remembers this location, so the app comes back
  /// here once the guards allow it: by itself when a store the guards read
  /// changes (`Nav.autoEndDetour`), or with `nav.endDetour()`.
  ///
  /// The location is kept in [to]'s URL (`/login?from=%2Forders%2F7`, the
  /// key is `Nav.detourKey`), so it survives a browser refresh and process
  /// death.
  Destination detour(Destination to) =>
      to._withQueryValue(_nav.detourKey, uri.toString());

  @override
  String toString() => 'NavRequest($uri)';
}

/// Something to navigate to: a screen without parameters, a screen with
/// its parameters (`user(42)`), or a URL (`Destination.url('/users/42')`).
sealed class Destination {
  Destination._();

  /// The screen at [location] (a path with an optional query), for links,
  /// and for guards that redirect by URL. An unknown location shows the
  /// not-found page.
  factory Destination.url(String location) = _UrlDest._parse;

  ScreenBase get _screen;
  List<Object?> get _args;

  /// Values are a `String` or a `List<String>`.
  Map<String, Object> get _query;

  /// The `#fragment`, or null.
  String? get _fragment;

  /// The same destination with query parameters.
  Destination withQuery(Map<String, String> query) =>
      _Dest(_screen, _args, query, _fragment);

  /// The same destination with a `#fragment` (`/help#billing`), kept in
  /// the location, browser history and restoration; read it with
  /// `context.navState?.fragment`.
  Destination withFragment(String fragment) =>
      _Dest(_screen, _args, _query, fragment);

  /// The same destination with the typed query parameter [query] set to
  /// [value] (left out of the URL when it is the default or null).
  Destination withParam<T>(Query<T> query, T value) =>
      _withQueryValue(query.name, query._write(value));

  /// The same destination with [key] set to [value] (removed when null).
  Destination _withQueryValue(String key, Object? value) {
    final query = Map<String, Object>.of(_query);
    if (value == null) {
      query.remove(key);
    } else {
      query[key] = value;
    }
    return _Dest(_screen, _args, query, _fragment);
  }
}

final class _Dest extends Destination {
  _Dest(this._screen, this._args, [this._query = const {}, this._fragment])
    : super._();
  @override
  final ScreenBase _screen;
  @override
  final List<Object?> _args;
  @override
  final Map<String, Object> _query;
  @override
  final String? _fragment;

  @override
  String toString() => 'Destination(${_screen.path}, $_args)';
}

final class _UrlDest extends Destination {
  _UrlDest(this.uri) : super._();
  _UrlDest._parse(String location) : this(Uri.parse(location));

  final Uri uri;

  @override
  ScreenBase get _screen =>
      throw StateError('Lucia Nav: $uri is a URL, not a screen');
  @override
  List<Object?> get _args => const [];
  @override
  Map<String, Object> get _query => uri.queryParametersAll.map(
    (k, v) => MapEntry(k, v.length == 1 ? v.single : v),
  );

  @override
  String? get _fragment => uri.hasFragment ? uri.fragment : null;

  @override
  Destination withQuery(Map<String, String> query) =>
      _UrlDest(uri.replace(queryParameters: query.isEmpty ? null : query));

  @override
  Destination withFragment(String fragment) =>
      _UrlDest(uri.replace(fragment: fragment));

  @override
  Destination _withQueryValue(String key, Object? value) {
    final query = Map<String, Object>.of(_query);
    if (value == null) {
      query.remove(key);
    } else {
      query[key] = value;
    }
    return _UrlDest(uri.replace(queryParameters: query.isEmpty ? null : query));
  }

  @override
  String toString() => 'Destination.url($uri)';
}

final class _Stay extends Destination {
  _Stay() : super._();
  @override
  ScreenBase get _screen => throw StateError('Nav.stay has no screen');
  @override
  List<Object?> get _args => const [];
  @override
  Map<String, Object> get _query => const {};
  @override
  String? get _fragment => null;

  @override
  String toString() => 'Nav.stay';
}

/// How a screen is shown (FR-61).
enum ScreenKind {
  /// A full page (default).
  page,

  /// A full page that slides up, can't be swiped away, and makes app bars
  /// show a close button.
  fullscreenDialog,

  /// A dialog over the current screen; it fades in over a barrier that
  /// closes it.
  dialog,

  /// A modal bottom sheet: slides up, closes from the barrier or when
  /// dragged down. `Nav.style` ([NavStyle]) sets its frame.
  sheet,
}

/// How a page screen animates in and out (FR-62).
final class ScreenTransition {
  const ScreenTransition._(this._name, [this._builder]);

  /// A custom transition.
  const ScreenTransition.custom(RouteTransitionsBuilder builder)
    : this._('custom', builder);

  /// The platform's own (default): on iOS and macOS a horizontal slide
  /// with the edge swipe back gesture, on Android a fade-forward slide with
  /// the predictive back gesture, elsewhere a zoom. [NavStyle.platform]
  /// can pick one platform's transitions everywhere.
  static const platform = ScreenTransition._('platform');

  /// Fades in.
  static const fade = ScreenTransition._('fade');

  /// Slides in from the right.
  static const slide = ScreenTransition._('slide');

  /// Slides up from the bottom.
  static const slideUp = ScreenTransition._('slideUp');

  /// Grows from the middle.
  static const scale = ScreenTransition._('scale');

  /// No animation.
  static const none = ScreenTransition._('none');

  /// Fades in ([fade], by GetX's name).
  static const fadeIn = fade;

  /// Slides in from the right ([slide], by GetX's name).
  static const rightToLeft = slide;

  /// Slides in from the left.
  static const leftToRight = ScreenTransition._('leftToRight');

  /// Slides down from the top.
  static const upToDown = ScreenTransition._('upToDown');

  /// Slides up from the bottom ([slideUp], by GetX's name).
  static const downToUp = slideUp;

  /// Zooms in from nothing, from the middle.
  static const zoom = ScreenTransition._('zoom');

  /// Opens from the middle line outwards, top and bottom.
  static const size = ScreenTransition._('size');

  /// Opens as a growing circle from the middle.
  static const circularReveal = ScreenTransition._('circularReveal');

  final String _name;
  final RouteTransitionsBuilder? _builder;

  @override
  String toString() => 'ScreenTransition.$_name';
}

/// An entry of `Nav(screens: ...)`: a screen, [Tabs] or a [Shell].
sealed class NavItem {
  const NavItem();
}

/// What all screens share; use [Screen], [Screen1], [Screen2] or
/// [Screen3].
sealed class ScreenBase extends NavItem {
  ScreenBase._(
    this.path, {
    this.name,
    this.children = const [],
    this.guard,
    this.stores = const [],
    this.kind = ScreenKind.page,
    this.transition,
    this.duration,
    this.query = const [],
    this.leave,
    this.root = false,
    this.opaque = true,
    this.maintainState = true,
    this.barrierColor,
    this.barrierDismissible = false,
    this.pageBuilder,
    this.guardPriority = 0,
    this.onEnter,
    this.onBuilt,
    this.onLeave,
    this.onDispose,
  });

  /// The path: absolute (`/users/:id`) at the top, relative (`posts`)
  /// under another screen. The last segment may be `*name`: it takes the
  /// rest of the path (one or more segments) as one `String` parameter,
  /// such as `Screen1<String>('/files/*path', ...)` for `/files/a/b.txt`.
  final String path;

  /// The name used for analytics and logs; the full path template when
  /// null (never the real ids, FR-64).
  final String? name;

  /// Screens shown on top of this one (FR-56).
  final List<NavItem> children;

  /// Runs before this screen and its children are shown (FR-58).
  final Guard? guard;

  /// Stores created when this screen is shown, readable by it and by the
  /// screens above it, disposed when it leaves (FR-59). Same factories as
  /// `Scope`.
  final List<Function> stores;

  /// How the screen is shown.
  final ScreenKind kind;

  /// How it animates; the `Nav` default when null.
  final ScreenTransition? transition;

  /// How long the animation takes; the platform's when null.
  final Duration? duration;

  /// The typed query parameters this screen reads. The router checks them
  /// when it matches a URL: a bad or missing required value shows the
  /// not-found page, like a bad path parameter.
  final List<Query<Object?>> query;

  /// Asked before this screen leaves: back (button, gesture, browser),
  /// `go`, `replace`, `backTo` or a tab reset. False keeps it. To ask only
  /// while there is something to lose, use a [LeaveGuard] widget in the
  /// screen instead.
  final LeaveCheck? leave;

  /// Whether the screen opens over everything: over the tabs or the shell
  /// it is declared in, hiding their frame (a tab bar, a side menu). Its
  /// parent screens stay in their tab underneath, and back goes to them.
  /// go_router calls this `parentNavigatorKey: rootKey`.
  final bool root;

  /// Whether the screen hides the one below it. With false the screen
  /// below stays visible (and keeps painting) under it, for a see-through
  /// page; pair it with a [barrierColor].
  final bool opaque;

  /// Whether the screen keeps its state while another screen covers it.
  final bool maintainState;

  /// A colour drawn over the screen below while this one shows (with
  /// [opaque] false); null draws nothing.
  final Color? barrierColor;

  /// Whether tapping the [barrierColor] area goes back.
  final bool barrierDismissible;

  /// Builds the screen's own [Page], for a page class of your own (such as
  /// Material's `MaterialPage` or a `CustomTransitionPage`-like page).
  /// Give the page `key: state.pageKey`; [kind], [transition], [duration],
  /// [opaque], [maintainState] and the barrier options then come from your
  /// page.
  ///
  /// ```dart
  /// pageBuilder: (state, child) => MaterialPage(key: state.pageKey, child: child),
  /// ```
  final Page<Object?> Function(NavState state, Widget child)? pageBuilder;

  /// Where this screen's [guard] runs among the guards of a navigation
  /// (`Nav.guard` and the parent screens' guards): lower runs first, like
  /// GetX middleware priority. Equal priorities keep the default order:
  /// `Nav.guard`, then parents before children.
  final int guardPriority;

  /// Called when the screen joins the stack, before it is built (GetX's
  /// `onPageCalled` and `onBindingsStart`: its [stores] are created next).
  final void Function(NavState state)? onEnter;

  /// Called after the frame that first shows the screen (GetX's
  /// `onPageBuilt`).
  final void Function(NavState state)? onBuilt;

  /// Called when the screen leaves the stack, as its exit animation starts.
  final void Function(NavState state)? onLeave;

  /// Called once the screen has finished leaving and its [stores] are gone
  /// (GetX's `onPageDispose`).
  final void Function(NavState state)? onDispose;

  /// Whether any lifecycle callback is set.
  bool get _hooked =>
      onEnter != null ||
      onBuilt != null ||
      onLeave != null ||
      onDispose != null;

  int get _arity;
  List<Param<Object?>?> get _params;
  Widget _build(List<Object?> args);

  @override
  String toString() => '$runtimeType($path)';
}

/// A screen without path parameters. It is also its own [Destination]:
/// `nav.go(home)`.
final class Screen extends ScreenBase implements Destination {
  /// A screen at [path] built by [builder].
  Screen(
    super.path,
    this.builder, {
    super.name,
    super.children,
    super.guard,
    super.stores,
    super.kind,
    super.transition,
    super.duration,
    super.query,
    super.leave,
    super.root,
    super.opaque,
    super.maintainState,
    super.barrierColor,
    super.barrierDismissible,
    super.pageBuilder,
    super.guardPriority,
    super.onEnter,
    super.onBuilt,
    super.onLeave,
    super.onDispose,
  }) : super._();

  /// Builds the screen.
  final Widget Function() builder;

  @override
  int get _arity => 0;
  @override
  List<Param<Object?>?> get _params => const [];
  @override
  Widget _build(List<Object?> args) => builder();

  @override
  ScreenBase get _screen => this;
  @override
  List<Object?> get _args => const [];
  @override
  Map<String, Object> get _query => const {};
  @override
  String? get _fragment => null;
  @override
  Destination withQuery(Map<String, String> query) =>
      _Dest(this, const [], query);
  @override
  Destination withFragment(String fragment) =>
      _Dest(this, const [], const {}, fragment);
  @override
  Destination withParam<T>(Query<T> query, T value) =>
      _withQueryValue(query.name, query._write(value));
  @override
  Destination _withQueryValue(String key, Object? value) =>
      _Dest(this, const [], {if (value != null) key: value});
}

/// A screen with one path parameter, opened with `nav.go(user(42))`:
/// `Screen1<int>('/users/:id', (id) => UserPage(id))`.
final class Screen1<A> extends ScreenBase {
  /// A screen at [path] (one `:param` in the full path) built by
  /// [builder]. [param] reads and writes a type other than the built-in
  /// ones.
  Screen1(
    super.path,
    this.builder, {
    this.param,
    super.name,
    super.children,
    super.guard,
    super.stores,
    super.kind,
    super.transition,
    super.duration,
    super.query,
    super.leave,
    super.root,
    super.opaque,
    super.maintainState,
    super.barrierColor,
    super.barrierDismissible,
    super.pageBuilder,
    super.guardPriority,
    super.onEnter,
    super.onBuilt,
    super.onLeave,
    super.onDispose,
  }) : super._();

  /// Builds the screen.
  final Widget Function(A a) builder;

  /// How the parameter is read and written.
  final Param<A>? param;

  /// The destination for [a].
  Destination call(A a) => _Dest(this, [a]);

  @override
  int get _arity => 1;
  @override
  List<Param<Object?>?> get _params => [param ?? Param._builtIn<A>()];
  @override
  Widget _build(List<Object?> args) => builder(args[0] as A);
}

/// A screen with two path parameters.
final class Screen2<A, B> extends ScreenBase {
  /// A screen at [path] (two `:params` in the full path) built by
  /// [builder].
  Screen2(
    super.path,
    this.builder, {
    this.param1,
    this.param2,
    super.name,
    super.children,
    super.guard,
    super.stores,
    super.kind,
    super.transition,
    super.duration,
    super.query,
    super.leave,
    super.root,
    super.opaque,
    super.maintainState,
    super.barrierColor,
    super.barrierDismissible,
    super.pageBuilder,
    super.guardPriority,
    super.onEnter,
    super.onBuilt,
    super.onLeave,
    super.onDispose,
  }) : super._();

  /// Builds the screen.
  final Widget Function(A a, B b) builder;

  /// How the first parameter is read and written.
  final Param<A>? param1;

  /// How the second parameter is read and written.
  final Param<B>? param2;

  /// The destination for [a] and [b].
  Destination call(A a, B b) => _Dest(this, [a, b]);

  @override
  int get _arity => 2;
  @override
  List<Param<Object?>?> get _params => [
    param1 ?? Param._builtIn<A>(),
    param2 ?? Param._builtIn<B>(),
  ];
  @override
  Widget _build(List<Object?> args) => builder(args[0] as A, args[1] as B);
}

/// A screen with three path parameters.
final class Screen3<A, B, C> extends ScreenBase {
  /// A screen at [path] (three `:params` in the full path) built by
  /// [builder].
  Screen3(
    super.path,
    this.builder, {
    this.param1,
    this.param2,
    this.param3,
    super.name,
    super.children,
    super.guard,
    super.stores,
    super.kind,
    super.transition,
    super.duration,
    super.query,
    super.leave,
    super.root,
    super.opaque,
    super.maintainState,
    super.barrierColor,
    super.barrierDismissible,
    super.pageBuilder,
    super.guardPriority,
    super.onEnter,
    super.onBuilt,
    super.onLeave,
    super.onDispose,
  }) : super._();

  /// Builds the screen.
  final Widget Function(A a, B b, C c) builder;

  /// How the first parameter is read and written.
  final Param<A>? param1;

  /// How the second parameter is read and written.
  final Param<B>? param2;

  /// How the third parameter is read and written.
  final Param<C>? param3;

  /// The destination for [a], [b] and [c].
  Destination call(A a, B b, C c) => _Dest(this, [a, b, c]);

  @override
  int get _arity => 3;
  @override
  List<Param<Object?>?> get _params => [
    param1 ?? Param._builtIn<A>(),
    param2 ?? Param._builtIn<B>(),
    param3 ?? Param._builtIn<C>(),
  ];
  @override
  Widget _build(List<Object?> args) =>
      builder(args[0] as A, args[1] as B, args[2] as C);
}

/// Tabs that each keep their own stack and state (FR-60).
///
/// ```dart
/// Tabs(
///   tabs: [feed, search, me],
///   builder: (context, tabs) => Scaffold(
///     body: tabs.view,
///     bottomNavigationBar: NavigationBar(
///       selectedIndex: tabs.index,
///       onDestinationSelected: tabs.select,
///       destinations: const [/* ... */],
///     ),
///   ),
/// )
/// ```
final class Tabs extends NavItem {
  /// Tabs whose first screens are [tabs].
  const Tabs({
    required this.tabs,
    required this.builder,
    this.backToFirst = true,
    this.container,
    this.initialOf,
    this.lazy = true,
    this.observers,
    this.navigatorKeys,
    this.heroes = true,
  });

  /// Each tab's first screen; its children open inside the tab. A first
  /// screen may have path parameters (`team(7)`): it opens with them from a
  /// link, from [initialOf], or with `tabs.select(i, team(7))`.
  final List<ScreenBase> tabs;

  /// Builds the frame around [TabsView.view].
  final Widget Function(BuildContext context, TabsView tabs) builder;

  /// Whether back on a tab's first screen goes to the first tab before
  /// leaving the app.
  final bool backToFirst;

  /// Lays out the tabs' navigators, to use something other than the
  /// default `IndexedStack` (a `PageView`, or building only some tabs).
  /// `children[i]` is tab `i`'s navigator, or an empty box for a tab not
  /// opened yet; each child keeps itself alive in a scrolling container,
  /// so every tab keeps its stack and state either way.
  final Widget Function(
    BuildContext context,
    TabsView tabs,
    List<Widget> children,
  )?
  container;

  /// Where tab `i` starts when it opens without a link: needed for a first
  /// screen with parameters (`(i) => team(session.teamId)`); return null
  /// to start at the first screen itself.
  final Destination? Function(int index)? initialOf;

  /// Whether a tab's first screen is built only when the tab is first
  /// selected (default). With false, every tab whose guards allow it at
  /// once opens with the tabs, so a `PageView` can swipe to it.
  final bool lazy;

  /// Observers for tab `i`'s navigator (`RouteAware`, analytics, Sentry),
  /// asked once when the tab's navigator is made. An observer watches one
  /// navigator, so return new ones for each tab.
  final List<NavigatorObserver> Function(int tab)? observers;

  /// Keys for the tabs' navigators, one per tab (go_router's
  /// `StatefulShellBranch.navigatorKey`): `navigatorKeys[i].currentState`
  /// is tab `i`'s navigator. A key always points at the tabs on screen;
  /// tabs still animating out after leaving hand theirs over.
  final List<GlobalKey<NavigatorState>>? navigatorKeys;

  /// Whether [Hero]s fly between the screens of a tab (default). Each
  /// tab's navigator then has its own [HeroController], which on every
  /// push and pop checks the page being left for heroes. With false, the
  /// tabs' navigators have no hero controller, as a plain nested
  /// [Navigator] has none: no hero flies inside a tab and that check is
  /// skipped. For apps without heroes in their tabs.
  final bool heroes;
}

/// A frame around screens, such as a side menu (FR-60).
final class Shell extends NavItem {
  /// A frame built by [builder] around the screen shown among [children].
  const Shell({
    required this.builder,
    required this.children,
    this.observers,
    this.navigatorKey,
    this.heroes = true,
  });

  /// Builds the frame; `child` shows the current screen.
  final Widget Function(BuildContext context, Widget child) builder;

  /// The screens shown inside the frame.
  final List<NavItem> children;

  /// Observers for the shell's navigator, asked each time the shell opens.
  /// An observer watches one navigator, so return new ones.
  final List<NavigatorObserver> Function()? observers;

  /// A key for the shell's navigator (go_router's `ShellRoute.navigatorKey`):
  /// `navigatorKey.currentState` is the navigator inside the frame. The key
  /// always points at the shell on screen; a shell still animating out
  /// after leaving hands it over.
  final GlobalKey<NavigatorState>? navigatorKey;

  /// Whether [Hero]s fly between the screens inside the frame (default).
  /// With false, the shell's navigator has no [HeroController], so no hero
  /// flies there and no push or pop checks its pages for heroes; see
  /// [Tabs.heroes].
  final bool heroes;
}

/// What a [Tabs] builder gets.
final class TabsView {
  TabsView._(this._nav, this._node);

  final Nav _nav;
  final _TabsNode _node;

  /// The tabs' content: put it in the body.
  late final Widget view;

  /// The selected tab.
  int get index => _node.index;

  /// How many tabs there are.
  int get length => _node.tabs.tabs.length;

  /// Shows tab [i]; on the selected tab, goes back to its first screen.
  /// With [to] (a screen in tab [i]), shows tab [i] at [to] with its parent
  /// screens.
  void select(int i, [Destination? to]) => _nav._selectTab(_node, i, to);

  /// Whether tab [i] has been opened (its navigator exists).
  bool isOpen(int i) => _node.stacks[i] != null;
}

/// One screen as it is shown: its location and how it was reached, like
/// go_router's `GoRouterState`. `context.navState` in a screen, `nav.state`
/// for the top screen, and the first argument of
/// [ScreenBase.pageBuilder].
final class NavState {
  NavState._(this._node);

  final _PageNode _node;

  /// The location, such as `/users/42?tab=2#bio`.
  Uri get uri => _node.uri;

  /// [uri] as text.
  String get location => _node.uri.toString();

  /// The screen's full path template, such as `/users/:id`; null on the
  /// not-found page.
  String? get path => _node.c?.template;

  /// The screen's `name:`, or [path] when it has none; null on the
  /// not-found page.
  String? get name => _node.c?.name;

  /// The screen; null on the not-found page.
  ScreenBase? get screen => _node.c?.screen;

  /// The typed path parameters, in path order.
  List<Object?> get args => _node.args;

  /// The query parameters.
  Map<String, String> get query => _node.uri.queryParameters;

  /// The `#fragment`, or null.
  String? get fragment => _node.uri.hasFragment ? _node.uri.fragment : null;

  /// The `extra` the screen was opened with.
  Object? get extra => _node.extra;

  /// What made the router show the error page instead (a guard that threw,
  /// too many redirects), or null.
  Object? get error => _node.error;

  /// The key of the screen's page: give it to the page a
  /// [ScreenBase.pageBuilder] builds.
  LocalKey get pageKey => ObjectKey(_node);

  @override
  String toString() => 'NavState($uri)';
}
