import 'dart:async';
import 'dart:convert';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:http/http.dart' as http;

/// Sends analytics, crash reports and log lines to Flowboard's server.
///
/// Uses plain `package:http`, not `Net`: a failed telemetry call must never
/// be logged or reported itself, or a dead server would loop.
final class Telemetry {
  Telemetry(String base, {required this.token, http.Client? client})
    : _base = Uri.parse(base),
      _client = client ?? http.Client();

  final Uri _base;
  final http.Client _client;

  /// The signed-in user's token, or null.
  final String? Function() token;

  /// Posts [body]; throws when the server does not accept it.
  Future<void> send(String path, Object body) async {
    final response = await _client.post(
      _base.resolve(path),
      headers: {
        'content-type': 'application/json',
        if (token() case final t?) 'authorization': 'Bearer $t',
      },
      body: jsonEncode(body),
    );
    if (response.statusCode >= 300) {
      throw http.ClientException(
        'HTTP ${response.statusCode}',
        response.request?.url,
      );
    }
  }

  /// A log sink that ships lines in batches (kept and retried on failure).
  BatchSink logSink() => BatchSink(
    send: (batch) => send('/logs', {
      'lines': [for (final r in batch) r.toJson()],
    }),
    size: 50,
    interval: const Duration(seconds: 15),
  );

  void close() => _client.close();
}

/// Product events, sent in batches of up to 20 or every 5 seconds.
final class ServerAnalytics extends Analytics {
  ServerAnalytics(
    this._telemetry, {
    Duration every = const Duration(seconds: 5),
  }) {
    _timer = Timer.periodic(every, (_) => flush());
  }

  final Telemetry _telemetry;
  final _waiting = <Map<String, Object?>>[];
  late final Timer _timer;
  Future<void>? _sending;

  @override
  void event(String name, [Map<String, Object?> params = const {}]) {
    _waiting.add({
      'name': name,
      'params': {for (final e in params.entries) e.key: jsonSafe(e.value)},
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    if (_waiting.length > 500) _waiting.removeAt(0);
    if (_waiting.length >= 20) flush();
  }

  @override
  void screen(String name) => event('screen_view', {'screen': name});

  /// Sends what is waiting. Failed events stay for the next try.
  Future<void> flush() => _sending ??= () async {
    try {
      while (_waiting.isNotEmpty) {
        final batch = _waiting.take(20).toList();
        await _telemetry.send('/events', {'events': batch});
        _waiting.removeRange(0, batch.length);
      }
    } on Object {
      // Kept for the next flush.
    } finally {
      _sending = null;
    }
  }();

  int get waiting => _waiting.length;

  void dispose() => _timer.cancel();
}

/// Errors go to the server's crash table with the last 20 breadcrumbs.
final class ServerCrashes extends CrashReporter {
  ServerCrashes(this._telemetry);

  final Telemetry _telemetry;
  final _breadcrumbs = <String>[];

  @override
  void record(
    Object error,
    StackTrace? stack, {
    bool fatal = false,
    String? reason,
    Map<String, Object?>? context,
  }) {
    unawaited(
      _telemetry
          .send('/crashes', {
            'error': '$error',
            'stack': stack?.toString(),
            'reason': reason,
            'fatal': fatal,
            'context': {
              for (final e in (context ?? const {}).entries)
                e.key: jsonSafe(e.value),
              'breadcrumbs': List.of(_breadcrumbs),
            },
          })
          .catchError((Object _) {}),
    );
  }

  @override
  void breadcrumb(String line) {
    _breadcrumbs.add(line);
    if (_breadcrumbs.length > 20) _breadcrumbs.removeAt(0);
  }
}

/// A JSON-safe copy of [value].
Object? jsonSafe(Object? value) => switch (value) {
  null || bool() || num() || String() => value,
  List<Object?>() => [for (final v in value) jsonSafe(v)],
  Map<Object?, Object?>() => {
    for (final e in value.entries) '${e.key}': jsonSafe(e.value),
  },
  _ => '$value',
};
