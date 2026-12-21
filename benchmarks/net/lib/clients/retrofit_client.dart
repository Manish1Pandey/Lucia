import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../harness/contract.dart';
import 'dio_shared.dart';

part 'retrofit_client.g.dart';

@RestApi()
abstract class ItemApi {
  factory ItemApi(Dio dio, {String? baseUrl}) = _ItemApi;

  @GET('/items/{id}')
  Future<Item> getItem(@Path('id') int id);

  @POST('/items')
  Future<Item> createItem(@Body() Map<String, dynamic> body);

  @GET('/flaky')
  Future<Item> flaky(@Query('key') String key);

  @GET('/always500')
  Future<Item> always500();

  @GET('/bad-json')
  Future<Item> badJson();

  @GET('/slow')
  Future<Item> slow(
    @Query('id') String id,
    @Query('ms') int ms,
    @DioOptions() Options options,
    @CancelRequest() CancelToken? cancel,
  );

  // @CancelRequest is ignored when combined with @DioOptions (measured), so
  // cancellable calls use this variant without options.
  @GET('/slow')
  Future<Item> slowCancellable(
    @Query('id') String id,
    @Query('ms') int ms,
    @CancelRequest() CancelToken? cancel,
  );

  @GET('/secure')
  Future<Item> secure();

  @GET('/large')
  @DioResponseType(ResponseType.bytes)
  Future<HttpResponse<List<int>>> download();
}

class RetrofitClient implements ApiClient {
  RetrofitClient(ClientConfig c) : dio = buildDio(c) {
    api = ItemApi(dio);
  }
  final Dio dio;
  late final ItemApi api;

  @override
  String get name => 'retrofit';

  Future<T> _guard<T>(Future<T> call) async {
    try {
      return await call;
    } catch (e) {
      throw mapDioError(e);
    }
  }

  @override
  Future<Item> getItem(int id) => _guard(api.getItem(id));

  @override
  Future<Item> createItem(String name) => _guard(api.createItem({'name': name}));

  @override
  Future<Item> flaky(String key) => _guard(api.flaky(key));

  @override
  Future<Item> always500() => _guard(api.always500());

  @override
  Future<Item> badJson() => _guard(api.badJson());

  @override
  Future<Item> slow(String id, {int ms = 3000, Duration? timeout, Cancel? cancel}) =>
      _guard(cancel != null
          ? api.slowCancellable(id, ms, dioCancel(cancel))
          : api.slow(id, ms, Options(receiveTimeout: timeout), null));

  @override
  Future<Item> secure() => _guard(api.secure());

  @override
  Future<int> download() async => (await _guard(api.download())).data.length;

  @override
  void close() => dio.close(force: true);
}
