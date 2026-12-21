// Kill and relaunch, part A: sign up, make a task, pick an accent; the
// process ends. restart_b_test.dart, run next as its own `flutter test`
// (a new process of the installed app), checks it all came back.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'e2e_test.dart' as e2e show close, createTask, k, launch, newEmail, signUp, step, tap, until;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('A: state before the process ends', (t) async {
    final app = await e2e.launch(t);
    await e2e.signUp(t, 'Restart', e2e.newEmail('restart'));
    await e2e.createTask(t, 'Survives a kill');
    await e2e.tap(t, e2e.k('tab-profile'), then: e2e.k('accent-violet'));
    await e2e.tap(t, e2e.k('accent-violet'));
    await e2e.until(t, () => app.settings.state.accent.name == 'violet', 'violet');
    await e2e.close(t, app);
    await e2e.step(t, const Duration(seconds: 2));
  });
}
