import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'config.dart';
import 'platform/device.dart';
import 'telemetry.dart';

Future<void> main() async => runApp((await start()).widget());

/// Logging, analytics, crash reporting and storage, then the app.
Future<App> start() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();

  App? app;
  final telemetry = Telemetry(apiBase, token: () => app?.session.token);
  final production = Lucia.env == LuciaEnv.production;
  Lucia.logger = Logger(
    level: production ? LogLevel.info : LogLevel.debug,
    sinks: [if (!production) ConsoleSink(colors: true), telemetry.logSink()],
  );
  // Events go to Flowboard's own server, so they are on in development too.
  Lucia.analytics = ServerAnalytics(telemetry);
  Lucia.analyticsEnabled = true;
  Lucia.crashes = ServerCrashes(telemetry);
  catchErrors();
  await setUpDevice();

  final created = App();
  app = created;
  return created;
}
