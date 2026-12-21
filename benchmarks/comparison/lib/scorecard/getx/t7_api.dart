import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../user.dart';

class UserProvider extends GetConnect {
  UserProvider(this.baseUrl, this.token);
  final String baseUrl;
  final String token;

  @override
  void onInit() {
    httpClient.baseUrl = baseUrl;
    httpClient.addRequestModifier<dynamic>((request) {
      request.headers['Authorization'] = 'Bearer $token';
      return request;
    });
  }

  Future<User> me() async {
    final response = await get(
      '/me',
      decoder: (body) => User.fromJson(body as Map<String, dynamic>),
    );
    if (response.hasError) throw Exception(response.statusText);
    return response.body!;
  }
}

class MeController extends GetxController with StateMixin<User> {
  MeController(this.baseUrl, this.token);
  final String baseUrl;
  final String token;

  @override
  void onInit() {
    super.onInit();
    Get.put(UserProvider(baseUrl, token)).me().then(
      (user) => change(user, status: RxStatus.success()),
      onError: (Object e) => change(null, status: RxStatus.error('$e')),
    );
  }
}

Widget meView(String baseUrl, String token) {
  final c = Get.put(MeController(baseUrl, token));
  return c.obx(
    (user) => Text(user!.name),
    onLoading: const Text('Loading'),
    onError: (e) => const Text('Error'),
  );
}
