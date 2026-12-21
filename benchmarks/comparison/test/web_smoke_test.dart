// Web smoke test: the Lucia shop session (search -> add -> badge, latest
// wins, error + retry) with no dart:io, so it runs on
// `flutter test --platform chrome`.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/lucia_shop.dart';
import 'package:lucia_comparison/shared.dart';

bool shows(String text) => find.text(text).evaluate().isNotEmpty;
bool showsPart(String text) => find.textContaining(text).evaluate().isNotEmpty;

void main() {
  testWidgets('LuciaShop: search, add, badge, latest wins, retry', (
    tester,
  ) async {
    final api = FakeApi();
    final field = find.byType(EditableText);
    await tester.pumpWidget(app(LuciaShop(api)));
    Builds.reset();

    // Search: three keystrokes 50 ms apart give one request.
    for (final q in ['a', 'ap', 'app']) {
      await tester.enterText(field, q);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(api.calls, 1);
    expect(shows('Add apple'), isTrue);
    expect(shows('Add pineapple'), isTrue);
    expect(shows('Add pear'), isFalse);

    // Add two products: badge and total update, results do not rebuild.
    Builds.reset();
    await tester.tap(find.text('Add apple'));
    await tester.pump();
    await tester.tap(find.text('Add pineapple'));
    await tester.pump();
    expect(shows('Cart: 2'), isTrue);
    expect(shows('Total: 120'), isTrue);
    expect(Builds.of('badge'), 2);
    expect(Builds.of('results'), 0);

    // A slow request overtaken by a fast one: the late answer loses.
    await tester.enterText(field, 'slow');
    await tester.pump(const Duration(milliseconds: 310));
    await tester.enterText(field, 'pea');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(shows('Add pear'), isTrue);
    expect(shows('Add peach'), isTrue);
    expect(shows('Add apple'), isFalse);

    // Failure shows an error with Retry; Retry recovers.
    api.fail = true;
    await tester.enterText(field, 'plum');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(showsPart('Error:'), isTrue);
    expect(shows('Retry'), isTrue);
    api.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(shows('Add plum'), isTrue);
    expect(showsPart('Error:'), isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
