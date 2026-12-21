import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chopper/chopper.dart';
import 'package:http/http.dart' as http;

import '../harness/contract.dart';

part 'chopper_client.chopper.dart';

@ChopperApi()
abstract class ItemService extends ChopperService {
  static ItemService create([ChopperClient? client]) => _$ItemService(client);

  @GET(path: '/items/{id}')
  Future<Response<Map<String, dynamic>>> getItem(@Path() int id);

  @POST(path: '/items')
  Future<Response<Map<String, dynamic>>> createItem(@Body() Map<String, dynamic> body);

  @GET(path: '/flaky')
  Future<Response<Map<String, dynamic>>> flaky(@Query() String key);

  @GET(path: '/always500')
  Future<Response<Map<String, dynamic>>> always500();

  @GET(path: '/bad-json')
  Future<Response<Map<String, dynamic>>> badJson();

  @GET(path: '/slow')
  Future<Response<Map<String, dynamic>>> slow(
    @Query() String id,
    @Query() int ms,
    @AbortTrigger() Future<void>? abort,
  );

  @GET(path: '/secure')
  Future<Response<Map<String, dynamic>>> secure();

  // The client-wide JsonConverter breaks Stream bodies; opt this one out.
  @GET(path: '/large')
  @FactoryConverter(response: rawResponse)
  Future<Response<Stream<List<int>>>> download();
}

Response<Stream<List<int>>> rawResponse(Response r) =>
    r.copyWith<Stream<List<int>>>(body: r.body as Stream<List<int>>);

class _Log implements Interceptor {
  _Log(this.c);
  final ClientConfig c;
  @override
  FutureOr<Response<B>> intercept<B>(Chain<B> chain) async {
    final r = chain.request;
    r.headers['authorization'] = 'Bearer ${c.tokens.token}';
    c.log('-> ${r.method} ${r.url.path}');
    final res = await chain.proceed(r);
    c.log('<- ${res.statusCode} ${r.url.path}');
    return res;
  }
}

class _Retry implements Interceptor {
  _Retry(this.c);
  final ClientConfig c;
  @override
  FutureOr<Response<B>> intercept<B>(Chain<B> chain) async {
    for (var attempt = 0; ; attempt++) {
      final res = await chain.proceed(chain.request);
      if (chain.request.method != 'GET' || res.statusCode < 500 || attempt >= c.retries) {
        return res;
      }
      await Future<void>.delayed(c.backoff * (1 << attempt));
    }
  }
}

class _Auth extends Authenticator {
  _Auth(this.c);
  final ClientConfig c;
  Future<bool>? _refreshing;
  @override
  Future<Request?> authenticate(Request request, Response response, [Request? original]) async {
    if (response.statusCode != 401) return null;
    final ok = await (_refreshing ??= c.tokens.refresh().whenComplete(() => _refreshing = null));
    if (!ok) return null;
    return request.copyWith(
      headers: {...request.headers, 'authorization': 'Bearer ${c.tokens.token}'},
    );
  }
}

class ChopperApiClient implements ApiClient {
  ChopperApiClient(this.c) {
    chopper = ChopperClient(
      baseUrl: Uri.parse(c.baseUrl),
      services: [ItemService.create()],
      converter: const JsonConverter(),
      interceptors: [_Retry(c), _Log(c)],
      authenticator: _Auth(c),
    );
    api = chopper.getService<ItemService>();
  }
  final ClientConfig c;
  late final ChopperClient chopper;
  late final ItemService api;

  @override
  String get name => 'chopper';

  /// Chopper does not throw on non-2xx and has no client-wide timeout, so
  /// the timeout and error mapping live here.
  Future<Response<T>> _guard<T>(
    Future<Response<T>> Function(Future<void> abort) call, {
    Duration? timeout,
    Cancel? cancel,
  }) async {
    final abort = Completer<void>();
    var timedOut = false;
    final timer = Timer(timeout ?? c.timeout, () {
      timedOut = true;
      if (!abort.isCompleted) abort.complete();
    });
    cancel?.future.then((_) {
      if (!abort.isCompleted) abort.complete();
    });
    try {
      final res = await call(abort.future);
      if (!res.isSuccessful) throw ApiHttpError(res.statusCode);
      return res;
    } on http.RequestAbortedException {
      throw timedOut ? const ApiTimeout() : const ApiCancelled();
    } on SocketException catch (e) {
      throw ApiNetwork('$e');
    } on http.ClientException catch (e) {
      throw ApiNetwork('$e');
    } on ApiError {
      rethrow;
    } catch (e) {
      throw ApiDecode('$e');
    } finally {
      timer.cancel();
    }
  }

  Future<Item> _item(Future<Response<Map<String, dynamic>>> Function() call) async {
    final res = await _guard((_) => call());
    try {
      return Item.fromJson(res.body!);
    } catch (e) {
      throw ApiDecode('$e');
    }
  }

  @override
  Future<Item> getItem(int id) => _item(() => api.getItem(id));

  @override
  Future<Item> createItem(String name) => _item(() => api.createItem({'name': name}));

  @override
  Future<Item> flaky(String key) => _item(() => api.flaky(key));

  @override
  Future<Item> always500() => _item(() => api.always500());

  @override
  Future<Item> badJson() => _item(() => api.badJson());

  @override
  Future<Item> slow(String id, {int ms = 3000, Duration? timeout, Cancel? cancel}) async {
    final res = await _guard((abort) => api.slow(id, ms, abort), timeout: timeout, cancel: cancel);
    return Item.fromJson(res.body!);
  }

  @override
  Future<Item> secure() => _item(() => api.secure());

  @override
  Future<int> download() async {
    final res = await _guard((_) => api.download());
    final bytes = BytesBuilder(copy: false);
    await res.body!.forEach(bytes.add);
    return bytes.takeBytes().length;
  }

  @override
  void close() => chopper.dispose();
}
