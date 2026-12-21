// The kitchen sink's test server: plain dart:io, started by the test host
// (tool/e2e.sh) before the app's end-to-end tests.
//
//   dart run tool/server.dart --port 18123
//
// GET  /items?delay=ms&fail=1   a list of items (fail=1 answers 500)
// GET  /flaky?key=k&fails=n     fails n times per key with 503, then answers
// POST /signup                  {name,email,password}; 409 for taken@example.com
// POST /echo                    answers with the JSON it got
// GET  /page?cursor=n           pages of 20 numbers, 5 pages
// GET  /ws                      WebSocket echo: text "x" comes back as "echo:x"
// GET  /ws-kick                 closes every open WebSocket (code 4000)
// GET  /stats                   counters, for the tests to check the calls
import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final i = args.indexOf('--port');
  final port = i >= 0 ? int.parse(args[i + 1]) : 18123;
  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  final sockets = <WebSocket>{};
  final flaky = <String, int>{};
  final stats = <String, int>{};
  stdout.writeln('kitchen sink server on :$port');

  await for (final req in server) {
    unawaited(() async {
      final res = req.response;
      res.headers
        ..set('access-control-allow-origin', '*')
        ..set('access-control-allow-headers', '*')
        ..set('access-control-allow-methods', 'GET,POST,PATCH,DELETE,OPTIONS');
      final path = req.uri.path;
      stats[path] = (stats[path] ?? 0) + 1;
      if (req.method == 'OPTIONS') {
        res.statusCode = 204;
        await res.close();
        return;
      }
      Future<void> json(Object? body, [int status = 200]) async {
        res.statusCode = status;
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(body));
        await res.close();
      }

      Future<Object?> body() async =>
          jsonDecode(await utf8.decoder.bind(req).join());

      try {
        switch (path) {
          case '/ws':
            final ws = await WebSocketTransformer.upgrade(req);
            sockets.add(ws);
            ws.listen(
              (m) => ws.add(m is String ? 'echo:$m' : m),
              onDone: () => sockets.remove(ws),
              onError: (Object _) => sockets.remove(ws),
            );
          case '/ws-kick':
            final n = sockets.length;
            // 4000: an application code (dart:io refuses reserved ones
            // such as 1012). Not awaited: the close handshake waits for
            // the client.
            for (final ws in sockets.toList()) {
              unawaited(ws.close(4000, 'kicked'));
            }
            sockets.clear();
            await json({'kicked': n});
          case '/items':
            final delay = int.tryParse(req.uri.queryParameters['delay'] ?? '');
            if (delay != null) {
              await Future<void>.delayed(Duration(milliseconds: delay));
            }
            if (req.uri.queryParameters['fail'] == '1') {
              await json({'error': 'The server is down for maintenance.'}, 500);
              return;
            }
            await json([
              for (var n = 1; n <= 30; n++) {'id': n, 'title': 'Item $n'},
            ]);
          case '/flaky':
            final key = req.uri.queryParameters['key'] ?? '';
            final fails = int.parse(req.uri.queryParameters['fails'] ?? '1');
            final seen = flaky[key] = (flaky[key] ?? 0) + 1;
            if (seen <= fails) {
              await json({'error': 'try again', 'attempt': seen}, 503);
            } else {
              await json({'ok': true, 'attempts': seen});
            }
          case '/signup':
            final m = (await body())! as Map<String, Object?>;
            if (m['email'] == 'taken@example.com') {
              await json({'error': 'This email is already used.'}, 409);
            } else {
              await json({'id': 7, 'name': m['name']}, 201);
            }
          case '/echo':
            await json(await body());
          case '/page':
            final cursor = int.parse(req.uri.queryParameters['cursor'] ?? '0');
            await json({
              'items': [for (var n = cursor; n < cursor + 20; n++) n],
              'next': cursor + 20 < 100 ? cursor + 20 : null,
            });
          case '/stats':
            await json(stats);
          default:
            await json({'error': 'not found'}, 404);
        }
      } on Object catch (e) {
        try {
          await json({'error': '$e'}, 500);
        } on Object {
          // the response was already sent
        }
      }
    }());
  }
}
