// CrashReporter.callback as a full vendor adapter: live breadcrumbs and
// user, no class.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');

void main() {
  setUp(() {
    Lucia.env = LuciaEnv.production;
    Lucia.resetServices();
  });
  tearDown(Lucia.resetServices);

  test('breadcrumb: turns live breadcrumbs on; each line, redacted', () {
    final live = <String>[];
    final reports = <CrashReport>[];
    final users = <String?>[];
    final crashes = CrashReporter.callback(
      reports.add,
      breadcrumb: live.add,
      user: users.add,
    );
    expect(crashes.liveBreadcrumbs, isTrue);
    Lucia.redact = (t) => t.replaceAll(_email, '<email>');
    Lucia.crashes = crashes;

    Lucia.logger.w('mail bob@example.com bounced');
    expect(live, hasLength(1));
    expect(live.single, contains('WARN'));
    expect(live.single, contains('mail <email> bounced'));
    expect(live.single, isNot(contains('bob@')));

    Lucia.recordError(StateError('x'), StackTrace.current, reason: 'boom');
    expect(reports.single.reason, 'boom');
    expect(reports.single.breadcrumbs.map((r) => r.message), [
      'mail <email> bounced',
      'boom',
    ]);

    crashes.user('u1');
    expect(users, ['u1']);
  });

  test('without breadcrumb: no live breadcrumbs, record still called', () {
    final reports = <CrashReport>[];
    final crashes = CrashReporter.callback(reports.add);
    expect(crashes.liveBreadcrumbs, isFalse);
    Lucia.crashes = crashes;
    Lucia.logger.w('kept lazily');
    Lucia.recordError(StateError('x'), StackTrace.current);
    expect(reports.single.breadcrumbs.first.message, 'kept lazily');
  });

  test('inside MultiCrashReporter only the live one gets lines', () {
    final live = <String>[];
    Lucia.crashes = MultiCrashReporter([
      CrashReporter.callback((_) {}),
      CrashReporter.callback((_) {}, breadcrumb: live.add),
    ]);
    Lucia.logger.e('one');
    expect(live, hasLength(1));
  });
}
