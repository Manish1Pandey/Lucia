import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'auth.dart';
import 'db.dart';

/// A request error with its HTTP status.
final class ApiError implements Exception {
  ApiError(this.status, this.message, {this.field});
  final int status;
  final String message;
  final String? field;
}

/// Flowboard's HTTP API.
final class Api {
  Api(this.db, {this.passwordIterations = 100000, this.clock = DateTime.now});

  final Db db;
  final int passwordIterations;
  final DateTime Function() clock;

  Future<void> handle(HttpRequest request) async {
    final response = request.response;
    response.headers
      ..set('access-control-allow-origin', '*')
      ..set(
        'access-control-allow-headers',
        'authorization, content-type, accept',
      )
      ..set(
        'access-control-allow-methods',
        'GET, POST, PATCH, DELETE, OPTIONS',
      );
    try {
      if (request.method == 'OPTIONS') {
        response.statusCode = HttpStatus.noContent;
      } else {
        final result = await _route(request);
        if (result == null) {
          response.statusCode = HttpStatus.noContent;
        } else {
          response
            ..statusCode =
                request.method == 'POST' &&
                    result is Map &&
                    result['created'] == true
                ? HttpStatus.created
                : HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode(
                result is Map ? (Map.of(result)..remove('created')) : result,
              ),
            );
        }
      }
    } on ApiError catch (e) {
      response
        ..statusCode = e.status
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'error': e.message,
            if (e.field != null) 'field': e.field,
          }),
        );
    } on FormatException {
      response
        ..statusCode = HttpStatus.badRequest
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'error': 'The body is not valid JSON.'}));
    } on Object catch (e, s) {
      stderr.writeln('500 ${request.method} ${request.uri.path}: $e\n$s');
      response
        ..statusCode = HttpStatus.internalServerError
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'error': 'Something went wrong on the server.'}));
    }
    await response.close();
  }

  Future<Object?> _route(HttpRequest r) async {
    final parts = r.uri.pathSegments;
    final method = r.method;
    String seg(int i) => i < parts.length ? parts[i] : '';
    int id(int i) =>
        int.tryParse(seg(i)) ??
        (throw ApiError(HttpStatus.notFound, 'Not found.'));

    switch ((method, parts.length, seg(0))) {
      case ('POST', 2, 'auth') when seg(1) == 'signup':
        return _signUp(await _body(r));
      case ('POST', 2, 'auth') when seg(1) == 'signin':
        return _signIn(await _body(r));
      case ('POST', 2, 'auth') when seg(1) == 'signout':
        final token = _token(r);
        if (token != null) db.removeSession(tokenHash(token));
        return null;
      case ('POST', 1, 'events'):
        db.addEvents(_optionalUser(r), _list(await _body(r), 'events'));
        return null;
      case ('POST', 1, 'logs'):
        db.addLogs(_optionalUser(r), _list(await _body(r), 'lines'));
        return null;
      case ('POST', 1, 'crashes'):
        db.addCrash(_optionalUser(r), await _body(r));
        return null;
    }

    final user = _user(r);
    switch ((method, parts.length, seg(0))) {
      case ('GET', 1, 'me'):
        return Db.userJson(db.userById(user)!);
      case ('PATCH', 1, 'me'):
        final name = _text(await _body(r), 'name', max: 60);
        db.renameUser(user, name);
        return Db.userJson(db.userById(user)!);
      case ('GET', 1, 'tasks'):
        final status = r.uri.queryParameters['status'];
        if (status != null && !statuses.contains(status)) {
          throw ApiError(
            HttpStatus.badRequest,
            'Unknown status.',
            field: 'status',
          );
        }
        return db.tasks(user, status: status, q: r.uri.queryParameters['q']);
      case ('POST', 1, 'tasks'):
        final body = await _body(r);
        final status = (body['status'] as String?) ?? 'todo';
        if (!statuses.contains(status)) {
          throw ApiError(
            HttpStatus.badRequest,
            'Unknown status.',
            field: 'status',
          );
        }
        final taskId = db.addTask(
          user,
          _text(body, 'title', max: 120),
          _optionalText(body, 'notes', max: 4000) ?? '',
          status,
        );
        return {...db.task(user, taskId)!, 'created': true};
      case ('GET', 2, 'tasks'):
        return db.task(user, id(1)) ??
            (throw ApiError(HttpStatus.notFound, 'No such task.'));
      case ('PATCH', 2, 'tasks'):
        final taskId = id(1);
        if (db.task(user, taskId) == null) {
          throw ApiError(HttpStatus.notFound, 'No such task.');
        }
        final body = await _body(r);
        final fields = <String, Object?>{
          if (body.containsKey('title'))
            'title': _text(body, 'title', max: 120),
          if (body.containsKey('notes'))
            'notes': _optionalText(body, 'notes', max: 4000) ?? '',
          if (body.containsKey('status')) 'status': _status(body['status']),
          if (body.containsKey('position'))
            'position': _number(body, 'position'),
        };
        if (fields.isEmpty) {
          throw ApiError(HttpStatus.badRequest, 'Nothing to change.');
        }
        db.updateTask(user, taskId, fields);
        return db.task(user, taskId);
      case ('DELETE', 2, 'tasks'):
        if (!db.deleteTask(user, id(1))) {
          throw ApiError(HttpStatus.notFound, 'No such task.');
        }
        return null;
      case ('POST', 3, 'tasks') when seg(2) == 'items':
        final taskId = id(1);
        if (db.task(user, taskId) == null) {
          throw ApiError(HttpStatus.notFound, 'No such task.');
        }
        return {
          ...db.addItem(taskId, _text(await _body(r), 'text', max: 200)),
          'created': true,
        };
      case ('PATCH', 2, 'items'):
        final itemId = id(1);
        if (db.itemTask(user, itemId) == null) {
          throw ApiError(HttpStatus.notFound, 'No such item.');
        }
        final body = await _body(r);
        final done = body['done'];
        if (done != null && done is! bool) {
          throw ApiError(
            HttpStatus.badRequest,
            'done must be true or false.',
            field: 'done',
          );
        }
        db.updateItem(
          itemId,
          text: body.containsKey('text') ? _text(body, 'text', max: 200) : null,
          done: done as bool?,
        );
        return db.item(itemId);
      case ('DELETE', 2, 'items'):
        final itemId = id(1);
        if (db.itemTask(user, itemId) == null) {
          throw ApiError(HttpStatus.notFound, 'No such item.');
        }
        db.deleteItem(itemId);
        return null;
      case ('POST', 1, 'focus'):
        final body = await _body(r);
        final minutes = body['minutes'];
        if (minutes is! int || minutes < 1 || minutes > 180) {
          throw ApiError(
            HttpStatus.badRequest,
            'minutes must be 1 to 180.',
            field: 'minutes',
          );
        }
        final taskId = body['taskId'];
        if (taskId != null &&
            (taskId is! int || db.task(user, taskId) == null)) {
          throw ApiError(
            HttpStatus.badRequest,
            'No such task.',
            field: 'taskId',
          );
        }
        db.addFocus(user, taskId as int?, minutes);
        return {'ok': true, 'created': true};
      case ('GET', 1, 'stats'):
        final offset =
            int.tryParse(r.uri.queryParameters['tzOffset'] ?? '0') ?? 0;
        if (offset.abs() > 14 * 60) {
          throw ApiError(
            HttpStatus.badRequest,
            'Bad tzOffset.',
            field: 'tzOffset',
          );
        }
        return db.stats(user, Duration(minutes: offset), clock().toUtc());
      case ('GET', 1, 'events'):
        return db.events(user);
      case ('GET', 1, 'crashes'):
        return db.crashes(user);
      case ('GET', 1, 'logs'):
        return {'count': db.logCount(user)};
    }
    throw ApiError(HttpStatus.notFound, 'Not found.');
  }

  // ------------------------------------------------------------------ auth

  Map<String, Object?> _signUp(Map<String, Object?> body) {
    final name = _text(body, 'name', max: 60);
    final email = _email(body);
    final password = body['password'];
    if (password is! String || password.length < 8) {
      throw ApiError(
        HttpStatus.badRequest,
        'The password needs at least 8 characters.',
        field: 'password',
      );
    }
    if (db.userByEmail(email) != null) {
      throw ApiError(
        HttpStatus.conflict,
        'That email already has an account.',
        field: 'email',
      );
    }
    final salt = randomToken(16);
    final userId = db.addUser(
      name,
      email,
      hashPassword(password, salt, iterations: passwordIterations),
      salt,
    );
    return {..._session(userId), 'created': true};
  }

  Map<String, Object?> _signIn(Map<String, Object?> body) {
    final email = _email(body);
    final password = body['password'];
    final user = db.userByEmail(email);
    if (password is! String || user == null) {
      throw ApiError(HttpStatus.unauthorized, 'Wrong email or password.');
    }
    final hash = hashPassword(
      password,
      user['salt']! as String,
      iterations: passwordIterations,
    );
    if (!sameHash(hash, user['pass_hash']! as String)) {
      throw ApiError(HttpStatus.unauthorized, 'Wrong email or password.');
    }
    return _session(user['id']! as int);
  }

  Map<String, Object?> _session(int userId) {
    final token = randomToken();
    db.addSession(tokenHash(token), userId);
    return {'token': token, 'user': Db.userJson(db.userById(userId)!)};
  }

  String? _token(HttpRequest r) {
    final header = r.headers.value(HttpHeaders.authorizationHeader);
    if (header == null || !header.startsWith('Bearer ')) return null;
    return header.substring(7).trim();
  }

  int _user(HttpRequest r) {
    final token = _token(r);
    final user = token == null ? null : db.sessionUser(tokenHash(token));
    if (user == null)
      throw ApiError(HttpStatus.unauthorized, 'Please sign in.');
    return user;
  }

  int? _optionalUser(HttpRequest r) {
    final token = _token(r);
    return token == null ? null : db.sessionUser(tokenHash(token));
  }

  // ------------------------------------------------------------------ input

  static Future<Map<String, Object?>> _body(HttpRequest r) async {
    final text = await utf8.decodeStream(r);
    if (text.isEmpty) return {};
    final value = jsonDecode(text);
    if (value is! Map<String, Object?>) {
      throw ApiError(HttpStatus.badRequest, 'The body must be a JSON object.');
    }
    return value;
  }

  static List<Map<String, Object?>> _list(
    Map<String, Object?> body,
    String key,
  ) {
    final value = body[key];
    if (value is! List || value.any((e) => e is! Map<String, Object?>)) {
      throw ApiError(
        HttpStatus.badRequest,
        '$key must be a list of objects.',
        field: key,
      );
    }
    if (value.length > 500) {
      throw ApiError(
        HttpStatus.badRequest,
        'At most 500 $key at once.',
        field: key,
      );
    }
    return value.cast<Map<String, Object?>>();
  }

  static String _text(
    Map<String, Object?> body,
    String key, {
    required int max,
  }) {
    final value = body[key];
    if (value is! String || value.trim().isEmpty) {
      throw ApiError(HttpStatus.badRequest, '$key is required.', field: key);
    }
    if (value.trim().length > max) {
      throw ApiError(
        HttpStatus.badRequest,
        '$key is too long (max $max).',
        field: key,
      );
    }
    return value.trim();
  }

  static String? _optionalText(
    Map<String, Object?> body,
    String key, {
    required int max,
  }) {
    final value = body[key];
    if (value == null) return null;
    if (value is! String) {
      throw ApiError(HttpStatus.badRequest, '$key must be text.', field: key);
    }
    if (value.length > max) {
      throw ApiError(
        HttpStatus.badRequest,
        '$key is too long (max $max).',
        field: key,
      );
    }
    return value;
  }

  static String _email(Map<String, Object?> body) {
    final value = body['email'];
    if (value is! String ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim())) {
      throw ApiError(
        HttpStatus.badRequest,
        'Enter a valid email.',
        field: 'email',
      );
    }
    return value.trim().toLowerCase();
  }

  static String _status(Object? value) {
    if (value is! String || !statuses.contains(value)) {
      throw ApiError(HttpStatus.badRequest, 'Unknown status.', field: 'status');
    }
    return value;
  }

  static double _number(Map<String, Object?> body, String key) {
    final value = body[key];
    if (value is! num || !value.isFinite) {
      throw ApiError(
        HttpStatus.badRequest,
        '$key must be a number.',
        field: key,
      );
    }
    return value.toDouble();
  }
}

/// Starts the API on [port] (0 picks a free one).
Future<HttpServer> serve(
  Db db, {
  Object address = '127.0.0.1',
  int port = 8080,
  int passwordIterations = 100000,
  DateTime Function() clock = DateTime.now,
}) async {
  db.clock = clock;
  final api = Api(db, passwordIterations: passwordIterations, clock: clock);
  final server = await HttpServer.bind(address, port);
  unawaited(server.forEach(api.handle));
  return server;
}
