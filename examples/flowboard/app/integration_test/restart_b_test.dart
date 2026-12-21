// Kill and relaunch, part B (after restart_a_test.dart on the same device).
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'e2e_test.dart' as e2e show close, k, launch, waitFor;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('B: a new process is still signed in, with the task and accent', (t) async {
    final app = await e2e.launch(t, signedOut: false);
    expect(app.session.user?.name, 'Restart', reason: 'session saved by run A');
    expect(app.settings.state.accent.name, 'violet');
    await e2e.waitFor(t, find.text('Survives a kill'));
    expect(e2e.k('new-task'), findsOneWidget);
    await app.session.signOut();
    await e2e.close(t, app);
  });
}
