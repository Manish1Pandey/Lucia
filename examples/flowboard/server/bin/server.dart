import 'dart:async';
import 'dart:io';

import 'package:flowboard_server/flowboard_server.dart';

/// dart run bin/server.dart [--port 8080] [--db flowboard.db] [--host 127.0.0.1]
Future<void> main(List<String> args) async {
  String? option(String name) {
    final i = args.indexOf('--$name');
    return i == -1 || i + 1 >= args.length ? null : args[i + 1];
  }

  final db = Db.open(option('db') ?? 'flowboard.db');
  final server = await serve(
    db,
    address: option('host') ?? '127.0.0.1',
    port: int.parse(option('port') ?? '8080'),
  );
  stdout.writeln(
    'Flowboard API on http://${server.address.host}:${server.port}',
  );
  unawaited(
    ProcessSignal.sigint.watch().first.then((_) async {
      await server.close(force: true);
      db.close();
      exit(0);
    }),
  );
}
