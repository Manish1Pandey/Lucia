// Zero-setup saving (doc/start.md "Done. What next?" tip, guide §7/§9):
// a top-level PersistedCell in a screen and its widget test need no
// storage line; each test gets its own in-memory storage.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

final count = PersistedCell('count', 0);

class CounterApp extends StatelessWidget {
  const CounterApp({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Column(
      children: [
        Watch((context) => Text('Count: ${count.value}')),
        GestureDetector(
          onTap: () => count.value++,
          child: const Text('Add one'),
        ),
      ],
    ),
  );
}

class PayStore extends Store<int> {
  PayStore(this.pay) : super(0);
  final Future<void> Function() pay;
  late final payment = own(Mutation<void>());
  Future<void> run() => payment.run(pay);
}

void main() {
  testWidgets('start.md step 4 test, with count saved', (tester) async {
    count.value = 0;
    await tester.pumpWidget(const CounterApp());
    expect(find.text('Count: 0'), findsOneWidget);
    await tester.tap(find.text('Add one'));
    await tester.pump();
    expect(find.text('Count: 1'), findsOneWidget);
    expect(PersistedCell('count', 0).value, 1); // saved, read back at once
  });

  testWidgets('a Mutation screen without the Async classes', (tester) async {
    var calls = 0;
    final store = PayStore(() async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (++calls == 1) throw Exception('offline');
    });
    addTearDown(store.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Watch(
          (context) => store.payment.isRunning
              ? const Text('Paying')
              : GestureDetector(
                  onTap: store.run,
                  child: Text(
                    store.payment.error != null
                        ? 'Failed: ${store.payment.error}'
                        : store.payment.isIdle
                        ? 'Pay'
                        : 'Paid',
                  ),
                ),
        ),
      ),
    );
    await tester.tap(find.text('Pay'));
    await tester.pump();
    expect(find.text('Paying'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Failed: Exception: offline'), findsOneWidget);
    await tester.tap(find.textContaining('Failed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Paid'), findsOneWidget);
  });
}
