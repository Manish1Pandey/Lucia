// The production start-up plus a read-only window.flowboard hook, for
// tool/web_check.mjs (deep links, back, forward and refresh in Chrome).
//   flutter build web -t integration_test/web_check.dart --dart-define=FLOWBOARD_API=...
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flowboard/app.dart';
import 'package:flowboard/main.dart';
import 'package:material_ui/material_ui.dart';

late App app;

void main() async {
  app = await start();
  final hook = JSObject();
  hook['state'] = (() => {
    'path': app.nav.current.state.toString(),
    'signedIn': app.session.state != null,
    'tasks': app.board.tasks.length,
    'online': app.connection.online.value,
  }.jsify()).toJS;
  hook['signUp'] = ((JSString email) => app.session.signUp('Web', email.toDart, 'password1').toJS).toJS;
  hook['create'] = ((JSString title) => app.board.create(title.toDart, '').then((t) => t.id.toJS).toJS).toJS;
  hook['go'] = ((JSString url) => app.nav.goUrl(url.toDart)).toJS;
  globalContext['flowboard'] = hook;
  runApp(app.widget());
}
