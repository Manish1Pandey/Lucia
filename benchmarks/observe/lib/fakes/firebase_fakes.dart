// ignore_for_file: invalid_use_of_visible_for_testing_member
// Fakes for the Firebase platform layer: the real FirebaseCrashlytics /
// FirebaseAnalytics classes run, only the native calls are recorded.
// Nothing is sent anywhere.
import 'package:firebase_analytics_platform_interface/firebase_analytics_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:firebase_crashlytics_platform_interface/firebase_crashlytics_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// What reached the "native" Crashlytics SDK.
abstract final class CrashlyticsCalls {
  static final logs = <String>[];
  static final errors =
      <({String exception, String? reason, bool fatal, List<String> logs})>[];
  static void clear() {
    logs.clear();
    errors.clear();
  }
}

class FakeCrashlytics extends FirebaseCrashlyticsPlatform
    with MockPlatformInterfaceMixin {
  FakeCrashlytics() : super(appInstance: Firebase.app());

  @override
  FirebaseCrashlyticsPlatform setInitialValues({
    required bool isCrashlyticsCollectionEnabled,
  }) => this;

  @override
  bool get isCrashlyticsCollectionEnabled => true;

  @override
  Future<void> recordError({
    required String exception,
    required String information,
    required String? reason,
    bool fatal = false,
    String? buildId,
    List<String> loadingUnits = const [],
    List<Map<String, String>>? stackTraceElements,
  }) async => CrashlyticsCalls.errors.add((
    exception: exception,
    reason: reason,
    fatal: fatal,
    logs: List.of(CrashlyticsCalls.logs), // the SDK attaches its log (64 KB)
  ));

  @override
  Future<void> log(String message) async => CrashlyticsCalls.logs.add(message);

  @override
  Future<void> setCustomKey(String key, String value) async {}
}

class FakeAnalytics extends FirebaseAnalyticsPlatform
    with MockPlatformInterfaceMixin {
  FakeAnalytics() : super();
  static final events = <String>[];

  @override
  FirebaseAnalyticsPlatform delegateFor({
    FirebaseApp? app,
    Map<String, dynamic>? webOptions,
  }) => this;

  @override
  Future<void> logEvent({
    required String name,
    Map<String, Object?>? parameters,
    AnalyticsCallOptions? callOptions,
  }) async => events.add('$name ${parameters ?? {}}');
}

class _Host extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async => [
    CoreInitializeResponse(
      name: defaultFirebaseAppName,
      options: CoreFirebaseOptions(
        apiKey: '1',
        projectId: '1',
        appId: '1',
        messagingSenderId: '1',
      ),
      pluginConstants: const {
        'plugins.flutter.io/firebase_crashlytics': {
          'isCrashlyticsCollectionEnabled': true,
        },
      },
    ),
  ];
}

bool _ready = false;

Future<void> setUpFirebaseFakes() async {
  if (_ready) return;
  _ready = true;
  TestFirebaseCoreHostApi.setUp(_Host());
  await Firebase.initializeApp();
  FirebaseCrashlyticsPlatform.instance = FakeCrashlytics();
  FirebaseAnalyticsPlatform.instance = FakeAnalytics();
}
