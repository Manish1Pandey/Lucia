import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router_comparison/lucia_app.dart' as app;
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

class LuciaHarness extends Harness {
  @override
  String get name => 'lucia_router';
  @override
  Widget createApp() => app.createApp();
  @override
  void openUrl(String url) => app.nav.goUrl(url);
  @override
  Future<Object?> pushDetail(int id) => app.nav.push<String>(app.detail(id));
  @override
  void pop(Object? result) => app.nav.back(result);
  @override
  String get location => app.nav.location;
  @override
  int selectedTab(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
  @override
  Map<String, String> get webOnly => const {
    'S7': 'locations go to the platform only in a browser; passes with --platform chrome',
    'S10': 'browser history lives only in a browser; passes with --platform chrome',
  };
  @override
  void tearDown() {
    app.nav.dispose();
    app.auth.signOut();
  }
}

void main() {
  runScenarios(LuciaHarness());
  runBenchmarks(LuciaHarness());
}
