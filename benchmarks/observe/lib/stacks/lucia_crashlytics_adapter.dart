// Lucia -> Firebase Crashlytics without lucia_firebase (removed: Lucia has
// zero third-party dependencies). The app writes this adapter with Lucia's
// own CrashReporter.callback (the shape doc/services.md shows).
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:lucia/lucia.dart';

// setup:begin
CrashReporter crashlyticsReporter([FirebaseCrashlytics? crashlytics]) {
  final c = crashlytics ?? FirebaseCrashlytics.instance;
  return CrashReporter.callback(
    (r) {
      r.context.forEach((k, v) => c.setCustomKey(k, '$v'));
      c.recordError(r.error, r.stackTrace, reason: r.reason, fatal: r.fatal);
    },
    // Crashlytics keeps its own log for native crashes: each breadcrumb
    // live (already redacted by Lucia.redact).
    breadcrumb: c.log,
    user: (id) => c.setUserIdentifier(id ?? ''),
  );
}
// setup:end
