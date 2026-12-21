import 'dart:convert';
import 'dart:io';

import 'package:flowboard/app.dart';
import 'package:flowboard_server/flowboard_server.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

/// A real Flowboard server on a free port, with an in-memory database.
final class TestServer {
  TestServer._(this.db, this.http);

  final Db db;
  final HttpServer http;

  String get base => 'http://127.0.0.1:${http.port}';

  static Future<TestServer> start() async {
    final db = Db.memory();
    final http = await serve(db, port: 0, passwordIterations: 1000);
    return TestServer._(db, http);
  }

  Future<void> stop() => http.close(force: true);

  /// A raw call, for setting up data behind the app's back.
  Future<(int, Object?)> call(String method, String path, {String? token, Object? body}) async {
    final client = HttpClient();
    try {
      final req = await client.openUrl(method, Uri.parse('$base$path'));
      if (token != null) req.headers.set('authorization', 'Bearer $token');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close();
      final text = await utf8.decodeStream(res);
      return (res.statusCode, text.isEmpty ? null : jsonDecode(text));
    } finally {
      client.close();
    }
  }
}

/// Crash reports, kept for checking.
final class RecordedCrashes extends CrashReporter {
  final errors = <Object>[];

  @override
  void record(Object error, StackTrace? stack, {bool fatal = false, String? reason, Map<String, Object?>? context}) =>
      errors.add(error);
}

/// Analytics events, kept for checking.
final class RecordedAnalytics extends Analytics {
  final events = <String>[];

  @override
  void event(String name, [Map<String, Object?> params = const {}]) => events.add(name);
}

/// Fresh services and an app pointed at [server].
({App app, RecordedCrashes crashes, RecordedAnalytics analytics, MemorySink log}) freshApp(
  TestServer server, {
  Duration focusSecond = const Duration(seconds: 1),
}) {
  final crashes = RecordedCrashes();
  final analytics = RecordedAnalytics();
  final log = MemorySink(limit: 500);
  Lucia.storage = MemoryStorage();
  Lucia.crashes = crashes;
  Lucia.analytics = analytics;
  Lucia.analyticsEnabled = true;
  Lucia.logger = Logger(level: LogLevel.debug, sinks: [log]);
  return (app: App(base: server.base, focusSecond: focusSecond), crashes: crashes, analytics: analytics, log: log);
}

/// Waits until [done] is true (at most [limit]).
Future<void> until(bool Function() done, {Duration limit = const Duration(seconds: 5)}) async {
  final end = DateTime.now().add(limit);
  while (!done()) {
    if (DateTime.now().isAfter(end)) throw StateError('condition not met in $limit');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
