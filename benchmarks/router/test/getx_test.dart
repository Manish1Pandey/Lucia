// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:lucia_router_comparison/getx_app.dart' as app;

import 'support/harness.dart';

class GetXHarness extends Harness {
  @override
  String get name => 'getx';
  @override
  Widget createApp() => app.createApp();
  @override
  void openUrl(String url) => Get.offAllNamed(url);
  @override
  Future<Object?> pushDetail(int id) async =>
      Get.toNamed<String>(app.detailPath(id), id: 1);
  @override
  void pop(Object? result) => Get.back(result: result, id: 1);
  @override
  String get location => Get.currentRoute;
  @override
  int selectedTab(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
  @override
  Map<String, String> get knownFailures => const {
    'S2b':
        'Get.currentRoute follows the root navigator only, not the '
        'nested tab navigators',
    'S6b':
        'a URL deep link is Get.offAllNamed, which rebuilds the tab frame '
        "and loses the other tab's stack",
    'S7': 'nested navigators do not report their location to the engine',
    'S9':
        'no restoration: GetMaterialApp has no restorationScopeId and '
        'Get.toNamed is not restorable',
    'S10': 'no history state: browser back cannot return to a pushed screen',
  };

  @override
  void tearDown() {
    app.signOutWorker?.dispose();
    app.signedIn.value = false;
    Get.reset();
  }
}

void main() {
  runScenarios(GetXHarness());
  runBenchmarks(GetXHarness());
}
