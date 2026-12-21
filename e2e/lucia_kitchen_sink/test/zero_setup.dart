// Shared by the zero-setup storage tests: a Persist store and a
// PersistedCell, with `Lucia.storage` never set by the app.
//
// Inside a test body Lucia gives each test its own in-memory storage (it
// looks for the test zone), so the first read is done in the root zone, as
// in a running app: Lucia then opens its default storage itself (a file in
// the app data folder, localStorage on the web) and keeps it.
import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';

final class Visits extends Store<int> with Persist<int> {
  Visits() : super(0);

  @override
  String get persistKey => 'zero.visits';

  @override
  Object? toJson(int state) => state;

  @override
  int fromJson(Object? json) => json! as int;
}

/// The values, created and first read outside the test zone.
late final Visits visits;
late final PersistedCell<String> note;

/// How long the first read took (it opens the default storage), in µs.
late final int firstReadMicros;

/// Creates [visits] and [note] and reads them once, in the root zone.
void firstRead() {
  Zone.root.run(() {
    final sw = Stopwatch()..start();
    visits = Visits();
    note = PersistedCell<String>('zero.note', '');
    visits.state;
    note.value;
    sw.stop();
    firstReadMicros = sw.elapsedMicroseconds;
  });
}
