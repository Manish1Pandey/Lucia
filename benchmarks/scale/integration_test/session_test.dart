// FR-37: the same scripted user session against either app, checking the
// behaviour at every step and recording startup, frame times, rebuilds,
// requests and memory. Pick the app with --dart-define=APP=lucia|bloc.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_scale/shared/backend.dart';
import 'package:lucia_scale/shared/keys.dart';
import 'package:lucia_scale/shared/metrics.dart';
import 'package:lucia_scale/shared/models.dart';
import 'package:lucia_scale/shared/start.dart';

const app = String.fromEnvironment('APP', defaultValue: 'lucia');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('FR-37 scripted session ($app)', (tester) async {
    final report = <String, Object?>{'app': app};
    final builds = <String, Map<String, int>>{};

    Future<void> until(
      Finder finder, {
      Duration timeout = const Duration(seconds: 15),
    }) async {
      final end = DateTime.now().add(timeout);
      while (finder.evaluate().isEmpty) {
        if (DateTime.now().isAfter(end)) {
          final shown = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).join(' | ');
          fail('Timed out waiting for $finder. On screen: $shown');
        }
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> frames(Duration d) async {
      final end = DateTime.now().add(d);
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> segment(String name, Future<void> Function() body) async {
      Metrics.reset();
      await binding.watchPerformance(body, reportKey: 'frames_$name');
      builds[name] = Map.of(Metrics.builds);
    }

    Future<void> tap(Key key) async {
      await tester.tap(find.byKey(key));
      await tester.pump();
    }

    Future<void> back() async {
      await tester.pageBack();
      await frames(const Duration(milliseconds: 400));
    }

    String text(Key key) => (tester.widget(find.byKey(key)) as Text).data!;

    // 1. Cold start with empty storage.
    final backend = await startApp(app, fresh: true);
    await until(find.byKey(K.signIn));
    while (Metrics.firstFrame == null) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    report['cold_start_ms'] = Metrics.firstFrame!.inMicroseconds / 1000;

    // 2. Log in: wrong password, then right.
    await segment('login', () async {
      await tester.enterText(find.byKey(K.email), 'ana@shop.dev');
      await tester.enterText(find.byKey(K.password), 'nope');
      await tap(K.signIn);
      await until(find.byKey(K.loginError));
      expect(text(K.loginError), 'Wrong email or password');
      await tester.enterText(find.byKey(K.password), 'secret1');
      await tap(K.signIn);
      await until(find.byKey(K.product(1)));
    });

    // 3. Scroll through all 5 pages.
    await segment('scroll', () async {
      final list = find.byKey(K.productList);
      while (find.byKey(K.product(100)).evaluate().isEmpty) {
        await tester.drag(list, const Offset(0, -600));
        await frames(const Duration(milliseconds: 120));
      }
      expect(find.byKey(K.product(100)), findsOneWidget);
    });

    // 4. Search as you type, then clear.
    await segment('search', () async {
      const query = 'Product 1';
      for (var i = 1; i <= query.length; i++) {
        await tester.enterText(find.byKey(K.search), query.substring(0, i));
        await frames(const Duration(milliseconds: 60));
      }
      await until(find.byKey(K.product(10)));
      expect(find.byKey(K.product(2)), findsNothing);
      await tester.enterText(find.byKey(K.search), '');
      await until(find.byKey(K.product(2)));
    });
    final requestsAfterSearch = backend.requests;

    // 5. Two products into the cart.
    await segment('detail', () async {
      await tap(K.product(3));
      await until(find.byKey(K.detailName));
      expect(text(K.detailName), 'Product 3');
      await tap(K.like);
      await tap(K.addToCart);
      await tap(K.addToCart);
      await back();
      await tap(K.product(7));
      await until(find.byKey(K.detailName));
      await tap(K.addToCart);
      await back();
      expect(text(K.cartBadge), 'Cart (3)');
    });

    // 6. Edit the cart.
    final p3 = Backend.catalog[2];
    final p7 = Backend.catalog[6];
    await segment('cart', () async {
      await tap(K.cartButton);
      await frames(const Duration(milliseconds: 400));
      expect(text(K.cartTotal), 'Total ${money(p3.cents * 2 + p7.cents)}');
      await tap(K.inc(7));
      await tap(K.dec(3));
      await tap(K.dec(3));
      expect(text(K.cartTotal), 'Total ${money(p7.cents * 2)}');
    });

    // 7. Checkout: missing address, declined card, then paid.
    await segment('checkout', () async {
      await tap(K.checkout);
      await frames(const Duration(milliseconds: 400));
      await tap(K.pay);
      await until(find.byKey(K.checkoutError));
      expect(text(K.checkoutError), 'Enter an address');
      await tester.enterText(find.byKey(K.address), '1 Main St');
      await tester.enterText(find.byKey(K.card), '0000');
      await tap(K.pay);
      await until(find.text('Card declined'));
      await tester.enterText(find.byKey(K.card), '4242');
      await tap(K.pay);
      await until(find.byKey(K.confirmation));
      expect(text(K.confirmation), 'Order #1 paid: ${money(p7.cents * 2)}');
      await tap(K.done);
      await frames(const Duration(milliseconds: 400));
      expect(text(K.cartBadge), 'Cart (0)');
    });

    // 8. Orders, settings, offline cache, sign out.
    await segment('settings', () async {
      await tap(K.ordersButton);
      await until(find.byKey(K.order(1)));
      await back();
      await tap(K.settingsButton);
      await frames(const Duration(milliseconds: 400));
      await tap(K.darkMode);
      await tap(K.offlineMode);
      await frames(const Duration(milliseconds: 200));
      await back();
      await tester.fling(find.byKey(K.productList), const Offset(0, 400), 1500);
      await until(find.byKey(K.offlineBanner));
      expect(find.byKey(K.product(1)), findsOneWidget); // saved products shown
      await tap(K.settingsButton);
      await frames(const Duration(milliseconds: 400));
      await tap(K.offlineMode);
      await tap(K.signOut);
      await until(find.byKey(K.signIn));
    });

    // 9. Restart in the same process with saved state: time from start to
    // the login screen on screen (storage opened, state restored).
    final restart = Stopwatch()..start();
    final warm = await startApp(app);
    await tester.pump();
    await until(find.byKey(K.signIn));
    await tester.pump();
    report['restart_ms'] = restart.elapsedMicroseconds / 1000;
    await tester.enterText(find.byKey(K.email), 'ana@shop.dev');
    await tester.enterText(find.byKey(K.password), 'secret1');
    await tap(K.signIn);
    await until(find.byKey(K.ordersButton));
    await tap(K.ordersButton);
    await until(find.byKey(K.order(1))); // order survived the restart
    expect(warm.offline, isFalse);

    report['builds'] = builds;
    report['builds_total'] = builds.values
        .expand((m) => m.values)
        .fold<int>(0, (a, b) => a + b);
    report['requests_through_search'] = requestsAfterSearch;
    report['rss_mb'] = ProcessInfo.currentRss / (1024 * 1024);
    report['max_rss_mb'] = ProcessInfo.maxRss / (1024 * 1024);
    binding.reportData = {...?binding.reportData, ...report};
  }, timeout: const Timeout(Duration(minutes: 5)));
}
