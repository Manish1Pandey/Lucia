import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('PersistedCell rebuilds a Watch', (tester) async {
    Lucia.storage = MemoryStorage();
    final cell = PersistedCell('k', 0);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Watch((c) => Text('v${cell.value}')),
      ),
    );
    expect(find.text('v0'), findsOneWidget);
    cell.value = 1;
    await tester.pump();
    expect(find.text('v1'), findsOneWidget);
  });
}
