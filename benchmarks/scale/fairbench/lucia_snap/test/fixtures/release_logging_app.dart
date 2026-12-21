// ignore_for_file: avoid_print
// Run by release_logging_test.dart as an AOT (release) executable: shows
// what a release build logs and reports in each setup.
import 'package:lucia/lucia.dart';

class Cart extends Store<int> {
  Cart() : super(0);
  void add() => action('add', () => set(state + 1));
  void fail() => action('fail', () => throw StateError('boom'));
}

class Printer extends LuciaObserver {
  @override
  void onTransition(Transition<Object?> transition) =>
      print('observer ${transition.method}');
}

void main(List<String> args) {
  switch (args.single) {
    case 'plain':
      break;
    case 'crashes':
      Lucia.crashes = CrashReporter.callback(
        (report) => print('crash ${report.reason}'),
      );
    case 'crumbs':
      // Each report carries the error lines before it as breadcrumbs.
      Lucia.crashes = CrashReporter.callback(
        (report) => print(
          'crumbs ${[for (final r in report.breadcrumbs)
            if (r.message.contains('failed')) r.message]}',
        ),
      );
      try {
        Cart().fail();
      } on StateError {
        // reported
      }
    case 'staging':
      Lucia.env = LuciaEnv.staging;
    case 'logger':
      Lucia.logger.sinks.add(
        LogSink.callback((r) => print('sink ${r.message}')),
      );
    case 'observer':
      Lucia.observer = Printer();
  }
  final cart = Cart()..add();
  try {
    cart.fail();
  } on StateError {
    print('caught');
  }
  print('state ${cart.state}');
}
