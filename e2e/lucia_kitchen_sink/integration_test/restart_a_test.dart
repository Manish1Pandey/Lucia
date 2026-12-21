// Kill and relaunch, part A: saves state, then the app process ends.
// restart_b_test.dart, run next as a separate `flutter test` (a new
// process of the same installed app), checks it came back from disk.
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_kitchen_sink/src/app.dart';

import '../test/scenarios.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('A: save state before the process ends', (t) async {
    await t.runAsync(() async {
      await KitchenApp.setUpStorage();
      await Lucia.clearPersisted();
    });
    final app = await launch(t);
    app.counter.add(42);
    app.notes.add('survives a kill');
    app.marker.value = 'from-run-a';
    await waitText(t, 'count', 'Count 42');
    app.setLocale('hi');
    await tap(t, 'tab-settings', then: k('dark-on'));
    await tap(t, 'dark-on');
    await close(t, app);
    // Let FileStorage finish its background write before the process ends.
    await step(t, const Duration(seconds: 2));
  });
}
