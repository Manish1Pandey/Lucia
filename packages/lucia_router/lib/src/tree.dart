part of 'router.dart';

/// A screen with its full path, parent screen and the way to reach it.
final class _Compiled {
  _Compiled(this.screen, this.segments, this.parent, this.params);

  final ScreenBase screen;
  final List<String> segments;
  final _Compiled? parent;

  /// The readers of the path parameters, in path order (made once).
  final List<Param<Object?>?> params;

  /// The guards that run for this screen, made on first use.
  List<Guard>? guards;

  /// From the top: the containers and screens on the way to this screen,
  /// this screen last.
  late final List<_Step> steps;

  String get template => '/${segments.join('/')}';
  String get name => screen.name ?? template;
  int get arity => screen._arity;

  Uri uriFor(
    List<Object?> args, [
    Map<String, Object> query = const {},
    String? fragment,
  ]) {
    var p = 0;
    final path = <String>[];
    String segment(String value) => Uri.encodeComponent(_escapeSegment(value));

    for (final s in segments) {
      if (s.startsWith(':')) {
        path.add(segment(params[p]!._format(args[p++])));
      } else if (s.startsWith('*')) {
        // The rest of the path: its slashes stay slashes.
        final rest = params[p]!._format(args[p++]);
        for (final piece in rest.split('/')) {
          path.add(segment(piece));
        }
      } else {
        path.add(Uri.encodeComponent(s));
      }
    }
    return Uri(
      path: '/${path.join('/')}',
      queryParameters: query.isEmpty ? null : query,
      fragment: fragment,
    );
  }
}

/// A path value as the text of its segment, so every value has a URL that
/// reads back the same. `Uri` (and browsers) treat `.` and `..` as dot
/// segments even written as `%2E`, and an empty segment reads as a
/// trailing slash, so those three are written as `%` (empty), `%2E` and
/// `%2E%2E` inside the segment (in the URL: `%25`, `%252E`, `%252E%252E`).
/// A value that itself starts with `%` gets its `%` signs written as `%25`
/// so it can never read as one of them. [_unescapeSegment] undoes it.
String _escapeSegment(String value) => switch (value) {
  '' => '%',
  '.' => '%2E',
  '..' => '%2E%2E',
  _ when value.startsWith('%') => value.replaceAll('%', '%25'),
  _ => value,
};

/// The value of a decoded segment: undoes exactly what [_escapeSegment]
/// writes, with no other decoding. A segment starting with `%` that is
/// none of those escapes (such as `%off` or `%41`, as an earlier release
/// wrote `%off` and `%41`) reads as its own text.
String _unescapeSegment(String text) {
  if (!text.startsWith('%')) return text;
  switch (text) {
    case '%':
      return '';
    case '%2E':
      return '.';
    case '%2E%2E':
      return '..';
  }
  for (var i = text.indexOf('%'); i >= 0; i = text.indexOf('%', i + 1)) {
    if (!text.startsWith('25', i + 1)) return text;
  }
  return text.replaceAll('%25', '%');
}

final class _Step {
  _Step.page(_Compiled this.page) : container = null, id = -1, tab = -1;
  _Step.container(NavItem this.container, this.id, this.tab) : page = null;

  final _Compiled? page;
  final NavItem? container;
  final int id;
  final int tab;
}

typedef _Match = ({_Compiled c, List<Object?> args});

/// The screens' paths as a tree of segments: matching a URL walks it once,
/// instead of trying every screen's pattern.
final class _Trie {
  _Trie({this.caseSensitive = true});

  /// Whether static segments must match letter case.
  final bool caseSensitive;
  final statics = <String, _Trie>{};
  _Trie? param;

  /// A `*rest` screen: takes every remaining segment.
  _Compiled? rest;
  _Compiled? screen;

  void add(List<String> segments, _Compiled c) {
    var node = this;
    for (final s in segments) {
      if (s.startsWith('*')) {
        node.rest = c;
        return;
      }
      node = s.startsWith(':')
          ? (node.param ??= _Trie(caseSensitive: caseSensitive))
          : node.statics.putIfAbsent(
              caseSensitive ? s : s.toLowerCase(),
              () => _Trie(caseSensitive: caseSensitive),
            );
    }
    node.screen = c;
  }

  static _Match? _read(_Compiled c, List<String> raw, Uri uri) {
    final args = List<Object?>.filled(raw.length, null);
    // An empty, `.` or `..` value is written escaped ([_escapeSegment]);
    // one that reaches here bare (an encoded slash such as `a%2F..%2Fb`)
    // is not a URL the router writes, so the URL opens no screen.
    bool bad(String v) => v.isEmpty || v == '.' || v == '..';
    final restAt = c.segments.isNotEmpty && c.segments.last.startsWith('*')
        ? raw.length - 1
        : -1;
    for (var p = 0; p < raw.length; p++) {
      final String text;
      if (p == restAt) {
        final pieces = raw[p].split('/');
        if (pieces.any(bad)) return null;
        final read = <String>[];
        for (final piece in pieces) {
          read.add(_unescapeSegment(piece));
        }
        text = read.join('/');
      } else {
        if (bad(raw[p])) return null;
        text = _unescapeSegment(raw[p]);
      }
      final value = c.params[p]!._parse(text);
      if (value == null) return null;
      args[p] = value;
    }
    for (final q in c.screen.query) {
      if (identical(q._read(uri), Query._invalid)) return null;
    }
    return (c: c, args: args);
  }

  /// Static segments are tried before parameters at every level, so the
  /// earliest static segment wins; a screen whose parameters or query do
  /// not read lets the next candidate try.
  _Match? match(List<String> parts, int i, List<String> raw, Uri uri) {
    if (i == parts.length) {
      final c = screen;
      if (c == null) return null;
      return _read(c, raw, uri);
    }
    final part = parts[i];
    final next = statics[caseSensitive ? part : part.toLowerCase()];
    if (next != null) {
      final found = next.match(parts, i + 1, raw, uri);
      if (found != null) return found;
    }
    final p = param;
    if (p != null) {
      raw.add(part);
      final found = p.match(parts, i + 1, raw, uri);
      if (found != null) return found;
      raw.removeLast();
    }
    // Last: a rest screen takes what is left (at least one segment).
    final r = rest;
    if (r != null) {
      raw.add(parts.sublist(i).join('/'));
      final found = _read(r, raw, uri);
      raw.removeLast();
      if (found != null) return found;
    }
    return null;
  }
}

final class _Decision {
  _Decision.allowed(
    this.uri,
    _Match this.match, {
    this.redirected = false,
    this.viaOnError = false,
  }) : stay = false,
       error = null;
  _Decision.missing(this.uri, [this.error])
    : match = null,
      stay = false,
      redirected = false,
      viaOnError = false;
  const _Decision.stay()
    : uri = null,
      match = null,
      stay = true,
      error = null,
      redirected = false,
      viaOnError = false;

  /// Whether [match] is where [Nav.onError] sent a failed navigation (a
  /// guard that threw, a redirect loop), not an answer of the guards.
  final bool viaOnError;

  /// Whether a guard sent the navigation somewhere else on the way to
  /// [match] (it is not the location first asked for).
  final bool redirected;

  final Uri? uri;
  final _Match? match;
  final bool stay;

  /// Why the error page shows instead of [uri]'s screen.
  final Object? error;
}

enum _Op { go, push, replace, restore, tab, pushClear }

final class _Request {
  _Request(
    this.op, {
    required this.uri,
    this.extra,
    this.done,
    this.state,
    this.replaceHistory = false,
    this.force = false,
    this.keep,
    this.recovered = false,
  });

  final _Op op;
  final Uri uri;
  final Object? extra;
  final Completer<Object?>? done;
  final Map<Object?, Object?>? state;
  final bool replaceHistory;

  /// Moved by the state (a guard re-run, new screens): leave checks are
  /// not asked.
  final bool force;

  /// [Nav.pushAndClear]: the screen to keep (and everything below it).
  final bool Function(Uri location)? keep;

  /// A guard recovered: this screen takes the place of the error page on
  /// top, opening where a push of it would (inside the shell or tab below
  /// it), not around it in new containers.
  final bool recovered;
  int token = 0;

  /// What the guards that decided this request read: followed from the
  /// moment it is shown, dropped when it is not.
  _GuardWatch? watch;

  /// For a location from the platform: completes once the request was
  /// shown, refused or replaced by a newer one.
  Completer<void>? landed;

  void land() {
    final l = landed;
    if (l != null && !l.isCompleted) l.complete();
  }
}

/// What one decision's guards read, along the whole redirect chain: one
/// tracker for the part before the first `await`, one more for each part
/// that resumes after one. A part that resumes adds to the watch, never
/// replaces what earlier parts read.
final class _GuardWatch {
  _GuardWatch(this.onStale);

  final void Function() onStale;
  final List<Tracker> _trackers = [];
  bool closed = false;

  /// Runs [fn], following what it reads (nothing once [closed]).
  R track<R>(R Function() fn) {
    if (closed) return fn();
    final tracker = Tracker(onStale);
    _trackers.add(tracker);
    return tracker.track(fn);
  }

  /// Stops following everything.
  void close() {
    closed = true;
    for (final t in _trackers) {
      t.unsubscribe();
    }
    _trackers.clear();
  }
}

/// One leave check of a screen ([ScreenBase.leave] or a [LeaveGuard]).
final class _LeaveEntry {
  _LeaveEntry(this.check, this.enabled);
  LeaveCheck check;
  bool enabled;
}

sealed class _Node {
  Page<Object?>? page;
}

final class _PageNode extends _Node {
  _PageNode(this.c, this.args, this.uri, this.extra, [this.error]);

  /// Null for the not-found page.
  final _Compiled? c;
  final List<Object?> args;
  final Uri uri;
  final Object? extra;

  /// Why the error page shows (null for a plain not-found page).
  final Object? error;
  final link = ScopeLink();
  Completer<Object?>? result;

  /// The stack it was placed in, and its route once shown.
  _Stack? home;
  Route<Object?>? route;

  /// The nearest screen below this one, in its stack, that owns stores.
  ScopeLink? below;

  /// Its leave checks, and whether they are being asked now.
  final leaves = <_LeaveEntry>[];
  bool asking = false;

  /// Whether its screen's `onEnter` and `onLeave` have been called.
  bool entered = false;
  bool left = false;

  bool get ownsStores => c?.screen.stores.isNotEmpty ?? false;

  void finish(Object? value) {
    final done = result;
    if (done != null && !done.isCompleted) done.complete(value);
  }
}

final class _ShellNode extends _Node {
  _ShellNode(this.shell, this.id)
    : stack = _Stack(
        observe: shell.observers,
        appKey: shell.navigatorKey,
        restorationId: 'lucia_shell',
        heroes: shell.heroes,
      );
  final Shell shell;
  final int id;
  final _Stack stack;
}

final class _TabsNode extends _Node {
  _TabsNode(this.tabs, this.id)
    : stacks = List<_Stack?>.filled(tabs.tabs.length, null);
  final Tabs tabs;
  final int id;
  final List<_Stack?> stacks;
  int index = 0;

  /// A new stack for tab [i].
  _Stack stackFor(int i) {
    final observers = tabs.observers;
    return _Stack(
      observe: observers == null ? null : () => observers(i),
      appKey: tabs.navigatorKeys?[i],
      restorationId: 'lucia_tab_$i',
      heroes: tabs.heroes,
    );
  }
}

/// Used only to drop a whole stack (the tree, or a tab's).
final class _RootMarker extends _Node {
  _RootMarker(this.stack, {this.retire = false});
  final _Stack stack;
  final bool retire;
}

final class _Stack {
  _Stack({
    GlobalKey<NavigatorState>? key,
    this.observe,
    this.appKey,
    this.restorationId = 'lucia_nav',
    bool heroes = true,
  }) : key = key ?? GlobalKey<NavigatorState>(),
       hero = heroes ? _QuietHeroController() : null;

  /// The navigator's restoration scope id: unique among the navigators
  /// that share a parent (the tabs of one container).
  final String restorationId;

  final nodes = <_Node>[];

  /// Screens whose stores live beside this stack's navigator, so they exist
  /// before any screen reads them and outlive the screen's exit animation.
  final owners = <_PageNode>[];

  /// The navigator's key: the app's [appKey] while this stack owns it
  /// (see `Nav._claimKeys`), an internal one otherwise.
  GlobalKey<NavigatorState> key;

  /// The key the app gave this stack's navigator (`Shell.navigatorKey`,
  /// `Tabs.navigatorKeys`).
  final GlobalKey<NavigatorState>? appKey;

  /// The navigator's hero controller; null with `heroes: false`.
  final _QuietHeroController? hero;

  /// The app's observers for this stack's navigator.
  final List<NavigatorObserver> Function()? observe;

  /// The navigator's observers: the router's own, then the app's. Made
  /// once, so the navigator keeps them across rebuilds.
  List<NavigatorObserver> observersFor(Nav nav) =>
      _observers ??= [_RouteWatch(nav), ...?observe?.call()];
  List<NavigatorObserver>? _observers;

  /// The nested navigator's widget, made once: a frame that rebuilds (a
  /// tab switch, a shell) leaves the navigator alone. Its hero controller
  /// sits above the part that rebuilds when the stack changes. Without
  /// one, the navigator gets none (not one from further up).
  Widget view(Nav nav) => _view ??= switch (hero) {
    final hero? => HeroControllerScope(
      controller: hero,
      child: _StackView(nav: nav, stack: this),
    ),
    null => HeroControllerScope.none(
      child: _StackView(nav: nav, stack: this),
    ),
  };
  Widget? _view;

  /// [view] kept alive in a scrolling tabs container.
  Widget alive(Nav nav) =>
      _alive ??= _KeepAlive(key: ObjectKey(this), child: view(nav));
  Widget? _alive;
}

/// One navigator on the visible path, with the tabs that own it.
typedef _Level = ({_Stack stack, _TabsNode? tabs});

extension _Tree on Nav {
  /// The navigators on the visible path, outermost first.
  Iterable<_Level> _activeLevels() sync* {
    _Stack? stack = _root;
    _TabsNode? tabs;
    while (stack != null) {
      yield (stack: stack, tabs: tabs);
      final top = stack.nodes.lastOrNull;
      tabs = null;
      switch (top) {
        case _ShellNode():
          stack = top.stack;
        case _TabsNode():
          tabs = top;
          stack = top.stacks[top.index];
        default:
          stack = null;
      }
    }
  }

  /// The visible stack's screens, bottom first: what back walks through.
  /// A container's screens count where the container is, so screens over
  /// it (`root: true`) come after them.
  List<_PageNode> _activePages() {
    final out = <_PageNode>[];
    void walk(_Stack? stack) {
      if (stack == null) return;
      for (final node in stack.nodes) {
        switch (node) {
          case _PageNode():
            out.add(node);
          case _ShellNode():
            walk(node.stack);
          case _TabsNode():
            walk(node.stacks[node.index]);
          case _RootMarker():
            break;
        }
      }
    }

    walk(_root);
    return out;
  }

  /// Removes every node above [target] (in its stack, and above the
  /// containers that hold it); false when it is not on the visible path.
  bool _cutAbove(_PageNode target) {
    bool cut(_Stack? stack) {
      if (stack == null) return false;
      final nodes = stack.nodes;
      for (var i = nodes.length - 1; i >= 0; i--) {
        final node = nodes[i];
        final found = switch (node) {
          _PageNode() => identical(node, target),
          _ShellNode() => cut(node.stack),
          _TabsNode() => cut(node.stacks[node.index]),
          _RootMarker() => false,
        };
        if (found) {
          final dropped = nodes.sublist(i + 1);
          nodes.removeRange(i + 1, nodes.length);
          dropped.forEach(_drop);
          return true;
        }
      }
      return false;
    }

    return cut(_root);
  }

  /// Removes [target] from its stack; false when it is not on the visible
  /// path or is the only screen of its stack.
  bool _removeNode(_PageNode target) {
    bool remove(_Stack? stack) {
      if (stack == null) return false;
      final nodes = stack.nodes;
      for (var i = nodes.length - 1; i >= 0; i--) {
        final node = nodes[i];
        if (identical(node, target)) {
          if (nodes.length == 1) return false;
          nodes.removeAt(i);
          _drop(node);
          return true;
        }
        final inner = switch (node) {
          _ShellNode() => remove(node.stack),
          _TabsNode() => remove(node.stacks[node.index]),
          _ => false,
        };
        if (inner) return true;
      }
      return false;
    }

    return remove(_root);
  }

  /// The visible top screen.
  _PageNode? _topPage() {
    _PageNode? top;
    _Stack? stack = _root;
    while (stack != null) {
      final last = stack.nodes.lastOrNull;
      stack = null;
      switch (last) {
        case _PageNode():
          top = last;
        case _ShellNode():
          stack = last.stack;
        case _TabsNode():
          stack = last.stacks[last.index];
        default:
          break;
      }
    }
    // A container on top of a stack: its screens come after the stack's.
    return top ?? _activePages().lastOrNull;
  }

  /// Completes the results of [node] and everything in it.
  void _drop(_Node node) {
    final deferred = _deferred;
    if (deferred != null) {
      // Inside a change that may be undone: dropped when it is applied.
      deferred.add(node);
      return;
    }
    switch (node) {
      case _PageNode():
        node.finish(null);
        _left(node);
        _release(node);
      case _ShellNode():
        node.stack.nodes.forEach(_drop);
        _retire(node.stack);
      case _TabsNode():
        for (final stack in node.stacks) {
          if (stack == null) continue;
          stack.nodes.forEach(_drop);
          _retire(stack);
        }
      case _RootMarker():
        node.stack.nodes.forEach(_drop);
        if (node.retire) _retire(node.stack);
    }
  }

  /// Lets a screen's stores go once its route has finished leaving.
  void _release(_PageNode node) {
    final stack = node.home;
    if (stack == null || !stack.owners.contains(node)) return;
    void remove() {
      if (stack.owners.remove(node) && !_disposed) _delegate.notify();
    }

    final route = node.route;
    if (route is TransitionRoute<Object?>) {
      route.completed.then((_) => remove());
    } else {
      remove();
    }
  }

  void _retire(_Stack stack) {
    WidgetsBinding.instance.addPostFrameCallback((_) => stack.hero?.dispose());
  }

  /// The URL of [page], a screen above [leaf] on its path. When writing
  /// it throws (a custom [Param.format] that refuses the value), the
  /// leaf's URL as it came, cut to [page]'s segments, is kept instead of
  /// throwing halfway through the change.
  Uri _parentUri(_Compiled page, _PageNode leaf) {
    try {
      return page.uriFor(leaf.args.sublist(0, page.arity));
    } on ArgumentError {
      final pieces = leaf.uri.pathSegments.take(page.segments.length);
      return Uri(path: '/${pieces.map(Uri.encodeComponent).join('/')}');
    }
  }

  /// Rebuilds the stack for [leaf] with its parents (go), keeping screens
  /// that stay (same screen, same location) and the other tabs' stacks.
  void _goTo(_PageNode leaf) {
    final c = leaf.c;
    final steps = c?.steps ?? [_Step.page(_notFoundCompiled)];
    final over = _overAt(steps);
    if (over == -1) {
      _fill(_root, steps, 0, leaf);
      return;
    }
    // Over everything: the parents fill their containers as usual, and the
    // `root: true` screen (with its children) goes on the root stack, over
    // them. Screens already there that stay are kept.
    final container = _root.nodes.lastIndexWhere((n) => n is! _PageNode);
    final old = <_PageNode>[];
    if (container != -1) {
      old.addAll(_root.nodes.sublist(container + 1).cast<_PageNode>());
      _root.nodes.removeRange(container + 1, _root.nodes.length);
    }
    final parentAt = steps.lastIndexWhere((s) => s.page != null, over - 1);
    if (parentAt == -1) {
      _fill(_root, const [], 0, leaf);
    } else {
      final parent = steps[parentAt].page!;
      final args = leaf.args.sublist(0, parent.arity);
      _fill(
        _root,
        steps.sublist(0, parentAt + 1),
        0,
        _PageNode(parent, args, _parentUri(parent, leaf), null),
      );
    }
    final kept = <_Node>{};
    var k = 0;
    for (var i = over; i < steps.length; i++) {
      final page = steps[i].page;
      if (page == null) continue;
      final isLeaf = i == steps.length - 1;
      final uri = isLeaf ? leaf.uri : _parentUri(page, leaf);
      final previous = k < old.length ? old[k] : null;
      k++;
      if (previous != null &&
          identical(previous.c, page) &&
          previous.uri == uri &&
          (!isLeaf || (leaf.result == null && leaf.extra == null))) {
        kept.add(previous);
        _place(_root, previous);
      } else {
        _place(
          _root,
          isLeaf
              ? leaf
              : _PageNode(page, leaf.args.sublist(0, page.arity), uri, null),
        );
      }
    }
    for (final node in old) {
      if (!kept.contains(node)) _drop(node);
    }
  }

  /// The index of the first `root: true` screen in [steps] that is inside a
  /// container, or -1.
  static int _overAt(List<_Step> steps) {
    var inContainer = false;
    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      if (step.container != null) inContainer = true;
      if (inContainer && (step.page?.screen.root ?? false)) return i;
    }
    return -1;
  }

  /// The tree's shape (which nodes each stack holds, each tabs' index), to
  /// undo a change a leave check refused.
  List<Object> _snapshot() {
    final out = <Object>[];
    void walk(_Stack stack) {
      out
        ..add(stack)
        ..add(List<_Node>.of(stack.nodes))
        ..add(List<_PageNode>.of(stack.owners));
      for (final node in stack.nodes) {
        switch (node) {
          case _ShellNode():
            walk(node.stack);
          case _TabsNode():
            out
              ..add(node)
              ..add(node.index)
              ..add(List<_Stack?>.of(node.stacks));
            for (final s in node.stacks) {
              if (s != null) walk(s);
            }
          default:
            break;
        }
      }
    }

    walk(_root);
    return out;
  }

  void _restoreSnapshot(List<Object> snapshot) {
    var i = 0;
    while (i < snapshot.length) {
      final item = snapshot[i];
      if (item is _Stack) {
        item.nodes
          ..clear()
          ..addAll(snapshot[i + 1] as List<_Node>);
        item.owners
          ..clear()
          ..addAll(snapshot[i + 2] as List<_PageNode>);
      } else {
        final tabs = item as _TabsNode;
        tabs.index = snapshot[i + 1] as int;
        final stacks = snapshot[i + 2] as List<_Stack?>;
        for (var t = 0; t < stacks.length; t++) {
          tabs.stacks[t] = stacks[t];
        }
      }
      i += 3;
    }
  }

  void _fill(_Stack stack, List<_Step> steps, int from, _PageNode leaf) {
    final old = List<_Node>.of(stack.nodes);
    stack.nodes.clear();
    final kept = <_Node>{};
    var pos = 0;
    for (var i = from; i < steps.length; i++) {
      final step = steps[i];
      final previous = pos < old.length ? old[pos] : null;
      final page = step.page;
      if (page != null) {
        final isLeaf = i == steps.length - 1;
        if (isLeaf) {
          final same =
              previous is _PageNode &&
              identical(previous.c, leaf.c) &&
              previous.uri == leaf.uri &&
              leaf.result == null &&
              leaf.extra == null;
          final node = same ? previous : leaf;
          if (same) kept.add(previous);
          _place(stack, node);
        } else {
          final uri = _parentUri(page, leaf);
          if (previous is _PageNode &&
              identical(previous.c, page) &&
              previous.uri == uri) {
            kept.add(previous);
            _place(stack, previous);
          } else {
            _place(
              stack,
              _PageNode(page, leaf.args.sublist(0, page.arity), uri, null),
            );
          }
        }
        pos++;
        continue;
      }
      final container = step.container!;
      final _Node node;
      if (container is Tabs) {
        final reuse =
            previous is _TabsNode && identical(previous.tabs, container)
            ? previous
            : null;
        final tabs = reuse ?? _TabsNode(container, step.id);
        if (reuse != null) kept.add(reuse);
        tabs.index = step.tab;
        _fill(
          tabs.stacks[step.tab] ??= tabs.stackFor(step.tab),
          steps,
          i + 1,
          leaf,
        );
        if (reuse == null && !container.lazy) _openTabs(tabs, i + 1);
        node = tabs;
      } else {
        final shell = container as Shell;
        final reuse = previous is _ShellNode && identical(previous.shell, shell)
            ? previous
            : null;
        final created = reuse ?? _ShellNode(shell, step.id);
        if (reuse != null) kept.add(reuse);
        _fill(created.stack, steps, i + 1, leaf);
        node = created;
      }
      _place(stack, node);
      break;
    }
    for (final node in old) {
      if (!kept.contains(node)) _drop(node);
    }
  }

  void _place(_Stack stack, _Node node) {
    if (node is _PageNode && node.page == null) {
      ScopeLink? below;
      for (final n in stack.nodes.reversed) {
        if (n is _PageNode && n.ownsStores) {
          below = n.link;
          break;
        }
      }
      node.below = below;
      node.home = stack;
      if (node.ownsStores) stack.owners.add(node);
    }
    stack.nodes.add(node);
  }

  /// Opens the first screen of every tab not opened yet (`lazy: false`),
  /// when its guards allow it right away. [from] is the index of the tab
  /// root in its steps.
  void _openTabs(_TabsNode tabs, int from) {
    for (var t = 0; t < tabs.stacks.length; t++) {
      if (tabs.stacks[t] != null) continue;
      final Uri uri;
      try {
        uri = _uriOf(_tabStart(tabs.tabs, t));
      } on StateError {
        continue; // a first screen with parameters and no initialOf
      }
      final decision = _decideQuietly(uri);
      if (decision is! _Decision) continue;
      final match = decision.match;
      if (match == null || decision.uri != uri) continue;
      _fill(
        tabs.stacks[t] = tabs.stackFor(t),
        match.c.steps,
        from,
        _PageNode(match.c, match.args, uri, null),
      );
    }
  }

  /// Pushes [leaf] in the deepest visible container it belongs to.
  void _pushNode(_PageNode leaf, {required bool replaceTop}) {
    final steps = leaf.c?.steps ?? [_Step.page(_notFoundCompiled)];
    if (_overAt(steps) != -1) {
      if (replaceTop) {
        final top = _topPage();
        if (top != null) _removeNode(top);
      }
      _place(_root, leaf);
      return;
    }
    var stack = _root;
    var i = 0;
    // Walk down the containers the destination shares with the screen.
    while (i < steps.length - 1) {
      final step = steps[i];
      final top = stack.nodes.lastOrNull;
      final container = step.container;
      if (container == null) {
        i++;
        continue;
      }
      if (container is Tabs &&
          top is _TabsNode &&
          identical(top.tabs, container)) {
        final tab = top.stacks[step.tab];
        top.index = step.tab;
        if (tab == null || tab.nodes.isEmpty) {
          _fill(
            top.stacks[step.tab] ??= top.stackFor(step.tab),
            steps,
            i + 1,
            leaf,
          );
          return;
        }
        stack = tab;
        i++;
        continue;
      }
      if (container is Shell &&
          top is _ShellNode &&
          identical(top.shell, container)) {
        stack = top.stack;
        i++;
        continue;
      }
      break;
    }
    if (replaceTop && stack.nodes.isNotEmpty) {
      _drop(stack.nodes.removeLast());
    }
    // A container the screen is not in yet: open it around the screen.
    final next = steps.indexWhere((s) => s.container != null, i);
    if (next != -1 && next < steps.length - 1) {
      final wrapper = _Stack();
      _fill(wrapper, steps, next, leaf);
      for (final node in wrapper.nodes) {
        _place(stack, node);
      }
      return;
    }
    _place(stack, leaf);
  }

  static final _notFoundCompiled = () {
    final screen = Screen('/', () => const SizedBox());
    final c = _Compiled(screen, const [], null, const []);
    c.steps = const [];
    return c;
  }();

  // ---------------------------------------------------------------- encode

  List<Object?> _encode(_Stack stack) => [
    for (final node in stack.nodes)
      switch (node) {
        _PageNode() => {
          'u': node.uri.toString(),
          if (_encodeExtra(node) case final e?) 'e': e,
        },
        _ShellNode() => {'c': node.id, 's': _encode(node.stack)},
        _TabsNode() => {
          'c': node.id,
          'i': node.index,
          't': [for (final s in node.stacks) s == null ? null : _encode(s)],
        },
        _RootMarker() => null,
      },
  ];

  /// Rebuilds the tree from a history entry (FR-57, FR-65). False when the
  /// entry does not fit the current screens.
  bool _restore(Map<Object?, Object?>? state, _Decision top) {
    final encoded = state?['s'];
    if (encoded is! List || encoded.isEmpty) return false;
    if (!_valid(encoded)) return false;
    final rebuilt = _Stack();
    final kept = <_Node>{};
    _decodeInto(rebuilt, encoded, _root.nodes, kept);
    final old = List<_Node>.of(_root.nodes);
    _root.nodes
      ..clear()
      ..addAll(rebuilt.nodes);
    _root.owners.retainWhere(kept.contains);
    for (final node in rebuilt.owners) {
      if (!_root.owners.contains(node)) _root.owners.add(node);
    }
    for (final node in old) {
      if (!kept.contains(node)) _drop(node);
    }
    final shown = _activePages().lastOrNull;
    if (shown == null || shown.uri != top.uri) {
      return false;
    }
    return true;
  }

  /// Whether [encoded] is a history entry these screens can rebuild, so
  /// decoding (which changes reused nodes) never stops half-way.
  bool _valid(Object? encoded) {
    if (encoded is! List) return false;
    for (final raw in encoded) {
      if (raw is! Map) return false;
      if (raw['u'] is String) {
        if (Uri.tryParse(raw['u'] as String) == null) return false;
        continue;
      }
      final id = raw['c'];
      if (id is! int || id < 0 || id >= _containers.length) return false;
      final container = _containers[id];
      if (container is Shell) {
        if (!_valid(raw['s'])) return false;
      } else if (container is Tabs) {
        final index = raw['i'];
        final stacks = raw['t'];
        if (index is! int || stacks is! List) return false;
        if (index < 0 || index >= container.tabs.length) return false;
        if (index >= stacks.length || stacks[index] is! List) return false;
        for (final s in stacks) {
          if (s != null && !_valid(s)) return false;
        }
      } else {
        return false;
      }
    }
    return true;
  }

  /// Decodes [encoded] into [stack]. Nodes of [old] (the stack's current
  /// nodes) at the same place with the same location are reused, so the
  /// screens that stay keep their state and routes; they go in [kept].
  void _decodeInto(
    _Stack stack,
    List<Object?> encoded,
    List<_Node> old,
    Set<_Node> kept,
  ) {
    var reusing = true;
    for (var at = 0; at < encoded.length; at++) {
      final item = encoded[at]! as Map<Object?, Object?>;
      final previous = reusing && at < old.length ? old[at] : null;
      final location = item['u'];
      if (location is String) {
        final uri = Uri.parse(location);
        if (previous is _PageNode && previous.uri == uri) {
          kept.add(previous);
          _place(stack, previous);
          continue;
        }
        reusing = false;
        final m = _match(uri);
        _place(
          stack,
          _PageNode(m?.c, m?.args ?? const [], uri, _decodeExtra(item['e'])),
        );
        continue;
      }
      final id = item['c']! as int;
      final container = _containers[id];
      if (container is Shell && item['s'] is List) {
        final reuse =
            previous is _ShellNode && identical(previous.shell, container)
            ? previous
            : null;
        final node = reuse ?? _ShellNode(container, id);
        final inner = item['s']! as List<Object?>;
        if (reuse != null) {
          kept.add(reuse);
          _redecode(node.stack, inner, kept);
        } else {
          reusing = false;
          _decodeInto(node.stack, inner, const [], kept);
        }
        _place(stack, node);
      } else if (container is Tabs && item['t'] is List) {
        final reuse =
            previous is _TabsNode && identical(previous.tabs, container)
            ? previous
            : null;
        final node = reuse ?? _TabsNode(container, id);
        final index = item['i']! as int;
        RangeError.checkValidIndex(index, node.stacks);
        final stacks = item['t']! as List<Object?>;
        if (reuse == null) reusing = false;
        // Decode first, so a bad entry leaves the reused node untouched.
        final decoded = List<_Stack?>.filled(node.stacks.length, null);
        final inner = <_Stack, List<Object?>>{};
        for (var i = 0; i < node.stacks.length; i++) {
          final s = i < stacks.length ? stacks[i] : null;
          if (s is! List) continue;
          final existing = reuse?.stacks[i];
          if (existing != null) {
            decoded[i] = existing;
            inner[existing] = s;
          } else {
            _decodeInto(decoded[i] = node.stackFor(i), s, const [], kept);
          }
        }
        if (decoded[index] == null) throw const FormatException();
        if (reuse != null) kept.add(reuse);
        for (final MapEntry(key: existing, value: s) in inner.entries) {
          _redecode(existing, s, kept);
        }
        for (var i = 0; i < node.stacks.length; i++) {
          final before = node.stacks[i];
          if (before != null && !identical(before, decoded[i])) {
            _drop(_RootMarker(before, retire: true));
          }
          node.stacks[i] = decoded[i];
        }
        node.index = index;
        _place(stack, node);
      } else {
        throw const FormatException();
      }
    }
  }

  /// Decodes [encoded] into the existing [stack] (a reused container's),
  /// keeping its navigator and the nodes that stay.
  void _redecode(_Stack stack, List<Object?> encoded, Set<_Node> kept) {
    final old = List<_Node>.of(stack.nodes);
    final scratch = _Stack();
    _decodeInto(scratch, encoded, old, kept);
    stack.nodes
      ..clear()
      ..addAll(scratch.nodes);
    stack.owners.retainWhere(kept.contains);
    for (final node in scratch.owners) {
      if (!stack.owners.contains(node)) stack.owners.add(node);
    }
    for (final node in old) {
      if (!kept.contains(node)) _drop(node);
    }
  }
}

/// The hero controller of a nested navigator. On every route change,
/// Flutter's controller shows the new page offstage for its first frame,
/// then after the frame walks both pages for heroes and puts the page back
/// on stage. When neither page holds a [Hero], no flight can start: the
/// page still goes offstage for that frame and back on stage after it, as
/// before, but the walk is skipped. Any [Hero] found, even in a nested
/// navigator or under a disabled [HeroMode], leaves it all to Flutter.
/// Until a flight has started in this navigator, no hero in it can be left
/// hidden by an earlier flight, so only the page being left is checked:
/// without a [Hero] there, no flight can start. The new page of a push is
/// not built yet, so it holds none.
final class _QuietHeroController extends HeroController {
  // Whether Flutter's controller has handled a change with heroes here.
  bool _flown = false;

  static bool _noHeroes(Route<dynamic>? a, Route<dynamic>? b) {
    var found = false;
    void visit(Element element) {
      if (found) return;
      if (element.widget is Hero) {
        found = true;
        return;
      }
      element.visitChildren(visit);
    }

    for (final route in [a, b]) {
      if (route is ModalRoute<dynamic>) {
        final context = route.subtreeContext;
        if (context is Element) context.visitChildren(visit);
        if (found) return false;
      }
    }
    return true;
  }

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    if (previousTopRoute == null || navigator!.userGestureInProgress) {
      super.didChangeTop(topRoute, previousTopRoute);
      return;
    }
    // The page being left is previousTopRoute.
    if (_flown
        ? !_noHeroes(topRoute, previousTopRoute)
        : !_noHeroes(previousTopRoute, null)) {
      _flown = true;
      super.didChangeTop(topRoute, previousTopRoute);
      return;
    }
    _stage(previousTopRoute, topRoute);
  }

  /// What Flutter's controller does to the pages when no hero flies.
  static void _stage(Route<dynamic> from, Route<dynamic> to) {
    if (to == from ||
        to is! PageRoute<dynamic> ||
        from is! PageRoute<dynamic>) {
      return;
    }
    final fromStatus = from.animation!.status;
    final toStatus = to.animation!.status;
    if (fromStatus == AnimationStatus.reverse) {
      if (from.animation!.value == 0.0) return;
    } else if (toStatus == AnimationStatus.forward) {
      if (to.animation!.value == 1.0) return;
    }
    to.offstage = to.animation!.value == 0.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (from.navigator == null || to.navigator == null) return;
      to.offstage = false;
    }, debugLabel: 'HeroController.startTransition');
  }
}
