// lucia_prime re-exports the separate Lucia packages: one import reaches
// all of them, with no name clashes.
import 'package:flutter/widgets.dart';
import 'package:lucia_prime/annotations.dart' as lucia;
import 'package:lucia_prime/io.dart';
import 'package:lucia_prime/lucia_prime.dart';
import 'package:lucia_prime/testing.dart';

void main() {
  testWidgets('stores and widgets from one import', (tester) async {
    final count = Cell(1);
    final doubled = Derived(() => count.state * 2);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Watch((context) => Text('${doubled.state}')),
      ),
    );
    expect(find.text('2'), findsOneWidget);
    count.set(4);
    await tester.pump();
    expect(find.text('8'), findsOneWidget);
  });

  test('router, network, gRPC, folders and test helpers are reachable', () {
    expect(Nav, isNotNull);
    expect(MemoryNetCache.new, isNotNull);
    expect(httpTransportWith, isNotNull);
    expect(GrpcChannel, isNotNull);
    expect(Http2Channel, isNotNull);
    expect(appDataDirectory, isNotNull);
    expect(runStoreTest, isNotNull);
    expect(FakeTransport.new, isNotNull);
    expect(FakeRequest, isNotNull);
    expect(lucia.protected, isNotNull);
  });
}
