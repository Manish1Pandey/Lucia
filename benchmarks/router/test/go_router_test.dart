import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lucia_router_comparison/go_app.dart' as app;
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

class GoHarness extends Harness {
  GoHarness({this.urlReflectsPush = false});

  /// GoRouter.optionURLReflectsImperativeAPIs (default false).
  final bool urlReflectsPush;

  @override
  String get name => urlReflectsPush
      ? 'go_router (optionURLReflectsImperativeAPIs)'
      : 'go_router';
  @override
  Widget createApp() {
    GoRouter.optionURLReflectsImperativeAPIs = urlReflectsPush;
    return app.createApp();
  }

  @override
  void openUrl(String url) => app.router.go(url);
  @override
  Future<Object?> pushDetail(int id) =>
      app.router.push<String>(app.detailPath(id));
  @override
  void pop(Object? result) => app.router.pop(result);
  @override
  String get location => app.router.state.uri.toString();
  @override
  int selectedTab(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
  @override
  Map<String, String> get knownFailures => {
    if (!urlReflectsPush) ...{
      'S7':
          'push() is not reflected in the URL '
          '(optionURLReflectsImperativeAPIs defaults to false)',
      'S10':
          'push() makes no history entry, so browser back cannot return '
          'to the pushed screen',
    },
    'S9':
        'restoration brings back only the active branch; the inactive '
        "branch's stack comes back as its root",
  };

  @override
  void tearDown() {
    GoRouter.optionURLReflectsImperativeAPIs = false;
    app.router.dispose();
    app.signedIn.value = false;
  }
}

void main() {
  runScenarios(GoHarness());
  runScenarios(GoHarness(urlReflectsPush: true));
  runBenchmarks(GoHarness());
}
