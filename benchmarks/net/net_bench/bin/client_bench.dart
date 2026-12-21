// One client, one scenario, one process. Prints one JSON line.
//
//   client_bench <client> <scenario> <fastPort> <statePort>
//
// client:   lucia_net | lucia_net_io (native engine off) | http | dio |
//           raw (dart:io HttpClient, the floor) | socket | syncsocket
// scenario: seq | par16 | par64 | download | json | upload |
//           mem_download | mem_json | mem_upload | cancel | retry | timeout
//
// Each client is set up the way its docs give the best throughput:
// - lucia_net: Net() with the default HttpTransport.
// - http: one shared http.Client (IOClient, keep-alive); JSON decoded with the
//   fused utf8+json decoder from bodyBytes (faster than jsonDecode(body)).
// - dio: one Dio with FusedTransformer (dio's fastest transformer; the
//   default BackgroundTransformer moves big bodies to another isolate).
// - raw: dart:io HttpClient used directly, fused decoder.
// None of the three pipelines HTTP/1.1 requests (dart:io HttpClient does
// not); concurrency comes from parallel keep-alive connections, unlimited
// per host by default in all of them.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart' as d;
import 'package:http/http.dart' as h;
import 'package:http/retry.dart' as hr;
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

final class Item {
  Item(this.id, this.name, this.price, this.tags, this.inStock);
  factory Item.fromJson(Map<String, dynamic> j) => Item(
    j['id'] as int,
    j['name'] as String,
    (j['price'] as num).toDouble(),
    (j['tags'] as List).cast<String>(),
    j['inStock'] as bool,
  );
  final int id;
  final String name;
  final double price;
  final List<String> tags;
  final bool inStock;
}

final class Address {
  Address(this.city, this.zip);
  factory Address.fromJson(Map<String, dynamic> j) =>
      Address(j['city'] as String, j['zip'] as String);
  final String city;
  final String zip;
}

final class User {
  User(
    this.id,
    this.name,
    this.email,
    this.active,
    this.score,
    this.tags,
    this.address,
  );
  factory User.fromJson(Map<String, dynamic> j) => User(
    j['id'] as int,
    j['name'] as String,
    j['email'] as String,
    j['active'] as bool,
    (j['score'] as num).toDouble(),
    (j['tags'] as List).cast<String>(),
    Address.fromJson(j['address'] as Map<String, dynamic>),
  );
  final int id;
  final String name;
  final String email;
  final bool active;
  final double score;
  final List<String> tags;
  final Address address;
}

const largeSize = 5 * 1024 * 1024;
const bigJsonCount = 20000;
const uploadSize = 10 * 1024 * 1024;
const retryBase = Duration(milliseconds: 50);
const timeoutLimit = Duration(milliseconds: 100);

final _fused = utf8.decoder.fuse(json.decoder);

/// The operations every client implements.
abstract class Bench {
  Future<Item> item();
  Future<int> download();
  Future<List<User>> users([String path = '/big.json']);
  Future<int> upload(Uint8List body);

  /// GET /hang?id, cancelled by [cancel] completing; completes when the
  /// client reports the cancel.
  Future<void> cancellable(String path, Future<void> cancel);

  /// GET /flaky with 2 retries, waits [retryBase] doubling, on 503.
  Future<Item> retried(String path);

  /// GET with a [timeoutLimit] timeout that must fail.
  Future<void> timedOut(String path);
  void close();
}

/// An interceptor that changes nothing; its presence makes typed calls read
/// the whole body before decoding (lucia_net_buffered).
final class _Nothing extends Interceptor {
  const _Nothing();
}

final class LuciaBench implements Bench {
  LuciaBench(String base, {bool buffered = false})
    : net = Net(
        baseUrl: base,
        interceptors: buffered ? const [_Nothing()] : const [],
      ),
      // lucia_net retries a timed-out GET by default (twice); http and dio
      // never do. The timeout row measures the timeout itself.
      onceNet = Net(baseUrl: base, retry: const RetryPolicy(times: 0)),
      retryNet = Net(
        baseUrl: base,
        retry: const RetryPolicy(times: 2, delay: retryBase),
      );
  final Net net;
  final Net onceNet;
  final Net retryNet;

  @override
  Future<Item> item() => net.get('/item', as: Item.fromJson);

  @override
  Future<int> download() async =>
      (await net.send(NetRequest('GET', '/large'))).bytes.length;

  @override
  Future<List<User>> users([String path = '/big.json']) =>
      net.getList(path, item: User.fromJson);

  @override
  Future<int> upload(Uint8List body) async =>
      (await net.post<Map<String, dynamic>>('/upload', bytes: body))['received']
          as int;

  @override
  Future<void> cancellable(String path, Future<void> cancel) async {
    final token = CancelToken();
    unawaited(cancel.then((_) => token.cancel()));
    try {
      await net.get<Object?>(path, cancel: token);
      throw StateError('not cancelled');
    } on NetCancelled {
      return;
    }
  }

  @override
  Future<Item> retried(String path) => retryNet.get(path, as: Item.fromJson);

  @override
  Future<void> timedOut(String path) async {
    try {
      await onceNet.get<Object?>(path, timeout: timeoutLimit);
      throw StateError('no timeout');
    } on NetTimeout {
      return;
    }
  }

  @override
  void close() {
    net.close();
    onceNet.close();
    retryNet.close();
  }
}

final class HttpBench implements Bench {
  HttpBench(this.base);
  final String base;
  final h.Client client = h.Client();
  late final h.Client retryClient = hr.RetryClient(
    h.Client(),
    retries: 2,
    delay: (n) => retryBase * (1 << n),
  );

  Uri _u(String path) => Uri.parse('$base$path');

  Object? _json(h.Response r) {
    if (r.statusCode != 200) throw StateError('HTTP ${r.statusCode}');
    return _fused.convert(r.bodyBytes);
  }

  @override
  Future<Item> item() async =>
      Item.fromJson(_json(await client.get(_u('/item')))! as Map<String, dynamic>);

  @override
  Future<int> download() async =>
      (await client.get(_u('/large'))).bodyBytes.length;

  @override
  Future<List<User>> users([String path = '/big.json']) async => [
    for (final e in _json(await client.get(_u(path)))! as List)
      User.fromJson(e as Map<String, dynamic>),
  ];

  @override
  Future<int> upload(Uint8List body) async =>
      (_json(await client.post(
                _u('/upload'),
                body: body,
                headers: {'content-type': 'application/octet-stream'},
              ))!
              as Map<String, dynamic>)['received']
          as int;

  @override
  Future<void> cancellable(String path, Future<void> cancel) async {
    try {
      final r = await client.send(
        h.AbortableRequest('GET', _u(path), abortTrigger: cancel),
      );
      await r.stream.drain<void>();
      throw StateError('not cancelled');
    } on h.RequestAbortedException {
      return;
    }
  }

  @override
  Future<Item> retried(String path) async => Item.fromJson(
    _json(await retryClient.get(_u(path)))! as Map<String, dynamic>,
  );

  @override
  Future<void> timedOut(String path) async {
    // package:http has no timeout setting; its docs give an abort trigger.
    try {
      final r = await client.send(
        h.AbortableRequest(
          'GET',
          _u(path),
          abortTrigger: Future<void>.delayed(timeoutLimit),
        ),
      );
      await r.stream.drain<void>();
      throw StateError('no timeout');
    } on h.RequestAbortedException {
      return;
    }
  }

  @override
  void close() {
    client.close();
    retryClient.close();
  }
}

/// dio has no built-in retry: the usual interceptor from its docs pattern
/// (re-send with dio.fetch after a wait).
final class _DioRetry extends d.Interceptor {
  _DioRetry(this.dio);
  final d.Dio dio;

  @override
  Future<void> onError(
    d.DioException err,
    d.ErrorInterceptorHandler handler,
  ) async {
    final o = err.requestOptions;
    final attempt = (o.extra['attempt'] as int?) ?? 0;
    if (err.response?.statusCode == 503 && attempt < 2) {
      await Future<void>.delayed(retryBase * (1 << attempt));
      o.extra['attempt'] = attempt + 1;
      try {
        handler.resolve(await dio.fetch<dynamic>(o));
      } on d.DioException catch (e) {
        handler.next(e);
      }
      return;
    }
    handler.next(err);
  }
}

final class DioBench implements Bench {
  DioBench(String base)
    : dio = d.Dio(d.BaseOptions(baseUrl: base))
        ..transformer = d.FusedTransformer() {
    retryDio = d.Dio(d.BaseOptions(baseUrl: base))
      ..transformer = d.FusedTransformer();
    retryDio.interceptors.add(_DioRetry(retryDio));
  }
  final d.Dio dio;
  late final d.Dio retryDio;

  @override
  Future<Item> item() async =>
      Item.fromJson((await dio.get<Map<String, dynamic>>('/item')).data!);

  @override
  Future<int> download() async => (await dio.get<List<int>>(
    '/large',
    options: d.Options(responseType: d.ResponseType.bytes),
  )).data!.length;

  @override
  Future<List<User>> users([String path = '/big.json']) async => [
    for (final e in (await dio.get<List<dynamic>>(path)).data!)
      User.fromJson(e as Map<String, dynamic>),
  ];

  @override
  Future<int> upload(Uint8List body) async =>
      (await dio.post<Map<String, dynamic>>(
            '/upload',
            data: body,
            options: d.Options(contentType: 'application/octet-stream'),
          )).data!['received']
          as int;

  @override
  Future<void> cancellable(String path, Future<void> cancel) async {
    final token = d.CancelToken();
    unawaited(cancel.then((_) => token.cancel()));
    try {
      await dio.get<dynamic>(path, cancelToken: token);
      throw StateError('not cancelled');
    } on d.DioException catch (e) {
      if (e.type != d.DioExceptionType.cancel) rethrow;
    }
  }

  @override
  Future<Item> retried(String path) async =>
      Item.fromJson((await retryDio.get<Map<String, dynamic>>(path)).data!);

  @override
  Future<void> timedOut(String path) async {
    try {
      await dio.get<dynamic>(
        path,
        options: d.Options(receiveTimeout: timeoutLimit),
      );
      throw StateError('no timeout');
    } on d.DioException catch (e) {
      if (e.type != d.DioExceptionType.receiveTimeout) rethrow;
    }
  }

  @override
  void close() {
    dio.close(force: true);
    retryDio.close(force: true);
  }
}

/// dart:io HttpClient used directly: the floor every client above sits on.
final class RawBench implements Bench {
  RawBench(this.base);
  final String base;
  final HttpClient client = HttpClient();

  Future<Uint8List> _get(String path) async {
    final req = await client.getUrl(Uri.parse('$base$path'));
    final res = await req.close();
    final total = res.contentLength;
    if (total >= 0) {
      final buf = Uint8List(total);
      var n = 0;
      await for (final chunk in res) {
        buf.setRange(n, n + chunk.length, chunk);
        n += chunk.length;
      }
      return buf;
    }
    final b = BytesBuilder(copy: false);
    await res.forEach(b.add);
    return b.takeBytes();
  }

  @override
  Future<Item> item() async =>
      Item.fromJson(_fused.convert(await _get('/item'))! as Map<String, dynamic>);

  @override
  Future<int> download() async => (await _get('/large')).length;

  @override
  Future<List<User>> users([String path = '/big.json']) async => [
    for (final e in _fused.convert(await _get(path))! as List)
      User.fromJson(e as Map<String, dynamic>),
  ];

  @override
  Future<int> upload(Uint8List body) async {
    final req = await client.postUrl(Uri.parse('$base/upload'));
    req.contentLength = body.length;
    req.add(body);
    final res = await req.close();
    final b = BytesBuilder(copy: false);
    await res.forEach(b.add);
    return (_fused.convert(b.takeBytes())! as Map<String, dynamic>)['received']
        as int;
  }

  @override
  Future<void> cancellable(String path, Future<void> cancel) =>
      throw UnsupportedError('raw');
  @override
  Future<Item> retried(String path) => throw UnsupportedError('raw');
  @override
  Future<void> timedOut(String path) => throw UnsupportedError('raw');

  @override
  void close() => client.close(force: true);
}

/// Cancel floor: a bare socket that sends the request and, on cancel, is
/// closed at once with nothing else on the path. [sync]: a
/// RawSynchronousSocket, closed on the calling thread (no I/O-thread hop);
/// an async dart:io Socket otherwise. For the cancel scenario only.
final class SocketFloor implements Bench {
  SocketFloor(this.base, {required this.sync});
  final String base;
  final bool sync;

  @override
  Future<void> cancellable(String path, Future<void> cancel) async {
    final uri = Uri.parse('$base$path');
    final head = utf8.encode(
      'GET $path HTTP/1.1\r\nhost: ${uri.host}:${uri.port}\r\n\r\n',
    );
    if (sync) {
      final s = RawSynchronousSocket.connectSync(uri.host, uri.port);
      s.writeFromSync(head);
      await cancel;
      s.closeSync();
    } else {
      final s = await Socket.connect(uri.host, uri.port);
      s.setOption(SocketOption.tcpNoDelay, true);
      s.add(head);
      s.listen(null, onError: (Object _) {});
      await cancel;
      s.destroy();
    }
  }

  @override
  Future<Item> item() => throw UnsupportedError('floor');
  @override
  Future<int> download() => throw UnsupportedError('floor');
  @override
  Future<List<User>> users([String path = '']) =>
      throw UnsupportedError('floor');
  @override
  Future<int> upload(Uint8List body) => throw UnsupportedError('floor');
  @override
  Future<Item> retried(String path) => throw UnsupportedError('floor');
  @override
  Future<void> timedOut(String path) => throw UnsupportedError('floor');
  @override
  void close() {}
}

int _cpuMicros() {
  // Process CPU time (user + system, all threads) from ps: "M:SS.cc".
  final out = (Process.runSync('ps', ['-o', 'time=', '-p', '$pid']).stdout
          as String)
      .trim();
  final parts = out.split(':');
  var seconds = 0.0;
  for (final p in parts) {
    seconds = seconds * 60 + double.parse(p);
  }
  return (seconds * 1e6).round();
}

double _median(List<double> xs) {
  final s = [...xs]..sort();
  return s[s.length ~/ 2];
}

Future<void> _pool(int n, int width, Future<void> Function() op) async {
  var started = 0;
  Future<void> worker() async {
    while (started < n) {
      started++;
      await op();
    }
  }

  await Future.wait([for (var i = 0; i < width; i++) worker()]);
}

/// Runs [op] [n] times through [width] workers; ops/s and CPU µs per op.
Future<Map<String, Object>> _throughput(
  int n,
  int width,
  Future<void> Function() op,
) async {
  await _pool(n ~/ 5, width, op); // warm-up
  final cpu0 = _cpuMicros();
  final clock = Stopwatch()..start();
  await _pool(n, width, op);
  final wall = clock.elapsedMicroseconds;
  final cpu = _cpuMicros() - cpu0;
  return {'ops_per_s': n / (wall / 1e6), 'cpu_us_per_op': cpu / n};
}

/// Median ms of [runs] runs of [op] after one warm-up, and CPU ms per op.
Future<Map<String, Object>> _latency(int runs, Future<void> Function() op) async {
  await op();
  final xs = <double>[];
  final cpu0 = _cpuMicros();
  for (var i = 0; i < runs; i++) {
    final c = Stopwatch()..start();
    await op();
    xs.add(c.elapsedMicroseconds / 1000);
  }
  final cpu = _cpuMicros() - cpu0;
  final sorted = [...xs]..sort();
  return {
    'ms': _median(xs),
    'min_ms': sorted.first,
    'cpu_ms_per_op': cpu / 1000 / runs,
  };
}

/// Peak RSS growth (MB) over [runs] runs of [op], one client per process.
Future<Map<String, Object>> _memory(
  Bench b,
  int runs,
  Future<void> Function() op,
) async {
  await b.item();
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final base = ProcessInfo.currentRss;
  var peak = base;
  final timer = Timer.periodic(const Duration(milliseconds: 1), (_) {
    final r = ProcessInfo.currentRss;
    if (r > peak) peak = r;
  });
  for (var i = 0; i < runs; i++) {
    await op();
    final r = ProcessInfo.currentRss;
    if (r > peak) peak = r;
  }
  timer.cancel();
  final maxRss = ProcessInfo.maxRss;
  if (maxRss > peak) peak = maxRss;
  return {'peak_rss_growth_mb': (peak - base) / (1024 * 1024)};
}

Future<void> main(List<String> args) async {
  Lucia.logger = Logger(level: LogLevel.off);
  final [client, scenario, fastPort, statePort] = args;
  final fast = 'http://127.0.0.1:$fastPort';
  final state = 'http://127.0.0.1:$statePort';
  Bench make(String base) => switch (client) {
    'lucia_net' => LuciaBench(base),
    'lucia_net_buffered' => LuciaBench(base, buffered: true),
    // The same lucia_net on dart:io sockets (native engine switched off).
    'lucia_net_io' => LuciaBench(base),
    'http' => HttpBench(base),
    'dio' => DioBench(base),
    'raw' => RawBench(base),
    'socket' => SocketFloor(base, sync: false),
    'syncsocket' => SocketFloor(base, sync: true),
    _ => throw ArgumentError(client),
  };
  if (client == 'lucia_net_io') HttpTransport.useNativeSockets = false;
  final b = make(fast);
  final s = make(state);
  final upload = Uint8List(uploadSize);
  final Map<String, Object> result;
  var key = 0;
  final tag = '${client}_${pid}_';

  Future<void> checkItem() async {
    final i = await b.item();
    if (i.id != 1) throw StateError('bad item');
  }

  switch (scenario) {
    case 'seq':
      result = await _throughput(20000, 1, checkItem);
    case 'par16':
      result = await _throughput(40000, 16, checkItem);
    case 'par64':
      result = await _throughput(40000, 64, checkItem);
    case 'download':
      result = await _latency(40, () async {
        if (await b.download() != largeSize) throw StateError('short');
      });
    case 'json':
      result = await _latency(15, () async {
        final users = await b.users();
        if (users.length != bigJsonCount || users.last.address.zip != '29999') {
          throw StateError('bad users');
        }
      });
    case 'json_slow':
      result = await _latency(9, () async {
        final users = await b.users('/slow.json');
        if (users.length != bigJsonCount || users.last.address.zip != '29999') {
          throw StateError('bad users');
        }
      });
    case 'upload':
      result = await _latency(20, () async {
        if (await b.upload(upload) != uploadSize) throw StateError('short');
      });
    case 'mem_download':
      result = await _memory(b, 5, () async {
        if (await b.download() != largeSize) throw StateError('short');
      });
    case 'mem_json':
      result = await _memory(b, 5, () async {
        if ((await b.users()).length != bigJsonCount) throw StateError('bad');
      });
    case 'mem_upload':
      result = await _memory(b, 5, () async {
        if (await b.upload(upload) != uploadSize) throw StateError('short');
      });
    case 'cancel':
      // Cancel 50 ms after start; time until the call fails, and until the
      // server sees the connection close.
      final failMs = <double>[], closeMs = <double>[];
      for (var i = 0; i < 21; i++) {
        final id = '$tag${key++}';
        final trigger = Completer<void>();
        final call = s.cancellable('/hang?id=$id', trigger.future);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final at = DateTime.now().microsecondsSinceEpoch;
        final c = Stopwatch()..start();
        trigger.complete();
        await call;
        failMs.add(c.elapsedMicroseconds / 1000);
        var closedAt = -1;
        for (var k = 0; k < 200 && closedAt < 0; k++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          closedAt = await _closedAt(state, id);
        }
        closeMs.add(closedAt < 0 ? 9999 : (closedAt - at) / 1000);
      }
      result = {
        'fail_ms': _median(failMs),
        'server_close_ms': _median(closeMs),
        'closed_all': closeMs.every((x) => x < 9999),
      };
    case 'retry':
      // 503, 503, then 200: waits 50 + 100 ms; overhead = wall - 150 ms.
      final xs = <double>[];
      for (var i = 0; i < 11; i++) {
        final c = Stopwatch()..start();
        final item = await s.retried('/flaky?key=$tag${key++}&fail=2');
        if (item.id != 1) throw StateError('bad');
        xs.add(c.elapsedMicroseconds / 1000);
      }
      result = {'ms': _median(xs), 'overhead_ms': _median(xs) - 150};
    case 'timeout':
      // 100 ms timeout on a request that never answers: how late it fires,
      // and whether the socket is released.
      final late = <double>[], closeMs = <double>[];
      for (var i = 0; i < 21; i++) {
        final id = '$tag${key++}';
        final start = DateTime.now().microsecondsSinceEpoch;
        final c = Stopwatch()..start();
        await s.timedOut('/hang?id=$id');
        late.add(c.elapsedMicroseconds / 1000 - 100);
        var closedAt = -1;
        for (var k = 0; k < 200 && closedAt < 0; k++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          closedAt = await _closedAt(state, id);
        }
        closeMs.add(closedAt < 0 ? 9999 : (closedAt - start) / 1000 - 100);
      }
      result = {
        'late_ms': _median(late),
        'late_max_ms': (late..sort()).last,
        'server_close_late_ms': _median(closeMs),
        'closed_all': closeMs.every((x) => x < 9999),
      };
    default:
      throw ArgumentError(scenario);
  }
  b.close();
  s.close();
  stdout.writeln(jsonEncode({'client': client, 'scenario': scenario, ...result}));
  exit(0);
}

final HttpClient _probe = HttpClient();

Future<int> _closedAt(String state, String id) async {
  final req = await _probe.getUrl(Uri.parse('$state/closed?id=$id'));
  final res = await req.close();
  final body = await res.fold<List<int>>([], (a, b) => a..addAll(b));
  return (_fused.convert(body)! as Map<String, dynamic>)['closedAt'] as int;
}
