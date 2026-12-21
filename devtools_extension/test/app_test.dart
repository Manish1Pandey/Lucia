import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/app.dart';
import 'package:lucia_devtools_extension/src/ui/theme.dart';

import 'host_test.dart' show FakeWindow;
import 'support/fake_vm.dart';

void main() {
  testWidgets('FR-33 end to end: DevTools handshake, connect, stores, time travel, theme',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    final window = FakeWindow();
    var position = -1;
    final vm = FakeVm(isolates: {'isolates/1': ['ext.lucia.log', 'ext.lucia.jumpTo']})
      ..heapStores = (() => {
            'stores': [
              {'id': 1, 'type': 'CounterStore', 'state': position < 0 ? 2 : position + 1},
              {'id': 2, 'type': 'Cell<int>', 'label': 'count', 'state': 5},
            ],
          })
      ..onExtension = (method, params) {
        if (method == 'ext.lucia.jumpTo') position = int.parse(params['index']! as String);
        return switch (method) {
          _ => {
            'enabled': true,
            'traveling': position >= 0,
            'position': position < 0 ? null : position,
            'entries': [
              for (var i = 0; i < 2; i++)
                {
                  'seq': i,
                  'storeId': 1,
                  'store': 'CounterStore',
                  'method': 'increment',
                  'previous': i,
                  'next': i + 1,
                  'time': '2026-12-19T10:00:00.00$i',
                },
            ],
          },
        };
      };

    await tester.pumpWidget(LuciaExtensionApp(window: window, open: vm.open));
    await tester.pump();
    expect(window.posted.first.message['type'], 'vmServiceConnection');
    expect(find.text('Waiting for DevTools to connect to a running app.'), findsOneWidget);

    window.receive({'type': 'vmServiceConnection', 'data': {'uri': 'ws://127.0.0.1:8181/a=/ws'}});
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(find.text('CounterStore'), findsOneWidget);
    expect(find.text('count'), findsOneWidget); // the label, not Cell<int>
    expect(find.text('Stores (2)'), findsOneWidget);
    expect(find.text('Changes (2)'), findsOneWidget);
    expect(vm.heapCalls, containsAll(['getInstancesAsList@isolates/1', 'invoke@isolates/1']));

    await tester.tap(find.text('#0'));
    await tester.pumpAndSettle();
    expect(find.text('Viewing change #0: the app is paused'), findsOneWidget);
    expect(vm.calls, contains('ext.lucia.jumpTo@isolates/1'));

    ColoredBox surface() => tester.widget<ColoredBox>(
      find.byWidgetPredicate((w) => w is ColoredBox && (w.color == LuciaColors.dark.surface || w.color == LuciaColors.light.surface)).first,
    );
    expect(surface().color, LuciaColors.dark.surface);
    window.receive({'type': 'themeUpdate', 'data': {'theme': 'light'}});
    await tester.pumpAndSettle();
    expect(surface().color, LuciaColors.light.surface);

    window.receive({'type': 'ping'});
    expect(window.posted.last.message['type'], 'pong');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
