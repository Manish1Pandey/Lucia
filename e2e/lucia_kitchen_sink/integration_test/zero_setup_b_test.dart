// "Saving needs no setup", part B (after zero_setup_a_test.dart, same device).
import 'package:flutter/foundation.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/zero_setup.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('B: a new process reads what A saved, with no setup', (t) async {
    firstRead();
    expect(Lucia.storage, isA<FileStorage>());
    expect(visits.peek, greaterThan(0), reason: 'saved by run A');
    expect(note.peek, 'run-a-${visits.peek}');
    debugPrint('ZERO_SETUP_B visits=${visits.peek} note=${note.peek} first_read_ms=${firstReadMicros / 1000}');
  });
}
