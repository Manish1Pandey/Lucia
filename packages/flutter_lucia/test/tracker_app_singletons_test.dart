import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart' show StoreTracker, disposeStoresAfterEachTest;
import 'package:flutter_test/flutter_test.dart';

// disposeStoresAfterEachTest must not dispose the library's app-lifetime
// singletons (LuciaScreen.size / pixelRatio, Lucia.locale) when they are
// first created inside a test: later tests would see dead cells.
Cell<int>? cart;

void main() {
  group('disposeStoresAfterEachTest keeps app singletons', () {
    disposeStoresAfterEachTest();

    testWidgets('first test creates the singletons', (tester) async {
      cart = Cell(0);
      // A tracker active while the singletons are first created leaves
      // them out of liveStores and does not dispose them on stop.
      final inner = StoreTracker.start();
      final mine = Cell(1);
      expect(LuciaScreen.size.state, isA<Size>());
      expect(LuciaScreen.pixelRatio.state, isA<double>());
      expect(Lucia.locale.state, isA<String>());
      expect(inner.liveStores, [mine]);
      inner.stop();
      expect(mine.isDisposed, isTrue);
      expect(LuciaScreen.size.isDisposed, isFalse);
      expect(LuciaScreen.pixelRatio.isDisposed, isFalse);
      expect(Lucia.locale.isDisposed, isFalse);
    });

    testWidgets('a later test still sees them live', (tester) async {
      expect(cart!.isDisposed, isTrue); // test stores are still cleaned up
      expect(LuciaScreen.size.isDisposed, isFalse);
      expect(LuciaScreen.pixelRatio.isDisposed, isFalse);
      expect(Lucia.locale.isDisposed, isFalse);

      tester.view.physicalSize = const Size(1500, 900);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final before = Lucia.locale.state;
      addTearDown(() => Lucia.locale.set(before));

      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Watch((_) => Text(
            '${LuciaScreen.size.state.width} ${LuciaScreen.pixelRatio.state} '
            '${Lucia.locale.state}')),
      ));
      Lucia.locale.set('de');
      await tester.pump();
      expect(find.text('500.0 3.0 de'), findsOneWidget);
    });
  });
}
