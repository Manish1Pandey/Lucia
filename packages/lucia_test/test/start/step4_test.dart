import 'package:flutter_test/flutter_test.dart';

import 'step3.dart';

void main() {
  testWidgets('tapping "Add one" adds one', (tester) async {
    count.value = 0; // start from a known number
    await tester.pumpWidget(const CounterApp());
    expect(find.text('Count: 0'), findsOneWidget);

    await tester.tap(find.text('Add one'));
    await tester.pump();

    expect(find.text('Count: 1'), findsOneWidget);
  });
}
