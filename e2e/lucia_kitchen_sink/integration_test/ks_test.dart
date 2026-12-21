// The kitchen sink on a device, against tool/server.dart:
//   tool/e2e.sh <device> <host the device uses for this machine> integration_test/ks_test.dart
import 'package:integration_test/integration_test.dart';

import '../test/scenarios.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  scenarios();
}
