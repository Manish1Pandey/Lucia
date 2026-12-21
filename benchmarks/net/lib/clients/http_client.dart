import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../harness/contract.dart';

class HttpPackageClient implements ApiClient {
  HttpPackageClient(this.c);

  final ClientConfig c;
  final http.Client _client = http.Client();
  Future<bool>? _refreshing;

  @override
  String get name => 'http';

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? json,
    Duration? timeout,
    Cancel? cancel,
    bool retry = false,
    bool refreshed = false,
  }) async {
    for (var attempt = 0; ; attempt++) {
      final url = Uri.parse('${c.baseUrl}$path').replace(queryParameters: query);
      final abort = Completer<void>();
      var timedOut = false;
      final timer = Timer(timeout ?? c.timeout, () {
        timedOut = true;
        if (!abort.isCompleted) abort.complete();
      });
      cancel?.future.then((_) {
        if (!abort.isCompleted) abort.complete();
      });
      final req = http.AbortableRequest(method, url, abortTrigger: abort.future)
        ..headers['accept'] = 'application/json'
        ..headers['authorization'] = 'Bearer ${c.tokens.token}';
      if (json != null) {
        req.headers['content-type'] = 'application/json';
        req.body = jsonEncode(json);
      }
      c.log('-> $method $path');
      final http.Response res;
      try {
        res = await http.Response.fromStream(await _client.send(req));
      } on http.RequestAbortedException {
        c.log('xx abort $path');
        throw timedOut ? const ApiTimeout() : const ApiCancelled();
      } on SocketException catch (e) {
        throw ApiNetwork('$e');
      } on http.ClientException catch (e) {
        throw ApiNetwork('$e');
      } finally {
        timer.cancel();
      }
      c.log('<- ${res.statusCode} $path');
      if (res.statusCode == 401 && !refreshed) {
        final ok = await (_refreshing ??= c.tokens.refresh().whenComplete(
          () => _refreshing = null,
        ));
        if (ok) {
          return _send(method, path,
              query: query, json: json, timeout: timeout, cancel: cancel,
              retry: retry, refreshed: true);
        }
      }
      if (res.statusCode >= 500 && retry && attempt < c.retries) {
        await Future<void>.delayed(c.backoff * (1 << attempt));
        continue;
      }
      if (res.statusCode < 200 || res.statusCode > 299) {
        throw ApiHttpError(res.statusCode);
      }
      return res;
    }
  }

  Item _item(http.Response res) {
    try {
      return Item.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    } catch (e) {
      throw ApiDecode('$e');
    }
  }

  @override
  Future<Item> getItem(int id) async =>
      _item(await _send('GET', '/items/$id', retry: true));

  @override
  Future<Item> createItem(String name) async =>
      _item(await _send('POST', '/items', json: {'name': name}));

  @override
  Future<Item> flaky(String key) async =>
      _item(await _send('GET', '/flaky', query: {'key': key}, retry: true));

  @override
  Future<Item> always500() async =>
      _item(await _send('GET', '/always500', retry: true));

  @override
  Future<Item> badJson() async => _item(await _send('GET', '/bad-json'));

  @override
  Future<Item> slow(String id, {int ms = 3000, Duration? timeout, Cancel? cancel}) async =>
      _item(await _send('GET', '/slow',
          query: {'id': id, 'ms': '$ms'}, timeout: timeout, cancel: cancel));

  @override
  Future<Item> secure() async => _item(await _send('GET', '/secure'));

  @override
  Future<int> download() async =>
      (await _send('GET', '/large')).bodyBytes.length;

  @override
  void close() => _client.close();
}
