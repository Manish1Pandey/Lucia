// The kitchen sink scenarios in a real browser (no chromedriver on the test
// host, so `flutter test --platform chrome` instead of `flutter drive`):
// IndexedDB, fetch, browser WebSocket, the real router on the web.
//   tool/e2e.sh - 127.0.0.1 --platform chrome test/web_e2e_test.dart
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';

import 'scenarios.dart';

void main() => scenarios();
