import 'dart:convert';
import 'dart:io';

import 'package:flowboard_server/flowboard_server.dart';
import 'package:test/test.dart';

/// A tiny client over real HTTP.
final class Client {
  Client(this.base);
  final Uri base;
  final _http = HttpClient();
  String? token;

  Future<(int, Object?)> call(
    String method,
    String path, [
    Object? body,
  ]) async {
    final req = await _http.openUrl(method, base.resolve(path));
    if (token != null) req.headers.set('authorization', 'Bearer $token');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close();
    final text = await utf8.decodeStream(res);
    return (res.statusCode, text.isEmpty ? null : jsonDecode(text));
  }

  Future<Object?> ok(String method, String path, [Object? body]) async {
    final (status, json) = await call(method, path, body);
    if (status >= 300) fail('$method $path -> $status $json');
    return json;
  }

  Future<Map<String, Object?>> signUp(String name, String email) async {
    final json =
        await ok('POST', '/auth/signup', {
              'name': name,
              'email': email,
              'password': 'secret-pass',
            })
            as Map<String, Object?>;
    token = json['token']! as String;
    return json;
  }

  void close() => _http.close(force: true);
}

/// A status and body, compared field by field (records holding maps
/// do not compare equal).
Matcher answer(int status, Object body) => isA<(int, Object?)>()
    .having((r) => r.$1, 'status', status)
    .having((r) => r.$2, 'body', body);

void main() {
  late Directory dir;
  late Db db;
  late HttpServer server;
  late Client ana;
  var now = DateTime.utc(2026, 12, 18, 12);

  Future<void> start() async {
    db = Db.open('${dir.path}/test.db');
    server = await serve(
      db,
      port: 0,
      passwordIterations: 1000,
      clock: () => now,
    );
    ana = Client(Uri.parse('http://127.0.0.1:${server.port}'));
  }

  Future<void> stop() async {
    ana.close();
    await server.close(force: true);
    db.close();
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('flowboard');
    now = DateTime.utc(2026, 12, 18, 12);
    await start();
  });

  tearDown(() async {
    await stop();
    dir.deleteSync(recursive: true);
  });

  group('auth', () {
    test('sign up, sign in, wrong password, duplicate email', () async {
      final signedUp = await ana.signUp('Ana', 'Ana@Example.com');
      expect(signedUp['user'], {
        'id': 1,
        'name': 'Ana',
        'email': 'ana@example.com',
      });
      expect(await ana.ok('GET', '/me'), containsPair('name', 'Ana'));

      final other = Client(ana.base);
      addTearDown(other.close);
      expect(
        (await other.call('POST', '/auth/signin', {
          'email': 'ana@example.com',
          'password': 'secret-pass',
        })).$1,
        200,
      );
      expect(
        await other.call('POST', '/auth/signin', {
          'email': 'ana@example.com',
          'password': 'nope-nope',
        }),
        answer(401, {'error': 'Wrong email or password.'}),
      );
      expect(
        (await other.call('POST', '/auth/signup', {
          'name': 'X',
          'email': 'ANA@example.com',
          'password': 'secret-pass',
        })).$1,
        409,
      );
    });

    test('validation errors name the field', () async {
      expect(
        await ana.call('POST', '/auth/signup', {
          'name': 'A',
          'email': 'bad',
          'password': 'x',
        }),
        answer(400, {'error': 'Enter a valid email.', 'field': 'email'}),
      );
      expect(
        await ana.call('POST', '/auth/signup', {
          'name': 'A',
          'email': 'a@b.co',
          'password': 'short',
        }),
        answer(400, {
          'error': 'The password needs at least 8 characters.',
          'field': 'password',
        }),
      );
      expect((await ana.call('POST', '/auth/signup', [1])).$1, 400);
    });

    test('no token or a signed-out token is refused', () async {
      expect((await ana.call('GET', '/tasks')).$1, 401);
      await ana.signUp('Ana', 'ana@example.com');
      await ana.ok('POST', '/auth/signout');
      expect(
        await ana.call('GET', '/me'),
        answer(401, {'error': 'Please sign in.'}),
      );
    });

    test('passwords and tokens are not stored in clear', () async {
      final json = await ana.signUp('Ana', 'ana@example.com');
      final raw = File('${dir.path}/test.db').readAsBytesSync();
      final text = latin1.decode(raw, allowInvalid: true);
      expect(text.contains('secret-pass'), isFalse);
      expect(text.contains(json['token']! as String), isFalse);
    });
  });

  group('tasks', () {
    test('create, list in board order, update, move, delete', () async {
      await ana.signUp('Ana', 'ana@example.com');
      final a =
          await ana.ok('POST', '/tasks', {'title': ' Write spec '}) as Map;
      final b =
          await ana.ok('POST', '/tasks', {
                'title': 'Build',
                'notes': 'server first',
              })
              as Map;
      await ana.ok('POST', '/tasks', {'title': 'Ship', 'status': 'doing'});
      expect(a['title'], 'Write spec');
      expect(a['position'], 1.0);
      expect(b['position'], 2.0);

      final list = await ana.ok('GET', '/tasks') as List;
      expect(
        [for (final t in list) (t as Map)['title']],
        ['Write spec', 'Build', 'Ship'],
      );

      // Move "Build" above "Write spec" and into done.
      final moved =
          await ana.ok('PATCH', '/tasks/${b['id']}', {
                'status': 'done',
                'position': 0.5,
              })
              as Map;
      expect(moved['status'], 'done');
      expect(moved['doneAt'], isNotNull);
      final back =
          await ana.ok('PATCH', '/tasks/${b['id']}', {'status': 'todo'}) as Map;
      expect(back['doneAt'], isNull);
      expect(
        [
          for (final t in await ana.ok('GET', '/tasks?status=todo') as List)
            (t as Map)['title'],
        ],
        ['Build', 'Write spec'],
      );

      expect(
        await ana.call('PATCH', '/tasks/${a['id']}', {'status': 'later'}),
        answer(400, {'error': 'Unknown status.', 'field': 'status'}),
      );
      expect(
        (await ana.call('PATCH', '/tasks/${a['id']}', <String, Object?>{})).$1,
        400,
      );
      await ana.ok('DELETE', '/tasks/${a['id']}');
      expect((await ana.call('GET', '/tasks/${a['id']}')).$1, 404);
    });

    test('one user cannot see or change another user\'s tasks', () async {
      await ana.signUp('Ana', 'ana@example.com');
      final task = await ana.ok('POST', '/tasks', {'title': 'Private'}) as Map;
      final item =
          await ana.ok('POST', '/tasks/${task['id']}/items', {'text': 'x'})
              as Map;

      final bo = Client(ana.base);
      addTearDown(bo.close);
      await bo.signUp('Bo', 'bo@example.com');
      expect(await bo.ok('GET', '/tasks'), isEmpty);
      expect((await bo.call('GET', '/tasks/${task['id']}')).$1, 404);
      expect(
        (await bo.call('PATCH', '/tasks/${task['id']}', {'title': 'mine'})).$1,
        404,
      );
      expect((await bo.call('DELETE', '/tasks/${task['id']}')).$1, 404);
      expect(
        (await bo.call('PATCH', '/items/${item['id']}', {'done': true})).$1,
        404,
      );
      expect(
        (await bo.call('POST', '/tasks/${task['id']}/items', {'text': 'y'})).$1,
        404,
      );
      expect(
        (await bo.call('POST', '/focus', {
          'minutes': 5,
          'taskId': task['id'],
        })).$1,
        400,
      );
      expect(
        (await ana.ok('GET', '/tasks/${task['id']}') as Map)['title'],
        'Private',
      );
    });

    test('checklist items', () async {
      await ana.signUp('Ana', 'ana@example.com');
      final task = await ana.ok('POST', '/tasks', {'title': 'T'}) as Map;
      final one =
          await ana.ok('POST', '/tasks/${task['id']}/items', {'text': 'one'})
              as Map;
      await ana.ok('POST', '/tasks/${task['id']}/items', {'text': 'two'});
      expect(await ana.ok('PATCH', '/items/${one['id']}', {'done': true}), {
        'id': one['id'],
        'text': 'one',
        'done': true,
      });
      expect(
        (await ana.call('PATCH', '/items/${one['id']}', {'done': 'yes'})).$1,
        400,
      );
      final detail = await ana.ok('GET', '/tasks/${task['id']}') as Map;
      expect(detail['itemCount'], 2);
      expect(detail['doneCount'], 1);
      expect(
        [for (final i in detail['items'] as List) (i as Map)['text']],
        ['one', 'two'],
      );
      await ana.ok('DELETE', '/items/${one['id']}');
      expect(
        ((await ana.ok('GET', '/tasks/${task['id']}') as Map)['items'] as List)
            .length,
        1,
      );
    });

    test('search matches titles and notes, literally', () async {
      await ana.signUp('Ana', 'ana@example.com');
      await ana.ok('POST', '/tasks', {'title': 'Design login', 'notes': ''});
      await ana.ok('POST', '/tasks', {
        'title': 'API',
        'notes': 'login endpoint',
      });
      await ana.ok('POST', '/tasks', {'title': '100% done'});
      await ana.ok('POST', '/tasks', {'title': '1000 tests'});
      List<Object?> titles(Object? list) => [
        for (final t in list! as List) (t as Map)['title'],
      ];
      expect(titles(await ana.ok('GET', '/tasks?q=LOGIN')), [
        'Design login',
        'API',
      ]);
      expect(
        titles(
          await ana.ok('GET', '/tasks?q=${Uri.encodeQueryComponent('0%')}'),
        ),
        ['100% done'],
      );
      expect(titles(await ana.ok('GET', '/tasks?q=zzz')), isEmpty);
    });
  });

  group('focus and stats', () {
    test('done per local day, status split, focus minutes', () async {
      await ana.signUp('Ana', 'ana@example.com');
      Future<int> task(String title) async =>
          ((await ana.ok('POST', '/tasks', {'title': title})) as Map)['id']!
              as int;
      final a = await task('a');
      final b = await task('b');
      final c = await task('c');
      await task('d');

      // Done yesterday 23:30 local (UTC+5:30) = 18:00 UTC yesterday.
      now = DateTime.utc(2026, 12, 17, 18);
      await ana.ok('PATCH', '/tasks/$a', {'status': 'done'});
      now = DateTime.utc(2026, 12, 18, 12);
      await ana.ok('PATCH', '/tasks/$b', {'status': 'done'});
      await ana.ok('PATCH', '/tasks/$c', {'status': 'doing'});
      await ana.ok('POST', '/focus', {'minutes': 25, 'taskId': b});
      await ana.ok('POST', '/focus', {'minutes': 5});
      expect(
        await ana.call('POST', '/focus', {'minutes': 0}),
        answer(400, {'error': 'minutes must be 1 to 180.', 'field': 'minutes'}),
      );

      final stats = await ana.ok('GET', '/stats?tzOffset=330') as Map;
      final perDay = stats['donePerDay']! as List;
      expect(perDay, hasLength(7));
      expect((perDay.last as Map)['count'], 1, reason: 'today');
      expect((perDay[5] as Map)['count'], 1, reason: 'yesterday, local time');
      expect(stats['split'], {'todo': 1, 'doing': 1, 'done': 2});
      expect(stats['focusToday'], 30);
      expect(stats['focusWeek'], 30);
      expect((perDay.last as Map)['day'], '2026-12-18');
    });
  });

  group('telemetry', () {
    test('events, logs and crashes are stored for the user', () async {
      await ana.signUp('Ana', 'ana@example.com');
      await ana.ok('POST', '/events', {
        'events': [
          {
            'name': 'task_created',
            'params': {'status': 'todo'},
          },
          {
            'name': 'focus_done',
            'params': {'minutes': 25},
          },
        ],
      });
      await ana.ok('POST', '/logs', {
        'lines': [
          {'level': 'warn', 'tag': 'net', 'message': 'GET /tasks offline'},
        ],
      });
      await ana.ok('POST', '/crashes', {
        'error': 'StateError: x',
        'reason': 'Board.move failed',
        'fatal': false,
        'context': {'store': 'Board'},
      });
      expect(
        [
          for (final e in await ana.ok('GET', '/events') as List)
            (e as Map)['name'],
        ],
        ['task_created', 'focus_done'],
      );
      expect(await ana.ok('GET', '/logs'), {'count': 1});
      final crash = (await ana.ok('GET', '/crashes') as List).single as Map;
      expect(crash['reason'], 'Board.move failed');
      expect(crash['context'], {'store': 'Board'});
      expect((await ana.call('POST', '/events', {'events': 'no'})).$1, 400);
    });
  });

  group('server', () {
    test('data survives a restart', () async {
      await ana.signUp('Ana', 'ana@example.com');
      await ana.ok('POST', '/tasks', {'title': 'Keep me'});
      final token = ana.token;
      await stop();
      await start();
      ana.token = token;
      expect(
        [
          for (final t in await ana.ok('GET', '/tasks') as List)
            (t as Map)['title'],
        ],
        ['Keep me'],
      );
    });

    test('CORS preflight and unknown paths', () async {
      final req = await HttpClient().openUrl(
        'OPTIONS',
        ana.base.resolve('/tasks'),
      );
      final res = await req.close();
      expect(res.statusCode, 204);
      expect(res.headers.value('access-control-allow-origin'), '*');
      expect(
        res.headers.value('access-control-allow-headers'),
        contains('authorization'),
      );
      await ana.signUp('Ana', 'ana@example.com');
      expect((await ana.call('GET', '/nope')).$1, 404);
      expect((await ana.call('GET', '/tasks/abc')).$1, 404);
    });
  });
}
