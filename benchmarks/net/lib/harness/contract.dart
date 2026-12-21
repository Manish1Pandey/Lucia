// The API every client implements. Not counted in any client's line count.
import 'dart:async';

import 'server.dart';

class Item {
  Item({required this.id, required this.name});
  factory Item.fromJson(Map<String, dynamic> json) =>
      Item(id: json['id'] as int, name: json['name'] as String);
  final int id;
  final String name;
  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

/// The typed error every client must map failures to.
sealed class ApiError implements Exception {
  const ApiError(this.message);
  final String message;
  @override
  String toString() => '$runtimeType($message)';
}

class ApiHttpError extends ApiError {
  const ApiHttpError(this.status) : super('HTTP $status');
  final int status;
}

class ApiTimeout extends ApiError {
  const ApiTimeout() : super('timeout');
}

class ApiCancelled extends ApiError {
  const ApiCancelled() : super('cancelled');
}

class ApiNetwork extends ApiError {
  const ApiNetwork(super.message);
}

class ApiDecode extends ApiError {
  const ApiDecode(super.message);
}

/// A cancel handle the test owns; each client adapts it to its own token.
class Cancel {
  final Completer<void> _c = Completer<void>();
  Future<void> get future => _c.future;
  bool get isCancelled => _c.isCompleted;
  void cancel() {
    if (!_c.isCompleted) _c.complete();
  }
}

/// What every client gets.
class ClientConfig {
  ClientConfig({
    required this.baseUrl,
    required this.tokens,
    required this.log,
    this.timeout = const Duration(seconds: 10),
    this.retries = 2,
    this.backoff = const Duration(milliseconds: 20),
  });

  final String baseUrl;
  final TokenStore tokens;

  /// Logging hook: '-> GET /path' before, '<- 200 /path' after,
  /// 'xx <error> /path' on failure.
  final void Function(String line) log;
  final Duration timeout;

  /// Extra attempts for GET on 5xx; wait backoff * 2^attempt.
  final int retries;
  final Duration backoff;
}

abstract class ApiClient {
  String get name;
  Future<Item> getItem(int id);
  Future<Item> createItem(String name);
  Future<Item> flaky(String key);
  Future<Item> always500();
  Future<Item> badJson();
  Future<Item> slow(String id, {int ms = 3000, Duration? timeout, Cancel? cancel});
  Future<Item> secure();
  Future<int> download();
  void close();
}
