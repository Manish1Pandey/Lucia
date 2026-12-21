// Shared by both sides of the scorecard; not counted.
import 'dart:async';

class Api {
  Api({this.orders = const ['tea', 'cake'], this.failPay = false});
  final List<String> orders;
  final bool failPay;
  int searches = 0;

  Future<List<String>> fetchOrders() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return orders;
  }

  Future<List<String>> search(String q) async {
    searches++;
    // Earlier (shorter) queries answer later, so a stale answer would win
    // if the code did not cancel it.
    await Future<void>.delayed(Duration(milliseconds: 200 - q.length * 10));
    return ['$q 1', '$q 2'];
  }

  Future<void> pay() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (failPay) throw 'card declined';
  }
}
