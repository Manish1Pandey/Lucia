// docs.flutter.dev simple state management: CartModel, test, ChangeNotifierProvider, Consumer, Provider.of
import 'dart:collection';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
class Item { Item(this.name); final String name; }
class CartModel extends ChangeNotifier {
  final List<Item> _items = [];
  UnmodifiableListView<Item> get items => UnmodifiableListView(_items);
  int get totalPrice => _items.length * 42;
  void add(Item item) {
    _items.add(item);
    notifyListeners();
  }
  void removeAll() {
    _items.clear();
    notifyListeners();
  }
}
void t() {
test('adding item increases total cost', () {
  final cart = CartModel();
  final startingPrice = cart.totalPrice;
  var i = 0;
  cart.addListener(() {
    expect(cart.totalPrice, greaterThan(startingPrice));
    i++;
  });
  cart.add(Item('Dash'));
  expect(i, 1);
});
}
class MyApp extends StatelessWidget { const MyApp({super.key}); @override Widget build(BuildContext c) {
return Consumer<CartModel>(
  builder: (context, cart, child) {
    return Text('Total price: ${cart.totalPrice}');
  },
);
}}
void main() {
  runApp(
    ChangeNotifierProvider(
      create: (context) => CartModel(),
      child: const MyApp(),
    ),
  );
}
void f(BuildContext context) {
Provider.of<CartModel>(context, listen: false).removeAll();
}
