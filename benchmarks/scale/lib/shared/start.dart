// Starts either app with a fresh or kept storage folder and records the
// time from the call to the first rasterized frame.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../bloc_app/app.dart';
import '../lucia_app/app.dart';
import 'backend.dart';
import 'metrics.dart';

typedef AppBuilder = Future<Widget> Function(Backend backend, Directory storage);

const builders = <String, AppBuilder>{'lucia': buildLuciaApp, 'bloc': buildBlocApp};

Future<Backend> startApp(String name, {bool fresh = false}) async {
  Metrics.sinceStart
    ..reset()
    ..start();
  WidgetsFlutterBinding.ensureInitialized();
  final base = await getApplicationSupportDirectory();
  final storage = Directory('${base.path}/scale_$name');
  if (fresh && storage.existsSync()) storage.deleteSync(recursive: true);
  storage.createSync(recursive: true);
  final backend = Backend();
  runApp(await builders[name]!(backend, storage));
  WidgetsBinding.instance.waitUntilFirstFrameRasterized
      .then((_) => Metrics.firstFrame = Metrics.sinceStart.elapsed);
  return backend;
}
