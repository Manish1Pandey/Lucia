// Runs one of the three implementations:
//   flutter run --dart-define=ROUTER=lucia|go|getx
import 'package:flutter/widgets.dart';

import 'getx_app.dart' as getx;
import 'go_app.dart' as go;
import 'lucia_app.dart' as lucia;

void main() => runApp(switch (const String.fromEnvironment('ROUTER')) {
  'go' => go.createApp(),
  'getx' => getx.createApp(),
  _ => lucia.createApp(),
});
