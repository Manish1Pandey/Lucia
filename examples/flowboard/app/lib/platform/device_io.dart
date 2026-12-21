import 'dart:io';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:path_provider/path_provider.dart';

/// Keeps settings and the session in files, and writes the log to a file
/// that rolls over at 1 MB.
Future<void> setUpDevice() async {
  final dir = await getApplicationSupportDirectory();
  Lucia.storage = await FileStorage.open(dir);
  Lucia.logger.sinks.add(FileSink(Directory('${dir.path}/logs')));
}
