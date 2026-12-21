import 'package:flutter/widgets.dart';

import 'host/host.dart';
import 'panel.dart';
import 'service_connection.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';
import 'vm/vm_client.dart';

/// The extension app: speaks the DevTools host protocol, connects to the
/// app DevTools is connected to, follows DevTools' theme and shows the
/// panel.
class LuciaExtensionApp extends StatefulWidget {
  const LuciaExtensionApp({super.key, required this.window, required this.open});

  /// The browser window (or a stand-in outside the browser).
  final HostWindow window;

  /// Opens a transport to the VM service.
  final TransportFactory open;

  @override
  State<LuciaExtensionApp> createState() => _LuciaExtensionAppState();
}

class _LuciaExtensionAppState extends State<LuciaExtensionApp> {
  late final DevToolsHost _host = DevToolsHost(widget.window);
  late final ServiceConnection _connection = ServiceConnection(_host, widget.open);

  @override
  void initState() {
    super.initState();
    _host.start();
  }

  @override
  void dispose() {
    _connection.dispose();
    _host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: _host.dark,
        builder: (context, dark, _) {
          final colors = LuciaColors.forTheme(dark: dark, ideBackground: _host.ideBackground);
          return WidgetsApp(
            title: 'Lucia',
            color: colors.primary,
            debugShowCheckedModeBanner: false,
            builder: (context, _) => LuciaFrame(
              colors: colors,
              child: LuciaPanel(connection: _connection),
            ),
          );
        },
      );
}
