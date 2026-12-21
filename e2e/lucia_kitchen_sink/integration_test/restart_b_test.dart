// Kill and relaunch, part B (run after restart_a_test.dart, same device).
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/scenarios.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('B: a new process starts from what A saved', (t) async {
    final app = await launch(t);
    expect(app.marker.peek, 'from-run-a', reason: 'state saved by run A');
    expect(textOf('count'), 'Count 42');
    expect(textOf('note-0'), 'survives a kill');
    expect(textOf('opens'), 'Opens 2');
    expect(find.text('होम'), findsOneWidget);
    expect((t.widget(k('app-background')) as ColoredBox).color, const Color(0xFF101418));
    await t.runAsync(Lucia.clearPersisted);
    await close(t, app);
  });
}
