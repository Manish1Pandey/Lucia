// debugSetTakesFastPath must stay true for a plain cell after a tracker read
// it. On dart2wasm the tracker sets _readFlag (16) on the source, which is in
// _flagMask but not in _slowMask, so the helper wrongly reports false.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugSetTakesFastPath;

void main() {
  test('plain cell read by a Derived still takes the fast path', () {
    final cell = Cell(0);
    final d = Derived(() => cell.state + 1);
    void l() {}
    d.addListener(l);
    expect(d.peek, 1);
    expect(debugSetTakesFastPath(cell), isTrue);
    d.removeListener(l);
  });
}
