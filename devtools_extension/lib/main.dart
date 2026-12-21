import 'package:flutter/widgets.dart';

import 'src/app.dart';
import 'src/host/host_window.dart';
import 'src/vm/transport.dart';

void main() {
  runApp(LuciaExtensionApp(window: createHostWindow(), open: openTransport));
}
