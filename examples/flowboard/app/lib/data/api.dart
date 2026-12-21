import 'dart:convert';

import 'package:lucia_net/lucia_net.dart';

import 'models.dart';

/// Flowboard's server, over [net].
final class Api {
  Api(this.net);

  final Net net;

  Future<({String token, User user})> signUp(
    String name,
    String email,
    String password,
  ) => net.post(
    '/auth/signup',
    json: {'name': name, 'email': email, 'password': password},
    as: _session,
  );

  Future<({String token, User user})> signIn(String email, String password) =>
      net.post(
        '/auth/signin',
        json: {'email': email, 'password': password},
        as: _session,
      );

  Future<void> signOut() => net.post<void>('/auth/signout');

  Future<User> rename(String name) =>
      net.patch('/me', json: {'name': name}, as: User.fromJson);

  Future<List<Task>> tasks({String? query}) => net.getList(
    '/tasks',
    query: {if (query != null && query.isNotEmpty) 'q': query},
    item: Task.fromJson,
  );

  Future<Task> task(int id) => net.get('/tasks/$id', as: Task.fromJson);

  Future<Task> createTask(String title, String notes) => net.post(
    '/tasks',
    json: {'title': title, 'notes': notes},
    as: Task.fromJson,
  );

  Future<Task> updateTask(
    int id, {
    String? title,
    String? notes,
    Status? status,
    double? position,
  }) => net.patch(
    '/tasks/$id',
    json: {
      'title': ?title,
      'notes': ?notes,
      'status': ?status?.name,
      'position': ?position,
    },
    as: Task.fromJson,
  );

  Future<void> deleteTask(int id) => net.delete<void>('/tasks/$id');

  Future<Item> addItem(int taskId, String text) =>
      net.post('/tasks/$taskId/items', json: {'text': text}, as: Item.fromJson);

  Future<Item> setItemDone(int id, bool done) =>
      net.patch('/items/$id', json: {'done': done}, as: Item.fromJson);

  Future<void> deleteItem(int id) => net.delete<void>('/items/$id');

  Future<void> focusDone(int minutes, {int? taskId}) =>
      net.post<void>('/focus', json: {'minutes': minutes, 'taskId': ?taskId});

  Future<Stats> stats() => net.get(
    '/stats',
    query: {'tzOffset': DateTime.now().timeZoneOffset.inMinutes},
    as: Stats.fromJson,
  );

  static ({String token, User user}) _session(Map<String, dynamic> json) => (
    token: json['token'] as String,
    user: User.fromJson(json['user'] as Map<String, dynamic>),
  );
}

/// The server's message for a failed call, for people to read.
String describe(Object error) => switch (error) {
  NetOffline() => 'Can\'t reach the server. Check your connection.',
  NetTimeout() => 'The server took too long to answer.',
  NetHttpError(:final body) => _serverMessage(body) ?? 'Something went wrong.',
  _ => 'Something went wrong.',
};

String? _serverMessage(String body) {
  try {
    final json = jsonDecode(body);
    return json is Map && json['error'] is String
        ? json['error'] as String
        : null;
  } on FormatException {
    return null;
  }
}
