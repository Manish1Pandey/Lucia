// FR-46 FileSink (dart:io, so VM only). Moved out of v05_services_test.dart
// so the rest of that file also runs in the browser.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/file_log.dart';
import 'package:lucia/lucia.dart';

void main() {
  setUp(() {
    Lucia.env = LuciaEnv.development;
    Lucia.analytics = null;
    Lucia.crashes = null;
    Lucia.logger = Logger(level: LogLevel.off);
  });

  group('FR-46 log', () {
    test('FileSink writes lines and rolls over', () {
      final dir = Directory.systemTemp.createTempSync('lucia_log');
      addTearDown(() => dir.deleteSync(recursive: true));
      final sink = FileSink(dir, maxBytes: 200, keep: 2);
      final log = Logger(sinks: [sink]);
      for (var i = 0; i < 16; i++) {
        log.i('line $i ${'x' * 20}');
      }
      sink.close();
      final files = sink.files;
      expect(files.map((f) => f.uri.pathSegments.last), [
        'lucia.log',
        'lucia.1.log',
        'lucia.2.log',
      ]);
      expect(files.first.readAsStringSync(), contains('line 15'));
      for (final f in files) {
        expect(f.lengthSync(), lessThanOrEqualTo(200));
      }
      final all = files.reversed.map((f) => f.readAsStringSync()).join();
      expect(all, isNot(contains('line 0 '))); // oldest rolled away
    });
  });
}
