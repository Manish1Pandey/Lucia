// Every stack runs the same story; outputs must match the required ones.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_observe_comparison/common.dart';
import 'package:lucia_observe_comparison/scenario.dart';
import 'package:lucia_observe_comparison/stacks/all.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(prepareStacks);

  for (final make in stacks) {
    final name = make().name;
    group(name, () {
      for (final env in Env.values) {
        test(env.name, () async {
          final out = await runScenario(make(), env);
          final want = expected(env);
          expect(out.lines, want.lines, reason: 'log lines');
          expect(out.events, want.events, reason: 'analytics');
          expect(out.crashes, want.crashes, reason: 'crashes');
        });
      }
    });
  }
}
