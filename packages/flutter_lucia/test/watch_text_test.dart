// WatchText: an opt-in Text that follows stores without rebuilding.
import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/src/core.dart' show debugListenerCount;

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

RenderParagraph _paragraph(WidgetTester tester) =>
    tester.renderObject<RenderParagraph>(find.byType(RichText));

String _shown(WidgetTester tester) => _paragraph(tester).text.toPlainText();

void main() {
  testWidgets('shows the string and follows changes without a rebuild', (
    tester,
  ) async {
    final count = Cell(0);
    var parentBuilds = 0;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (_) {
            parentBuilds++;
            return WatchText(() => 'Count: ${count.state}');
          },
        ),
      ),
    );
    expect(_shown(tester), 'Count: 0');
    final paragraph = _paragraph(tester);
    final inner = tester.element(find.byType(RichText));
    final innerWidget = inner.widget;

    count.set(1);
    expect(paragraph.debugNeedsLayout, isTrue); // patched at once
    await tester.pump();
    expect(_shown(tester), 'Count: 1');
    expect(_paragraph(tester), same(paragraph));
    expect(parentBuilds, 1);
    // No element was rebuilt: the RichText widget is still the first one.
    expect(tester.element(find.byType(RichText)).widget, same(innerWidget));

    for (var i = 2; i <= 5; i++) {
      count.set(i);
    }
    await tester.pump();
    expect(_shown(tester), 'Count: 5');
    count.set(5); // same value: nothing to do
    expect(paragraph.debugNeedsLayout, isFalse);
  });

  testWidgets('a list cell length (row 18 shape)', (tester) async {
    final cart = ListCell<int>();
    await tester.pumpWidget(_app(WatchText(() => '${cart.length} items')));
    cart.add(1);
    cart.add(2);
    await tester.pump();
    expect(_shown(tester), '2 items');
    cart.removeLast();
    await tester.pump();
    expect(_shown(tester), '1 items');
    cart.clear();
    await tester.pump();
    expect(_shown(tester), '0 items');
    cart.insert(0, 7);
    await tester.pump();
    expect(_shown(tester), '1 items');
  });

  testWidgets('dispose unsubscribes', (tester) async {
    final count = Cell(0);
    await tester.pumpWidget(_app(WatchText(() => '${count.state}')));
    expect(debugListenerCount(count), 1);
    count.set(1); // re-tracked on change: still one subscription
    await tester.pump();
    expect(debugListenerCount(count), 1);
    await tester.pumpWidget(_app(const SizedBox()));
    expect(debugListenerCount(count), 0);
    count.set(2); // no error after unmount
    await tester.pump();
  });

  testWidgets('follows the stores the current function reads', (tester) async {
    final a = Cell('a');
    final b = Cell('b');
    final useA = Cell(true);
    await tester.pumpWidget(
      _app(WatchText(() => useA.state ? a.state : b.state)),
    );
    expect(_shown(tester), 'a');
    useA.set(false);
    await tester.pump();
    expect(_shown(tester), 'b');
    expect(debugListenerCount(a), 0);
    b.set('b2');
    await tester.pump();
    expect(_shown(tester), 'b2');
  });

  testWidgets('a parent rebuild with a new function switches stores', (
    tester,
  ) async {
    final a = Cell(1);
    final b = Cell(10);
    await tester.pumpWidget(_app(WatchText(() => '${a.state}')));
    a.set(2);
    await tester.pumpWidget(_app(WatchText(() => '${b.state}')));
    expect(_shown(tester), '10');
    expect(debugListenerCount(a), 0);
    expect(debugListenerCount(b), 1);
    b.set(11);
    await tester.pump();
    expect(_shown(tester), '11');
  });

  testWidgets('semantics label follows the string', (tester) async {
    final handle = tester.ensureSemantics();
    final count = Cell(0);
    await tester.pumpWidget(_app(WatchText(() => 'Total ${count.state}')));
    expect(find.bySemanticsLabel('Total 0'), findsOneWidget);
    count.set(3);
    await tester.pump();
    expect(find.bySemanticsLabel('Total 3'), findsOneWidget);
    expect(find.bySemanticsLabel('Total 0'), findsNothing);
    handle.dispose();
  });

  testWidgets('a fixed semanticsLabel is kept', (tester) async {
    final handle = tester.ensureSemantics();
    final count = Cell(0);
    await tester.pumpWidget(
      _app(WatchText(() => '${count.state}', semanticsLabel: 'Counter')),
    );
    count.set(4);
    await tester.pump();
    expect(_shown(tester), '4');
    expect(find.bySemanticsLabel('Counter'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('inherited style, bold text and text scaling stay', (
    tester,
  ) async {
    final count = Cell(0);
    final settings = Cell(
      const MediaQueryData(textScaler: TextScaler.linear(2), boldText: true),
    );
    final style = Cell(const TextStyle(fontSize: 20, color: Color(0xFF00FF00)));
    await tester.pumpWidget(
      _app(
        Watch(
          (_) => MediaQuery(
            data: settings.state,
            child: DefaultTextStyle(
              style: style.state,
              child: WatchText(
                () => '${count.state}',
                style: const TextStyle(letterSpacing: 1),
              ),
            ),
          ),
        ),
      ),
    );
    count.set(1);
    await tester.pump();
    var p = _paragraph(tester);
    expect(_shown(tester), '1');
    expect(p.textScaler, const TextScaler.linear(2));
    expect(p.text.style!.fontSize, 20);
    expect(p.text.style!.letterSpacing, 1);
    expect(p.text.style!.fontWeight, FontWeight.bold);

    // Only the inherited settings change: the inner Text rebuilds alone and
    // must show the current string, not the one from its last build.
    count.set(2);
    await tester.pump();
    style.set(const TextStyle(fontSize: 30));
    settings.set(const MediaQueryData(textScaler: TextScaler.linear(3)));
    await tester.pump();
    p = _paragraph(tester);
    expect(_shown(tester), '2');
    expect(p.text.style!.fontSize, 30);
    expect(p.textScaler, const TextScaler.linear(3));
    count.set(3);
    await tester.pump();
    expect(_shown(tester), '3');
  });

  testWidgets('a Directionality change keeps the current string', (
    tester,
  ) async {
    final count = Cell(0);
    final dir = Cell(TextDirection.ltr);
    await tester.pumpWidget(
      Watch(
        (_) => Directionality(
          textDirection: dir.state,
          child: WatchText(() => '${count.state}'),
        ),
      ),
    );
    count.set(1);
    await tester.pump();
    dir.set(TextDirection.rtl);
    await tester.pump();
    expect(_shown(tester), '1');
    expect(_paragraph(tester).textDirection, TextDirection.rtl);
  });

  testWidgets('MediaQuery spacing overrides: falls back to a rebuild', (
    tester,
  ) async {
    final count = Cell(0);
    await tester.pumpWidget(
      _app(
        MediaQuery(
          data: const MediaQueryData(letterSpacingOverride: 2),
          child: WatchText(() => '${count.state}'),
        ),
      ),
    );
    count.set(1);
    await tester.pump();
    expect(_shown(tester), '1');
    expect(_paragraph(tester).text.style?.letterSpacing, 2);
  });

  testWidgets('hot reload rebuilds with the current string', (tester) async {
    final count = Cell(0);
    await tester.pumpWidget(_app(WatchText(() => '${count.state}')));
    count.set(1);
    await tester.pump();
    unawaited(tester.binding.reassembleApplication());
    await tester.pump();
    expect(_shown(tester), '1');
    count.set(2);
    await tester.pump();
    expect(_shown(tester), '2');
    expect(debugListenerCount(count), 1);
  });

  testWidgets('inside a selectable region (what SelectionArea builds)', (
    tester,
  ) async {
    final count = Cell(0);
    await tester.pumpWidget(
      _app(
        MediaQuery(
          data: const MediaQueryData(),
          child: Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (_) => SelectableRegion(
                  selectionControls: emptyTextSelectionControls,
                  child: WatchText(() => '${count.state}'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    count.set(12);
    await tester.pump();
    expect(_shown(tester), '12');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a change during a frame callback shows in that frame', (
    tester,
  ) async {
    final count = Cell(0);
    await tester.pumpWidget(_app(WatchText(() => '${count.state}')));
    SchedulerBinding.instance.scheduleFrameCallback((_) => count.set(5));
    await tester.pump();
    expect(_shown(tester), '5');
    // A change while widgets build is applied after that frame.
    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      if (count.peek == 5) count.set(6);
    });
    tester.binding.scheduleFrame();
    await tester.pump();
    // Set after the frame (post-frame callback): laid out in the next one.
    expect(_paragraph(tester).debugNeedsLayout, isTrue);
    await tester.pump();
    expect(_shown(tester), '6');
  });
}
