// Saves a counter in the app's data folder and shows where the folders are.
// Run on a device or desktop from a Flutter app that depends on lucia_paths:
// `flutter run -d macos -t example/main.dart`.
import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_paths/lucia_paths.dart';

/// A counter that is saved to lucia_state.json and restored on the next start.
class Visits extends Store<int> with Persist<int> {
  Visits() : super(0);

  void bump() => set(state + 1);

  @override
  String get persistKey => 'visits';

  @override
  Object? toJson(int state) => state;

  @override
  int fromJson(Object? json) => json! as int;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Lucia.storage = await fileStorageInAppData();
  final dataDir = await appDataDirectory();
  final cacheDir = await cacheDirectory();
  final visits = Visits()..bump();

  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('Data: ${dataDir.path}'),
          Text('Cache: ${cacheDir.path}'),
          Text('Opened ${visits.state} times'),
        ],
      ),
    ),
  );
}
