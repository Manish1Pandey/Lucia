// In-process test HTTP server shared by every client test and benchmark.
// Not counted in any client's line count.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Endpoints:
///   GET  /items/<id>          200 {"id":id,"name":"item <id>"}; 404 for 999
///   POST /items               201 echo {"id":101,"name":<name>}
///   GET  /flaky?key=k         500 for the first [flakyFailures] hits per key, then 200
///   GET  /always500           500 every time
///   GET  /bad-json            200 {"wrong":true}   (decode error)
///   GET  /slow?id=x&ms=n      answer after n ms; records if the client closed the socket first
///   GET  /secure              200 only with "Bearer <token>", else 401
///   POST /refresh             rotates the token after 100 ms; returns {"token":...}
///   GET  /large               5 MB octet-stream body
class TestServer {
  TestServer._(this._server);

  static const flakyFailures = 2;
  static const largeSize = 5 * 1024 * 1024;

  final HttpServer _server;
  final Uint8List _large = Uint8List(largeSize)
    ..setAll(0, List.generate(256, (i) => i));

  int get port => _server.port;
  String get baseUrl => 'http://127.0.0.1:$port';

  final Map<String, int> hits = {};
  final Map<String, int> flakyHits = {};
  int always500Hits = 0;
  int refreshCalls = 0;
  int secureHits = 0;
  String token = 't0';

  /// id -> 'closed' (client went away before the answer) or 'answered'.
  final Map<String, String> slow = {};
  final Map<String, Completer<String>> _slowDone = {};

  /// Waits until the slow request [id] ended, either way.
  Future<String> slowOutcome(String id, {Duration within = const Duration(seconds: 3)}) {
    final c = _slowDone.putIfAbsent(id, Completer<String>.new);
    return c.future.timeout(within, onTimeout: () => 'still-open');
  }

  static Future<TestServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final s = TestServer._(server);
    server.listen(s._handle);
    return s;
  }

  Future<void> close() => _server.close(force: true);

  void reset() {
    hits.clear();
    flakyHits.clear();
    always500Hits = 0;
    refreshCalls = 0;
    secureHits = 0;
    token = 't0';
    slow.clear();
    _slowDone.clear();
  }

  Future<void> _handle(HttpRequest req) async {
    final path = req.uri.path;
    hits[path] = (hits[path] ?? 0) + 1;
    final res = req.response;
    void json(int status, Object body) {
      res.statusCode = status;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(body));
    }

    try {
      if (path == '/slow') {
        await _slow(req);
        return;
      }
      final body = await utf8.decoder.bind(req).join();
      if (path.startsWith('/items/') && req.method == 'GET') {
        final id = int.parse(path.substring(7));
        if (id == 999) {
          json(404, {'error': 'not found'});
        } else {
          json(200, {'id': id, 'name': 'item $id'});
        }
      } else if (path == '/items' && req.method == 'POST') {
        final m = jsonDecode(body) as Map<String, dynamic>;
        json(201, {'id': 101, 'name': m['name']});
      } else if (path == '/flaky') {
        final key = req.uri.queryParameters['key'] ?? '';
        final n = flakyHits[key] = (flakyHits[key] ?? 0) + 1;
        if (n <= flakyFailures) {
          json(500, {'error': 'boom $n'});
        } else {
          json(200, {'id': n, 'name': 'flaky $key'});
        }
      } else if (path == '/always500') {
        always500Hits++;
        json(500, {'error': 'always'});
      } else if (path == '/always503') {
        json(503, {'error': 'unavailable'});
      } else if (path == '/bad-json') {
        json(200, {'wrong': true});
      } else if (path == '/secure') {
        secureHits++;
        final delay = int.tryParse(req.uri.queryParameters['delay'] ?? '');
        if (delay != null) await Future<void>.delayed(Duration(milliseconds: delay));
        if (req.headers.value('authorization') == 'Bearer $token') {
          json(200, {'id': 7, 'name': 'secret'});
        } else {
          json(401, {'error': 'unauthorized'});
        }
      } else if (path == '/refresh' && req.method == 'POST') {
        refreshCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        token = 't$refreshCalls';
        json(200, {'token': token});
      } else if (path == '/large') {
        res.headers.contentType = ContentType.binary;
        res.headers.contentLength = _large.length;
        res.add(_large);
      } else {
        json(404, {'error': 'no route'});
      }
      await res.close();
    } on Object {
      // Client went away.
    }
  }

  /// Takes the raw socket so we can see the client close it.
  Future<void> _slow(HttpRequest req) async {
    final id = req.uri.queryParameters['id'] ?? '';
    final ms = int.tryParse(req.uri.queryParameters['ms'] ?? '') ?? 3000;
    final done = _slowDone.putIfAbsent(id, Completer<String>.new);
    final socket = await req.response.detachSocket(writeHeaders: false);
    var closed = false;
    void finish(String how) {
      if (slow.containsKey(id)) return;
      slow[id] = how;
      if (!done.isCompleted) done.complete(how);
    }

    socket.listen(
      (_) {},
      onDone: () {
        closed = true;
        finish('closed');
      },
      onError: (_) {
        closed = true;
        finish('closed');
      },
    );
    await Future<void>.delayed(Duration(milliseconds: ms));
    if (closed) return;
    final body = utf8.encode(jsonEncode({'id': 1, 'name': 'slow'}));
    try {
      socket.add(utf8.encode(
        'HTTP/1.1 200 OK\r\ncontent-type: application/json\r\n'
        'content-length: ${body.length}\r\nconnection: close\r\n\r\n',
      ));
      socket.add(body);
      await socket.flush();
      finish('answered');
      await socket.close();
    } on Object {
      finish('closed');
    }
  }
}

/// Holds the token the clients send; [refresh] asks the server for a new
/// one. Shared harness code: the single-flight logic must live in the
/// clients, so this counts nothing and dedupes nothing.
class TokenStore {
  TokenStore(this.baseUrl, {this.token = 'stale'});
  final String baseUrl;
  String token;
  int refreshes = 0;

  Future<bool> refresh() async {
    refreshes++;
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl/refresh'));
      final res = await req.close();
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode != 200) return false;
      token = (jsonDecode(body) as Map)['token'] as String;
      return true;
    } finally {
      client.close();
    }
  }
}
