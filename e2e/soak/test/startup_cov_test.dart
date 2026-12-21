// Which Lucia code runs up to the first frame of the startup app: run with
// flutter test --coverage --coverage-package lucia --coverage-package flutter_lucia test/startup_cov_test.dart
import 'package:flutter_test/flutter_test.dart';

import 'alloc_profile_test.dart' show luciaApp;

void main() {
  testWidgets('startup app first frame', (t) async {
    await t.pumpWidget(luciaApp());
  });
}
