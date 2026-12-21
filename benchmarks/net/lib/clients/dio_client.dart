import 'package:dio/dio.dart';

import '../harness/contract.dart';
import 'dio_shared.dart';

class DioClient implements ApiClient {
  DioClient(ClientConfig c) : dio = buildDio(c);
  final Dio dio;

  @override
  String get name => 'dio';

  Future<Item> _item(Future<Response<dynamic>> call) async {
    try {
      final res = await call;
      return Item.fromJson(res.data as Map<String, dynamic>);
    } catch (e) {
      throw mapDioError(e);
    }
  }

  @override
  Future<Item> getItem(int id) => _item(dio.get('/items/$id'));

  @override
  Future<Item> createItem(String name) =>
      _item(dio.post('/items', data: {'name': name}));

  @override
  Future<Item> flaky(String key) =>
      _item(dio.get('/flaky', queryParameters: {'key': key}));

  @override
  Future<Item> always500() => _item(dio.get('/always500'));

  @override
  Future<Item> badJson() => _item(dio.get('/bad-json'));

  @override
  Future<Item> slow(String id, {int ms = 3000, Duration? timeout, Cancel? cancel}) =>
      _item(dio.get(
        '/slow',
        queryParameters: {'id': id, 'ms': ms},
        options: Options(receiveTimeout: timeout),
        cancelToken: dioCancel(cancel),
      ));

  @override
  Future<Item> secure() => _item(dio.get('/secure'));

  @override
  Future<int> download() async {
    try {
      final res = await dio.get<List<int>>(
        '/large',
        options: Options(responseType: ResponseType.bytes),
      );
      return res.data!.length;
    } catch (e) {
      throw mapDioError(e);
    }
  }

  @override
  void close() => dio.close(force: true);
}
