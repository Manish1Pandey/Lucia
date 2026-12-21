import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../shared.dart';

// The controller only holds the current request; FutureBuilder drops the
// answer of a replaced future, so a late, stale answer can never win.
class ShopController extends GetxController {
  ShopController(this.api);
  final FakeApi api;
  final query = ''.obs;
  final results = Rxn<Future<List<Product>>>();
  final cart = <Product>[].obs;

  @override
  void onInit() {
    super.onInit();
    debounce(query, (_) => retry(), time: const Duration(milliseconds: 300));
  }

  void retry() => results.value = api.search(query.value);
}

class GetxExpertShop extends StatelessWidget {
  const GetxExpertShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) {
    final c = Get.put(ShopController(api));
    return Column(
      children: [
        SearchField(onChanged: c.query.call),
        Obx(() {
          Builds.hit('badge');
          return Text('Cart: ${c.cart.length}');
        }),
        Obx(() {
          Builds.hit('total');
          return Text('Total: ${c.cart.fold(0, (sum, p) => sum + p.price)}');
        }),
        Obx(
          () => FutureBuilder(
            future: c.results.value,
            builder: (_, snapshot) {
              Builds.hit('results');
              return switch (snapshot) {
                AsyncSnapshot(connectionState: ConnectionState.waiting) =>
                  const Text('Loading'),
                AsyncSnapshot(:final error?) => Column(
                  children: [
                    Text('Error: $error'),
                    Button('Retry', onTap: c.retry),
                  ],
                ),
                AsyncSnapshot(:final data) => Column(
                  children: [...?data?.map(ProductRow.new)],
                ),
              };
            },
          ),
        ),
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
