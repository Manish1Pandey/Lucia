import 'package:lucia/lucia.dart' show RetryPolicy;
import 'package:lucia_net/lucia_net.dart';

import '../harness/contract.dart';

class _Log extends Interceptor {
  _Log(this.log);
  final void Function(String) log;
  @override
  NetRequest onRequest(NetRequest r) {
    log('-> ${r.method} ${Uri.parse(r.path).path}');
    return r;
  }

  @override
  NetResponse onResponse(NetResponse r) {
    log('<- ${r.status} ${r.url.path}');
    return r;
  }

  @override
  NetRequest? onError(NetError e, NetRequest r) {
    log('xx ${e.runtimeType} ${Uri.parse(r.path).path}');
    return null;
  }
}

class LuciaNetClient implements ApiClient {
  LuciaNetClient(this.c, {Transport? transport, this.name = 'lucia_net'})
    : net = Net(
        baseUrl: c.baseUrl,
        transport: transport,
        timeout: c.timeout,
        // Built-in retry only covers 429/502/503/504 (not 500), so 5xx
        // retry is done in _call below.
        retry: const RetryPolicy(times: 0),
        interceptors: [
          _Log(c.log),
          AuthInterceptor(token: () => c.tokens.token, refresh: c.tokens.refresh),
        ],
      );

  final ClientConfig c;
  final Net net;
  @override
  final String name;

  Future<T> _call<T>(Future<T> Function() send, {bool retry = false}) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await send();
      } on NetHttpError catch (e) {
        if (retry && e.isServerError && attempt < c.retries) {
          await Future<void>.delayed(c.backoff * (1 << attempt));
          continue;
        }
        throw ApiHttpError(e.status);
      } on NetTimeout {
        throw const ApiTimeout();
      } on NetCancelled {
        throw const ApiCancelled();
      } on NetDecodeError catch (e) {
        throw ApiDecode(e.message);
      } on NetError catch (e) {
        throw ApiNetwork(e.message);
      }
    }
  }

  @override
  Future<Item> getItem(int id) =>
      _call(() => net.get('/items/$id', as: Item.fromJson), retry: true);

  @override
  Future<Item> createItem(String name) =>
      _call(() => net.post('/items', json: {'name': name}, as: Item.fromJson));

  @override
  Future<Item> flaky(String key) => _call(
    () => net.get('/flaky', query: {'key': key}, as: Item.fromJson),
    retry: true,
  );

  @override
  Future<Item> always500() =>
      _call(() => net.get('/always500', as: Item.fromJson), retry: true);

  @override
  Future<Item> badJson() => _call(() => net.get('/bad-json', as: Item.fromJson));

  @override
  Future<Item> slow(String id, {int ms = 3000, Duration? timeout, Cancel? cancel}) {
    CancelToken? token;
    if (cancel != null) {
      token = CancelToken();
      cancel.future.then((_) => token!.cancel());
    }
    return _call(
      () => net.get(
        '/slow',
        query: {'id': id, 'ms': ms},
        as: Item.fromJson,
        timeout: timeout,
        cancel: token,
      ),
    );
  }

  @override
  Future<Item> secure() => _call(() => net.get('/secure', as: Item.fromJson));

  @override
  Future<int> download() =>
      _call(() async => (await net.send(NetRequest('GET', '/large'))).bytes.length);

  @override
  void close() => net.close();
}
