// dio setup shared by the dio and retrofit clients (counted in both).
import 'dart:async';

import 'package:dio/dio.dart';

import '../harness/contract.dart';

Dio buildDio(ClientConfig c) {
  final dio = Dio(BaseOptions(
    baseUrl: c.baseUrl,
    connectTimeout: c.timeout,
    receiveTimeout: c.timeout,
  ));
  dio.interceptors.addAll([_Log(c), _Auth(c, dio), _Retry(c, dio)]);
  return dio;
}

class _Log extends Interceptor {
  _Log(this.c);
  final ClientConfig c;
  @override
  void onRequest(RequestOptions o, RequestInterceptorHandler h) {
    c.log('-> ${o.method} ${o.uri.path}');
    h.next(o);
  }

  @override
  void onResponse(Response r, ResponseInterceptorHandler h) {
    c.log('<- ${r.statusCode} ${r.requestOptions.uri.path}');
    h.next(r);
  }

  @override
  void onError(DioException e, ErrorInterceptorHandler h) {
    c.log('xx ${e.response?.statusCode ?? e.type} ${e.requestOptions.uri.path}');
    h.next(e);
  }
}

class _Auth extends Interceptor {
  _Auth(this.c, this.dio);
  final ClientConfig c;
  final Dio dio;
  Future<bool>? _refreshing;

  @override
  void onRequest(RequestOptions o, RequestInterceptorHandler h) {
    o.headers['authorization'] = 'Bearer ${c.tokens.token}';
    h.next(o);
  }

  @override
  Future<void> onError(DioException e, ErrorInterceptorHandler h) async {
    final o = e.requestOptions;
    if (e.response?.statusCode != 401 || o.extra['refreshed'] == true) {
      return h.next(e);
    }
    final ok = await (_refreshing ??= c.tokens.refresh().whenComplete(
      () => _refreshing = null,
    ));
    if (!ok) return h.next(e);
    o.extra['refreshed'] = true;
    try {
      h.resolve(await dio.fetch(o));
    } on DioException catch (e2) {
      h.next(e2);
    }
  }
}

class _Retry extends Interceptor {
  _Retry(this.c, this.dio);
  final ClientConfig c;
  final Dio dio;

  @override
  Future<void> onError(DioException e, ErrorInterceptorHandler h) async {
    final o = e.requestOptions;
    final attempt = (o.extra['attempt'] as int?) ?? 0;
    final status = e.response?.statusCode ?? 0;
    if (o.method != 'GET' || status < 500 || attempt >= c.retries) {
      return h.next(e);
    }
    await Future<void>.delayed(c.backoff * (1 << attempt));
    o.extra['attempt'] = attempt + 1;
    try {
      h.resolve(await dio.fetch(o));
    } on DioException catch (e2) {
      h.next(e2);
    }
  }
}

ApiError mapDioError(Object e) {
  if (e is ApiError) return e;
  if (e is! DioException) return ApiDecode('$e');
  return switch (e.type) {
    DioExceptionType.badResponse => ApiHttpError(e.response!.statusCode!),
    DioExceptionType.cancel => const ApiCancelled(),
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => const ApiTimeout(),
    DioExceptionType.connectionError => ApiNetwork('${e.message}'),
    _ => e.error is FormatException || e.error is TypeError
        ? ApiDecode('${e.error}')
        : ApiNetwork('${e.error ?? e.message}'),
  };
}

CancelToken? dioCancel(Cancel? cancel) {
  if (cancel == null) return null;
  final t = CancelToken();
  cancel.future.then((_) => t.cancel());
  return t;
}
