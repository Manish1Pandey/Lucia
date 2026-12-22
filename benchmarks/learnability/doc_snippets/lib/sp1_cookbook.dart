// docs.flutter.dev cookbook key-value + shared_preferences README legacy + async + withCache
import 'package:shared_preferences/shared_preferences.dart';
Future<void> a(int counter) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setInt('counter', counter);
  final c = prefs.getInt('counter') ?? 0;
  await prefs.remove('counter');
  SharedPreferences.setMockInitialValues(<String, Object>{'counter': 2});
  final asyncPrefs = SharedPreferencesAsync();
  await asyncPrefs.setBool('repeat', true);
  final bool? repeat = await asyncPrefs.getBool('repeat');
  final SharedPreferencesWithCache prefsWithCache = await SharedPreferencesWithCache.create(
    cacheOptions: const SharedPreferencesWithCacheOptions(
      allowList: <String>{'repeat', 'action'},
    ),
  );
  print([c, repeat, prefsWithCache]);
}
