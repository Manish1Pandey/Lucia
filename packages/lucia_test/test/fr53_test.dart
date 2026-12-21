import 'package:lucia/lucia.dart';
import 'package:lucia_test/lucia_test.dart';

class Cart extends Store<int> {
  Cart() : super(0);
  void add() {
    set(state + 1);
    track('added_to_cart', {'count': state});
  }

  void fail() => update((_) => throw StateError('stock'));
}

void main() {
  setUp(() => Lucia.logger = Logger(level: LogLevel.warn));
  tearDown(() {
    Lucia.analytics = null;
    Lucia.crashes = null;
  });

  test('FR-53 RecordingAnalytics records every call', () {
    final analytics = RecordingAnalytics();
    Lucia.analytics = analytics;
    Lucia.analyticsEnabled = true;
    Cart().add();
    Lucia.screen('Cart');
    analytics
      ..user('u1')
      ..reset();
    final (name, params) = analytics.events.single;
    expect(name, 'added_to_cart');
    expect(params, {'count': 1});
    expect(analytics.screens, ['Cart']);
    expect(analytics.users, ['u1']);
    expect(analytics.resets, 1);
  });

  test('FR-53 RecordingCrashes records errors, breadcrumbs, users', () {
    final crashes = RecordingCrashes();
    Lucia.crashes = crashes;
    final cart = Cart()..add();
    expect(cart.fail, throwsStateError);
    crashes.user('u1');
    final error = crashes.errors.single;
    expect(error.error, isA<StateError>());
    expect(error.fatal, isFalse);
    expect(error.context, {'store': 'Cart', 'method': 'fail'});
    expect(crashes.breadcrumbs, contains('Cart.add'));
    expect(crashes.users, ['u1']);
  });
}
