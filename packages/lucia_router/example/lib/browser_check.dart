// Used by tool/browser_check.mjs to check FR-57 in a real browser: the
// script calls window.luciaNav(op, location) and reads the stack from the
// page title. Build: flutter build web -t lib/browser_check.dart
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:material_ui/material_ui.dart';

final home = Screen('/', () => const Text('home'));
final a = Screen('/a', () => const Text('a'), children: [aa]);
final aa = Screen1<int>('items/:n', (n) => Text('item $n'));
final b = Screen('/b', () => const Text('b'));
final c = Screen('/c', () => const Text('c'));
final nav = Nav(screens: [home, a, b, c]);

void main() {
  usePathUrlStrategy();
  globalContext['luciaNav'] = ((String op, String to) {
    final dest = switch (to) {
      '/a' => a as Destination,
      '/b' => b,
      '/c' => c,
      _ => home,
    };
    switch (op) {
      case 'push':
        nav.push<Object?>(dest);
      case 'replace':
        nav.replace<Object?>(dest);
      case 'back':
        nav.back();
      default:
        nav.goUrl(to);
    }
  }).toJS;
  runApp(
    MaterialApp.router(
      routerConfig: nav,
      // The title shows the whole stack for the script.
      builder: (context, child) => Watch(
        (_) => Title(title: _title(), color: Colors.blue, child: child!),
      ),
    ),
  );
}

String _title() {
  nav.current.state; // follow changes
  return 'stack ${nav.stack.join(' | ')}';
}
