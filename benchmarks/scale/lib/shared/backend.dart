// A deterministic in-memory backend with real delays, shared by both apps.
import 'dart:async';

import 'models.dart';

class AuthFailure implements Exception {
  @override
  String toString() => 'Wrong email or password';
}

class OfflineFailure implements Exception {
  @override
  String toString() => 'You are offline';
}

class PaymentFailure implements Exception {
  @override
  String toString() => 'Card declined';
}

class Backend {
  Backend({this.latency = const Duration(milliseconds: 150)});

  final Duration latency;
  bool offline = false;
  int requests = 0;

  static const pageSize = 20;
  static final catalog = [
    for (var i = 1; i <= 100; i++)
      Product(
        id: i,
        name: 'Product $i',
        cents: (i * 137) % 5000 + 199,
        description: 'Description of product $i. Solid, simple, useful.',
      ),
  ];

  Future<T> _call<T>(T Function() answer, {Duration? delay}) async {
    requests++;
    await Future<void>.delayed(delay ?? latency);
    if (offline) throw OfflineFailure();
    return answer();
  }

  Future<User> logIn(String email, String password) => _call(() {
    if (!email.contains('@') || password != 'secret1') throw AuthFailure();
    return (email: email, name: email.split('@').first);
  }, delay: latency * 2);

  Future<ProductPage> page(int number, {String query = ''}) => _call(() {
    final q = query.trim().toLowerCase();
    final all = q.isEmpty
        ? catalog
        : catalog.where((p) => p.name.toLowerCase().contains(q)).toList();
    final start = number * pageSize;
    final items = start >= all.length
        ? <Product>[]
        : all.sublist(start, (start + pageSize).clamp(0, all.length));
    return (items: items, hasMore: start + pageSize < all.length);
  });

  Future<Product> product(int id) => _call(() => catalog[id - 1]);

  Future<String> pay(int cents, String card) => _call(() {
    if (card.trim() == '0000') throw PaymentFailure();
    return 'R-$cents-${card.trim().length}';
  }, delay: latency * 3);
}
