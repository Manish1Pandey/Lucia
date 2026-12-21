import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/scorecard/api.dart';
import 'package:lucia_comparison/scorecard/lucia/t2_load.dart';

void main() {
  test('loads orders', () async {
    final orders = Orders(Api());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(orders.state.data, ['tea', 'cake']);
  });
}
