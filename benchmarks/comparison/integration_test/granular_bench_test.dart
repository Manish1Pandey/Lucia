// Device variant of test/granular_rebuild_bench_test.dart: the same scenarios
// and counts, run on a phone (the output lines start with `GRAN`). Not run
// on the desktop host; run with `flutter test integration_test/granular_bench_test.dart -d <device>`.
import 'package:integration_test/integration_test.dart';

import '../test/granular_rebuild_bench_test.dart' as granular;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  granular.main();
}
