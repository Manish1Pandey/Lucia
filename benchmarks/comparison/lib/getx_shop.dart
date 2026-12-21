import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import 'shared.dart';

class ShopController extends GetxController {
  ShopController(this.api);
  final FakeApi api;

  final query = ''.obs;
  final results = <Product>[].obs;
  final loading = false.obs;
  final error = Rxn<Object>();
  final cart = <Product>[].obs;
  int _latest = 0;

  int get total => cart.fold(0, (sum, p) => sum + p.price);

  @override
  void onInit() {
    super.onInit();
    debounce(query, (_) => fetch(), time: const Duration(milliseconds: 300));
  }

  Future<void> fetch() async {
    final token = ++_latest;
    loading.value = true;
    error.value = null;
    try {
      final found = await api.search(query.value);
      if (token == _latest) results.assignAll(found);
    } catch (e) {
      if (token == _latest) error.value = e;
    } finally {
      if (token == _latest) loading.value = false;
    }
  }
}

class GetxShop extends StatelessWidget {
  const GetxShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) {
    final c = Get.put(ShopController(api));
    return Column(
      children: [
        SearchField(onChanged: (q) => c.query.value = q),
        Obx(() {
          Builds.hit('badge');
          return Text('Cart: ${c.cart.length}');
        }),
        Obx(() {
          Builds.hit('total');
          return Text('Total: ${c.total}');
        }),
        Obx(() {
          Builds.hit('results');
          if (c.loading.value) return const Text('Loading');
          final error = c.error.value;
          if (error != null) {
            return Column(
              children: [
                Text('Error: $error'),
                Button('Retry', onTap: c.fetch),
              ],
            );
          }
          return Column(children: [for (final p in c.results) ProductRow(p)]);
        }),
      ],
    );
  }
}

class ProductRow extends StatelessWidget {
  const ProductRow(this.product, {super.key});
  final Product product;

  @override
  Widget build(BuildContext context) {
    Builds.hit('row');
    return Button(
      'Add ${product.id}',
      onTap: () => Get.find<ShopController>().cart.add(product),
    );
  }
}
