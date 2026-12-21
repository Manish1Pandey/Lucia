import 'dart:io';

/// Also writes each marker line to <temp dir>/lb_markers.txt: on the iOS Simulator and macOS the
/// host reads it from the app's container (print output is not reliably on stdout there).
void report(String line) {
  try {
    File('${Directory.systemTemp.path}/lb_markers.txt').writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
  } on Object {
    // best effort
  }
}
