// Restore and RestoreStores inside routed screens get their data back after
// the app is killed: each navigator has a restoration scope and each page a
// restoration id, unique in its navigator (the same screen twice keeps two).
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

final class Draft extends Store<String> with Restore<String> {
  Draft() : super('');
  @override
  String get restoreKey => 'draft';
  @override
  Object? toRestorable(String state) => state;
  @override
  String fromRestorable(Object? data) => data! as String;
}

/// A screen with its own Draft, saved under [id]; a tap types into it.
Widget draftPage(String id) => Scope(
  create: [Draft.new],
  child: Builder(
    builder: (context) => RestoreStores(
      restorationId: id,
      stores: (c) => [c.of<Draft>()],
      child: Builder(
        builder: (context) {
          final draft = context.of<Draft>();
          return Watch(
            (_) => GestureDetector(
              onTap: () => draft.set('${draft.state}+'),
              child: Text('$id=${draft.state}', key: ValueKey(id)),
            ),
          );
        },
      ),
    ),
  ),
);

String shown(WidgetTester tester, String id) =>
    tester.widget<Text>(find.byKey(ValueKey(id)).last).data!;

void main() {
  final top = Screen('/top', () => draftPage('top'));
  final item = Screen1<int>('/item/:n', (n) => draftPage('item$n'));

  Future<Nav> show(WidgetTester tester) async {
    final nav = Nav(
      initial: '/a',
      screens: [
        Tabs(
          tabs: [
            Screen('/a', () => draftPage('a')),
            Screen('/b', () => draftPage('b')),
          ],
          builder: (context, tabs) => tabs.view,
        ),
        top,
        item,
      ],
    );
    addTearDown(nav.dispose);
    await tester.pumpWidget(
      WidgetsApp.router(
        color: const Color(0xFF000000),
        routerConfig: nav,
        restorationScopeId: 'app',
      ),
    );
    return nav;
  }

  testWidgets('in a tab and in a root screen', (tester) async {
    final nav = await show(tester);
    await tester.tap(find.byKey(const ValueKey('a')));
    await tester.pump();
    unawaited(nav.push(top));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('top')));
    await tester.tap(find.byKey(const ValueKey('top')));
    await tester.pump();
    await tester.restartAndRestore();
    expect(shown(tester, 'top'), 'top=++');
    unawaited(nav.back());
    await tester.pumpAndSettle();
    expect(shown(tester, 'a'), 'a=+');
  });

  testWidgets('the same location twice keeps two drafts', (tester) async {
    final nav = await show(tester);
    unawaited(nav.push(item(1)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('item1')));
    unawaited(nav.push(item(1)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('item1')).last);
    await tester.tap(find.byKey(const ValueKey('item1')).last);
    await tester.pump();
    await tester.restartAndRestore();
    expect(shown(tester, 'item1'), 'item1=++');
    unawaited(nav.back());
    await tester.pumpAndSettle();
    expect(shown(tester, 'item1'), 'item1=+');
  });

  // A leaving page keeps its restoration scope until it is gone (no
  // rebuild in the pop frame), but its data leaves the app's data at once.
  testWidgets('a page that left keeps no data, even mid-animation', (
    tester,
  ) async {
    final nav = await show(tester);
    unawaited(nav.push(top));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('top')));
    await tester.pump();
    expect(shown(tester, 'top'), 'top=+');
    unawaited(nav.back());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Still animating out: it can still type, into nothing that is kept.
    await tester.tap(find.byKey(const ValueKey('top')), warnIfMissed: false);
    await tester.pump();
    await tester.restartAndRestore();
    expect(find.byKey(const ValueKey('top')), findsNothing);
    unawaited(nav.push(top));
    await tester.pumpAndSettle();
    expect(shown(tester, 'top'), 'top=');
  });

  testWidgets('the same page opened again while it leaves starts fresh', (
    tester,
  ) async {
    final nav = await show(tester);
    unawaited(nav.push(item(1)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('item1')));
    await tester.pump();
    unawaited(nav.back());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Same location, so the same restoration id as the leaving page.
    unawaited(nav.push(item(1)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(shown(tester, 'item1'), 'item1=');
    await tester.tap(find.byKey(const ValueKey('item1')));
    await tester.tap(find.byKey(const ValueKey('item1')));
    await tester.pump();
    await tester.restartAndRestore();
    expect(shown(tester, 'item1'), 'item1=++');
  });
}
