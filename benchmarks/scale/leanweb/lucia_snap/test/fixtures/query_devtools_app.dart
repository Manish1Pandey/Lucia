// A tiny app for fr33_query_devtools_test.dart: makes CachedQuery and
// SyncQueue objects only when told to (so the test can see that nothing is
// registered before), then waits, with the VM service on, until stdin
// closes. Commands (space separated, one line at a time):
//
// make          the `user` query (stale after 30 s)
// watch-<k>     follows user[k] with a listener (fetches it)
// get-<k>       reads user[k] without following it (fetches it)
// fail-<k>      fetches of key k throw from now on
// queue         the outbox (offline; `bad` jobs fail at once)
// add-ok add-bad  adds a job
// online        the outbox goes online
// print         prints `STATE <key>:<status> ...` once fetches settled
// With any argument: the release build check (uses each feature, exits).
import 'dart:async';
import 'dart:io';

import 'package:lucia/lucia.dart';

Future<void> main(List<String> args) async {
  if (args.isNotEmpty) {
    // Release build check: use every feature once, then exit.
    final query = CachedQuery<int, String>((id) => 'user $id', label: 'user');
    final cell = query[1]..addListener(() {});
    await cell.future;
    await query.invalidate();
    final outbox = SyncQueue(
      storage: MemoryStorage(),
      handlers: {'ok': (_) {}},
    );
    await outbox.add('ok', 1);
    await outbox.flush();
    stdout.writeln('done ${cell.peek.data} ${outbox.peek.length}');
    exit(0);
  }

  CachedQuery<int, String>? user;
  final failing = <int>{};
  final online = Cell(false, label: 'online');
  SyncQueue? outbox;
  stdout.writeln('READY');
  await for (final line in stdin.transform(const SystemEncoding().decoder)) {
    for (final command in line.trim().split(RegExp(r'\s+'))) {
      final dash = command.indexOf('-');
      final verb = dash < 0 ? command : command.substring(0, dash);
      final key = dash < 0 ? null : int.tryParse(command.substring(dash + 1));
      switch (verb) {
        case 'make':
          user = CachedQuery<int, String>(
            (id) async {
              await Future<void>.delayed(const Duration(milliseconds: 20));
              if (failing.contains(id)) throw StateError('user $id is gone');
              return 'user $id';
            },
            staleAfter: const Duration(seconds: 30),
            label: 'user',
          );
        case 'watch':
          user![key!].addListener(() {});
        case 'get':
          user![key!];
        case 'fail':
          failing.add(key!);
        case 'queue':
          outbox = SyncQueue(
            storage: MemoryStorage(),
            handlers: {
              'ok': (_) {},
              'bad': (_) => throw StateError('server said no'),
            },
            online: online,
            maxAttempts: 1,
            label: 'outbox',
          );
        case 'add':
          if (command == 'add-ok') unawaited(outbox!.add('ok', {'n': 1}));
          if (command == 'add-bad') unawaited(outbox!.add('bad', 'x'));
        case 'online':
          online.set(true);
        case 'print':
          // Let running fetches (20 ms) and sends finish.
          await Future<void>.delayed(const Duration(milliseconds: 150));
          final query = user;
          final cells = query == null
              ? const <String>[]
              : [
                  for (final k in query.keys)
                    '$k:${query.cached(k)!.peek.runtimeType}',
                ];
          stdout.writeln('STATE ${cells.join(' ')}');
      }
    }
  }
}
