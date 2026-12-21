// Widget keys used by the scripted session; identical in both apps.
import 'package:flutter/widgets.dart';

abstract final class K {
  static const email = Key('email');
  static const password = Key('password');
  static const signIn = Key('signIn');
  static const loginError = Key('loginError');
  static const productList = Key('productList');
  static const search = Key('search');
  static const offlineBanner = Key('offlineBanner');
  static const listError = Key('listError');
  static const cartButton = Key('cartButton');
  static const cartBadge = Key('cartBadge');
  static const ordersButton = Key('ordersButton');
  static const settingsButton = Key('settingsButton');
  static const detailName = Key('detailName');
  static const like = Key('like');
  static const addToCart = Key('addToCart');
  static const cartTotal = Key('cartTotal');
  static const checkout = Key('checkout');
  static const address = Key('address');
  static const card = Key('card');
  static const pay = Key('pay');
  static const checkoutError = Key('checkoutError');
  static const confirmation = Key('confirmation');
  static const done = Key('done');
  static const darkMode = Key('darkMode');
  static const offlineMode = Key('offlineMode');
  static const signOut = Key('signOut');
  static Key product(int id) => Key('product-$id');
  static Key inc(int id) => Key('inc-$id');
  static Key dec(int id) => Key('dec-$id');
  static Key order(int id) => Key('order-$id');
}
