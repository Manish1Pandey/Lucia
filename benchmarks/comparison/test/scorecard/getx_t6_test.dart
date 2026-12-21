import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/scorecard/api.dart';
import 'package:lucia_comparison/scorecard/getx/t2_load.dart';

void main() {
  test('loads orders', () async {
    final c = OrdersController(Api())..onInit();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(c.status.isSuccess, isTrue);
    expect(c.state, ['tea', 'cake']);
  });
}
