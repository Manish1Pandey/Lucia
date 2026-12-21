import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../tap.dart';

final signedIn = false.obs;
final bought = Rxn<bool>();
final tab = 0.obs;

class SignedInOnly extends GetMiddleware {
  @override
  RouteSettings? redirect(String? route) =>
      signedIn.value ? null : const RouteSettings(name: '/sign-in');
}

Widget homeTab() => Column(
  children: [
    Obx(() => Text('Bought: ${bought.value}')),
    tap(
      'Open 7',
      () async => bought.value = await Get.toNamed<bool>('/products/7'),
    ),
  ],
);

Widget accountTab() => tap('Sign out', () {
  signedIn.value = false;
  Get.offAllNamed<void>('/sign-in');
});

Widget t8App() => GetMaterialApp(
  initialRoute: '/',
  getPages: [
    GetPage(
      name: '/sign-in',
      page: () => tap('Sign in', () {
        signedIn.value = true;
        Get.offAllNamed<void>('/');
      }),
    ),
    GetPage(
      name: '/products/:id',
      middlewares: [SignedInOnly()],
      page: () {
        final id = int.parse(Get.parameters['id']!);
        return Column(
          children: [
            Text('Product $id'),
            tap('Buy', () => Get.back(result: true)),
          ],
        );
      },
    ),
    GetPage(
      name: '/',
      middlewares: [SignedInOnly()],
      page: () => Column(
        children: [
          Expanded(
            child: Obx(
              () => IndexedStack(
                index: tab.value,
                children: [homeTab(), accountTab()],
              ),
            ),
          ),
          Row(
            children: [
              tap('Home', () => tab.value = 0),
              tap('Account', () => tab.value = 1),
            ],
          ),
        ],
      ),
    ),
  ],
);
