import 'package:flutter_test/flutter_test.dart';
import 'package:row7_bench/core.dart';

void main() {
  test('smoke', () async {
    expect(await lucia() - n * (n + 1), n);
    expect(await luciaPlain() - n * (n + 1), n);
  });
}
