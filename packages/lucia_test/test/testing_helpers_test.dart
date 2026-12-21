// timeTest / FakeTime, isAsyncLoading / isAsyncData / isAsyncError, and the
// tester steps typeText, tapText, expectText, expectTexts.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_test/lucia_test.dart';

class Box extends StatelessWidget {
  const Box({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Scope(
      create: [ListCell<String>.new, () => Cell<String>('')],
      child: Builder(
        builder: (context) {
          final items = context.of<ListCell<String>>();
          final typed = context.of<Cell<String>>();
          return Column(
            children: [
              EditableText(
                controller: TextEditingController(),
                focusNode: FocusNode(),
                style: const TextStyle(),
                cursorColor: const Color(0xFF000000),
                backgroundCursorColor: const Color(0xFF888888),
                onChanged: typed.set,
              ),
              Watch((_) => Text('Typed: ${typed.state}')),
              Watch((_) => Text('Items: ${items.length}')),
              GestureDetector(
                onTap: () => items.add('x'),
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    ),
  );
}

void main() {
  group('timeTest', () {
    timeTest('debounce runs only when the clock moves', (time) async {
      final results = AsyncCell<int>.data(0);
      var calls = 0;
      unawaited(
        results.loadDebounced(const Duration(milliseconds: 300), () async {
          calls++;
          return 5;
        }),
      );
      await time.ms(299);
      expect(calls, 0);
      await time.ms(1);
      expect(calls, 1);
      expect(results, isAsyncData(5));
      results.dispose();
    });

    timeTest('each: values one gap apart, one request', (time) async {
      final results = AsyncCell<int>.data(0);
      final seen = <String>[];
      await time.each(['a', 'ap', 'app'], 50, (q) {
        seen.add(q);
        results.loadDebounced(
          const Duration(milliseconds: 300),
          () async => q.length,
        );
      });
      expect(seen, ['a', 'ap', 'app']);
      await time.seconds(1);
      expect(results, isAsyncData(3));
      results.dispose();
    });
  });

  group('async matchers', () {
    test('match a store or its state', () {
      final cell = AsyncCell<int>.data(3);
      expect(cell, isAsyncData());
      expect(cell.state, isAsyncData(3));
      expect(cell, isAsyncData(greaterThan(2)));
      expect(cell, isNot(isAsyncLoading));
      expect(cell, isNot(isAsyncError()));
      expect(cell, isNot(isAsyncData(4)));
      cell.dispose();
    });

    test('error and loading', () async {
      final cell = AsyncCell<int>.data(0);
      final f = cell.load(() async => throw StateError('boom'));
      expect(cell, isAsyncLoading);
      await f;
      expect(cell, isAsyncError());
      expect(cell, isAsyncError(isA<StateError>()));
      expect(cell, isNot(isAsyncError(isA<ArgumentError>())));
      cell.dispose();
    });

    test('failure text says what the state was', () {
      final cell = AsyncCell<int>.data(3);
      try {
        expect(cell, isAsyncError());
        fail('should not match');
      } on TestFailure catch (e) {
        expect(e.message, allOf(contains('AsyncError'), contains('AsyncData')));
      }
      cell.dispose();
    });
  });

  group('tester steps', () {
    testWidgets('typeText, tapText, expectText(s)', (tester) async {
      await tester.pumpWidget(const Box());
      tester.expectTexts(['Typed: ', 'Items: 0']);
      await tester.typeText('hi');
      tester.expectText('Typed: hi');
      await tester.tapText('Add');
      tester.expectTexts(['Typed: hi', 'Items: 1']);
    });

    testWidgets('expectText fails when the text is absent', (tester) async {
      await tester.pumpWidget(const Box());
      expect(() => tester.expectText('Nope'), throwsA(isA<TestFailure>()));
    });
  });
}
