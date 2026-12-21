// ignore_for_file: avoid_print
// Run by v11_default_storage_test.dart as a plain program (not a test),
// so Lucia opens its app default storage: a FileStorage in the app folder.
import 'package:lucia/lucia.dart';

class Settings extends Store<int> with Persist<int> {
  Settings() : super(0);
  void set7() => set(7);
  @override
  String get persistKey => 'settings';
  @override
  Object? toJson(int state) => state;
  @override
  int fromJson(Object? json) => json! as int;
}

Future<void> main(List<String> args) async {
  final count = PersistedCell('count', 0);
  switch (args.single) {
    case 'write':
      count.value = 7;
      Settings().set7();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      print('wrote ${count.value} ${Lucia.storage.runtimeType}');
    case 'read':
      print('read ${count.value} ${Settings().state}');
    case 'broken':
      // The app folder cannot be made (see the test): the state reads as
      // the initial value and the error is recorded once.
      final reports = <CrashReport>[];
      Lucia.crashes = CrashReporter.callback(reports.add);
      final first = Settings().state;
      count.value = 3;
      print(
        'broken $first ${count.value} ${Lucia.storage.runtimeType} '
        '${reports.length} ${reports.single.error.runtimeType}',
      );
    case 'late-set':
      count.value;
      try {
        Lucia.storage = MemoryStorage();
        print('no error');
      } on StateError {
        print('StateError');
      }
  }
}
