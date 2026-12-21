// The greeting screen with package:grpc (generated GreeterClient) +
// flutter_riverpod 3. Same task as lucia_screen.dart.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../src/generated/helloworld.pbgrpc.dart';

// Overridden in the app's ProviderScope with the real client.
final greeterProvider = Provider<GreeterClient>(
  (ref) => throw UnimplementedError(),
);

class NameNotifier extends Notifier<String> {
  @override
  String build() => 'Ada';
  void rename(String name) => state = name;
}

final nameProvider = NotifierProvider<NameNotifier, String>(NameNotifier.new);

final replyProvider = FutureProvider.autoDispose<HelloReply>((ref) {
  final call = ref
      .watch(greeterProvider)
      .sayHello(HelloRequest()..name = ref.watch(nameProvider));
  ref.onDispose(call.cancel); // else the call keeps running on the wire
  return call;
});

final liveProvider = StreamProvider.autoDispose<HelloReply>(
  (ref) => ref
      .watch(greeterProvider)
      .updates(HelloRequest()..name = ref.watch(nameProvider)),
);

class GreetingScreen extends ConsumerWidget {
  const GreetingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    children: [
      TextField(onChanged: ref.read(nameProvider.notifier).rename),
      ref
          .watch(replyProvider)
          .when(
            loading: CircularProgressIndicator.new,
            error: (e, _) => Text('$e'),
            data: (r) => Text(r.message),
          ),
      ref
          .watch(liveProvider)
          .when(
            loading: CircularProgressIndicator.new,
            error: (e, _) => Text('$e'),
            data: (r) => Text(r.message),
          ),
    ],
  );
}
