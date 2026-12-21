import 'package:integration_test/integration_test_driver.dart';

// The profile bench with four routers and rotated rounds runs longer than
// the default 20 minutes.
Future<void> main() => integrationDriver(timeout: const Duration(minutes: 60));
