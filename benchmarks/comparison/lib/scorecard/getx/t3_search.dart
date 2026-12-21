import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../api.dart';

class SearchController extends GetxController {
  SearchController(this.api);
  final Api api;
  final query = ''.obs;
  final results = <String>[].obs;
  int _latest = 0;

  @override
  void onInit() {
    super.onInit();
    debounce(query, (q) async {
      final token = ++_latest;
      final found = await api.search(q);
      if (token == _latest) results.assignAll(found);
    }, time: const Duration(milliseconds: 300));
  }
}

Widget searchView(Api api, Widget Function(void Function(String)) field) {
  final c = Get.put(SearchController(api));
  return Column(
    children: [
      field((q) => c.query.value = q),
      Obx(() => Text(c.results.join(', '))),
    ],
  );
}
