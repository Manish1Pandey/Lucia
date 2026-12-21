import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'data/api.dart';
import 'screens/board_screen.dart';
import 'screens/focus_screen.dart';
import 'screens/frame.dart';
import 'screens/insights_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/search_screen.dart';
import 'screens/sign_in_screen.dart';
import 'screens/task_screen.dart';
import 'state/board.dart';
import 'state/connection.dart';
import 'state/focus.dart';
import 'state/insights.dart';
import 'state/search.dart';
import 'state/session.dart';
import 'state/settings.dart';
import 'state/task_detail.dart';
import 'ui/theme.dart';

/// Everything one running Flowboard needs: network, stores and router.
/// Tests make their own, pointed at their own server.
final class App {
  App({
    String base = apiBase,
    Duration focusSecond = const Duration(seconds: 1),
  }) {
    net = Net(
      baseUrl: base,
      timeout: const Duration(seconds: 10),
      retry: const RetryPolicy(times: 1, delay: Duration(milliseconds: 400)),
      interceptors: [
        AuthInterceptor(token: () => session.token, refresh: session.expired),
        connection.watcher,
      ],
    );
    api = Api(net);
    session.api = api;
    board = Board(api);
    search = Search(api);
    insights = Insights(api);
    focus = FocusTimer(api, settings, insights, second: focusSecond);
    nav = _nav();
    // Load the signed-in user's data; drop it on sign-out.
    session.addListener(_sessionChanged);
    _sessionChanged();
  }

  String? _token;

  void _sessionChanged() {
    final token = session.peek?.token;
    if (token == _token) return;
    _token = token;
    if (token == null) {
      board.clear();
      insights.clear();
      focus.reset();
    } else {
      unawaited(board.refresh());
      unawaited(insights.refresh());
    }
  }

  final session = Session();
  final settings = Settings();
  final connection = Connection();
  late final Net net;
  late final Api api;
  late final Board board;
  late final Search search;
  late final Insights insights;
  late final FocusTimer focus;
  late final Nav nav;

  late final signIn = Screen(
    '/sign-in',
    () => SignInScreen(this),
    transition: ScreenTransition.fade,
  );
  late final boardTab = Screen(
    '/board',
    () => BoardScreen(this),
    children: [task],
  );
  late final task = Screen1<int>(
    'tasks/:id',
    (id) => TaskScreen(this, id),
    name: '/board/tasks/:id',
    stores: [(int id) => TaskDetail(id, api, board)],
    transition: ScreenTransition.fade,
    children: [deleteTask],
  );
  late final deleteTask = Screen1<int>(
    'delete',
    (id) => DeleteTaskDialog(this, id),
    kind: ScreenKind.dialog,
  );
  late final focusTab = Screen('/focus', () => FocusScreen(this));
  late final insightsTab = Screen('/insights', () => InsightsScreen(this));
  late final profileTab = Screen('/profile', () => ProfileScreen(this));
  late final searchScreen = Screen(
    '/search',
    () => SearchScreen(this),
    transition: ScreenTransition.slideUp,
  );

  Nav _nav() => Nav(
    initial: '/board',
    screens: [
      signIn,
      Tabs(
        tabs: [boardTab, focusTab, insightsTab, profileTab],
        builder: (context, tabs) => Frame(app: this, tabs: tabs),
      ),
      searchScreen,
    ],
    // lucia_router draws its sheets with widgets only; the create-task
    // sheet holds text fields, which need a Material ancestor.
    style: NavStyle(
      sheetFrame: (context, child) => Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        elevation: 1,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: child,
      ),
    ),
    // Runs again when the session changes: signing out (or the server
    // dropping the session) shows sign-in from anywhere.
    guard: (to) {
      final atSignIn = identical(to.screen, signIn);
      if (session.state == null) return atSignIn ? null : signIn;
      return atSignIn ? boardTab : null;
    },
  );

  /// The app widget.
  Widget widget() => Watch(
    (_) => MaterialApp.router(
      title: 'Flowboard',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(settings.state.accent),
      routerConfig: nav,
      restorationScopeId: 'flowboard',
    ),
  );

  void dispose() {
    session.removeListener(_sessionChanged);
    focus.dispose();
    nav.dispose();
    net.close();
  }
}
