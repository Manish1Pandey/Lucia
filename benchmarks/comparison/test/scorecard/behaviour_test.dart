// Not counted: proves each Lucia / GetX pair does the same job.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:lucia_comparison/scorecard/api.dart';
import 'package:lucia_comparison/scorecard/getx/t1_counter.dart' as g1;
import 'package:lucia_comparison/scorecard/getx/t2_load.dart' as g2;
import 'package:lucia_comparison/scorecard/getx/t3_search.dart' as g3;
import 'package:lucia_comparison/scorecard/getx/t4_scoped.dart' as g4;
import 'package:lucia_comparison/scorecard/getx/t5_submit.dart' as g5;
import 'package:lucia_comparison/scorecard/lucia/t1_counter.dart' as l1;
import 'package:lucia_comparison/scorecard/lucia/t2_load.dart' as l2;
import 'package:lucia_comparison/scorecard/lucia/t3_search.dart' as l3;
import 'package:lucia_comparison/scorecard/lucia/t4_scoped.dart' as l4;
import 'package:lucia_comparison/scorecard/lucia/t5_submit.dart' as l5;
import 'package:lucia_comparison/shared.dart' show SearchField;

Widget ltr(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

typedef Side = ({
  Widget Function() counter,
  Widget Function(Api) orders,
  Widget Function(Api, Widget Function(void Function(String))) search,
  Widget Function() clock,
  Widget Function(Api) pay,
});

final Map<String, Side> sides = {
  'Lucia': (
    counter: l1.counterView,
    orders: l2.ordersView,
    search: l3.searchView,
    clock: l4.clockView,
    pay: l5.payView,
  ),
  'GetX': (
    counter: g1.counterView,
    orders: g2.ordersView,
    search: g3.searchView,
    clock: g4.clockView,
    pay: g5.payView,
  ),
};

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
  Get.reset();
}

void main() {
  for (final MapEntry(key: name, value: side) in sides.entries) {
    testWidgets('$name t1 counter', (tester) async {
      await tester.pumpWidget(ltr(side.counter()));
      await tester.tap(find.text('Clicks: 0'));
      await tester.pump();
      await tester.tap(find.text('Clicks: 1'));
      await tester.pump();
      expect(find.text('Clicks: 2'), findsOneWidget);
      await unmount(tester);
    });

    for (final (label, api, shown) in [
      ('data', Api(), 'tea, cake'),
      ('empty', Api(orders: const []), 'No orders'),
    ]) {
      testWidgets('$name t2 load: $label', (tester) async {
        await tester.pumpWidget(ltr(side.orders(api)));
        expect(find.text('Loading'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text(shown), findsOneWidget);
        await unmount(tester);
      });
    }

    testWidgets('$name t3 search: debounced, latest wins', (tester) async {
      final api = Api();
      await tester.pumpWidget(
        ltr(side.search(api, (onChanged) => SearchField(onChanged: onChanged))),
      );
      for (final q in ['t', 'te', 'tea']) {
        await tester.enterText(find.byType(EditableText), q);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 300)); // debounce
      expect(api.searches, 1);
      await tester.enterText(find.byType(EditableText), 'tead');
      await tester.pump(
        const Duration(milliseconds: 310),
      ); // 'tea' still in flight
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('tead 1, tead 2'), findsOneWidget);
      expect(api.searches, 2);
      await unmount(tester);
    });

    testWidgets('$name t4 scoped: ticks, then stops when gone', (tester) async {
      await tester.pumpWidget(ltr(side.clock()));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('2 s'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      // A timer left running would fail the test ("A Timer is still pending").
      Get.reset();
    });

    for (final (label, fail, shown) in [
      ('paid', false, 'Paid'),
      ('declined', true, 'Failed: card declined'),
    ]) {
      testWidgets('$name t5 submit: $label', (tester) async {
        final api = Api(failPay: fail);
        await tester.pumpWidget(ltr(side.pay(api)));
        await tester.tap(find.text('Pay'));
        await tester.pump();
        expect(find.text('Paying'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text(shown), findsOneWidget);
        await unmount(tester);
      });
    }
  }
}
