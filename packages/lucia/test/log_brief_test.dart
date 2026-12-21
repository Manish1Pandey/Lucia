// A store-change log line stays short however big the state is: a large
// collection is not turned into text in full on every change.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  late MemorySink sink;
  setUp(() {
    sink = MemorySink();
    Lucia.logger = Logger(level: LogLevel.trace, sinks: [sink]);
  });
  tearDown(() => Lucia.logger = Logger(level: LogLevel.off));

  String lastLine() => sink.records.last.message;

  test('a 10,000-item list shows 20 items and how many more', () {
    final items = ListCell<int>(List.generate(10000, (i) => i));
    items.add(10000);
    final line = lastLine();
    expect(line, contains('[0, 1, 2,'));
    expect(line, contains('… +9980 more]'));
    expect(line, contains('… +9981 more]'));
    expect(line.length, lessThan(400));
    items.dispose();
  });

  test('sets and maps are cut the same way', () {
    final set = SetCell<int>(Set.of(List.generate(100, (i) => i)));
    set.add(100);
    expect(lastLine(), contains('… +81 more}'));
    final map = MapCell<int, int>({for (var i = 0; i < 50; i++) i: i});
    map[50] = 50;
    expect(lastLine(), contains('0: 0, 1: 1'));
    expect(lastLine(), contains('… +31 more}'));
    set.dispose();
    map.dispose();
  });

  test('small states are shown in full', () {
    final items = ListCell<int>([1, 2]);
    items.add(3);
    expect(lastLine(), endsWith('[1, 2] -> [1, 2, 3]'));
    items.dispose();
  });

  test('long text is cut at 200 characters', () {
    final cell = Cell<String>('');
    cell.set('x' * 5000);
    expect(lastLine(), contains('… (5000 chars)'));
    expect(lastLine().length, lessThan(300));
    cell.dispose();
  });
}
