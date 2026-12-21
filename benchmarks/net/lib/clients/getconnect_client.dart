import 'dart:async';
import 'dart:typed_data';

import 'package:get/get_connect.dart';

import '../harness/contract.dart';

class GetConnectClient extends GetConnect implements ApiClient {
  GetConnectClient(this.c) {
    baseUrl = c.baseUrl;
    timeout = c.timeout;
    _setUp(httpClient);
  }

  final ClientConfig c;
  Future<bool>? _refreshing;

  @override
  String get name => 'GetConnect';

  void _setUp(GetHttpClient http) {
    http.addRequestModifier<dynamic>((r) {
      r.headers['authorization'] = 'Bearer ${c.tokens.token}';
      c.log('-> ${r.method.toUpperCase()} ${r.url.path}');
      return r;
    });
    http.addResponseModifier<dynamic>((r, res) {
      c.log('<- ${res.statusCode} ${r.url.path}');
      return res;
    });
    http.addAuthenticator<dynamic>((r) async {
      await (_refreshing ??= c.tokens.refresh().whenComplete(() => _refreshing = null));
      r.headers['authorization'] = 'Bearer ${c.tokens.token}';
      return r;
    });
  }

  /// GetConnect has no typed errors: failures come back as a Response with
  /// a null status and a text reason.
  T _check<T>(Response<dynamic> res, T Function(dynamic body) decode, {bool cancelled = false}) {
    final status = res.statusCode;
    if (status == null) {
      final why = res.statusText ?? '';
      if (cancelled) throw const ApiCancelled();
      if (why.contains('TimeoutException')) throw const ApiTimeout();
      throw ApiNetwork(why);
    }
    if (res.hasError) throw ApiHttpError(status);
    try {
      return decode(res.body);
    } catch (e) {
      throw ApiDecode('$e');
    }
  }

  Item _item(dynamic body) => Item.fromJson(body as Map<String, dynamic>);

  Future<Response<dynamic>> _retry(Future<Response<dynamic>> Function() send) async {
    for (var attempt = 0; ; attempt++) {
      final res = await send();
      if ((res.statusCode ?? 0) < 500 || attempt >= c.retries) return res;
      await Future<void>.delayed(c.backoff * (1 << attempt));
    }
  }

  @override
  Future<Item> getItem(int id) async =>
      _check(await _retry(() => get('/items/$id')), _item);

  @override
  Future<Item> createItem(String name) async =>
      _check(await post('/items', {'name': name}), _item);

  @override
  Future<Item> flaky(String key) async =>
      _check(await _retry(() => get('/flaky', query: {'key': key})), _item);

  @override
  Future<Item> always500() async =>
      _check(await _retry(() => get('/always500')), _item);

  @override
  Future<Item> badJson() async => _check(await get('/bad-json'), _item);

  /// No per-request cancel or timeout: a dedicated client per call, closed
  /// (force) on cancel.
  @override
  Future<Item> slow(String id, {int ms = 3000, Duration? timeout, Cancel? cancel}) async {
    final http = GetHttpClient(baseUrl: c.baseUrl, timeout: timeout ?? c.timeout);
    _setUp(http);
    var cancelled = false;
    cancel?.future.then((_) {
      cancelled = true;
      http.close();
    });
    try {
      final res = await http.get<dynamic>('/slow', query: {'id': id, 'ms': '$ms'});
      return _check<Item>(res, _item, cancelled: cancelled);
    } finally {
      http.close();
    }
  }

  @override
  Future<Item> secure() async => _check(await get('/secure'), _item);

  /// The default path decodes the body as UTF-8 text; binary needs a
  /// responseInterceptor that reads the raw stream.
  @override
  Future<int> download() async {
    final res = await httpClient.get<int>(
      '/large',
      responseInterceptor: (req, type, raw) async {
        final bytes = BytesBuilder(copy: false);
        await raw.forEach(bytes.add);
        return Response<int>(request: req, statusCode: raw.statusCode, body: bytes.takeBytes().length);
      },
    );
    return _check(res, (b) => b as int);
  }

  @override
  void close() => httpClient.close();
}
