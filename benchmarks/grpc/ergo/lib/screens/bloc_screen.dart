// The greeting screen with package:grpc (generated GreeterClient) +
// flutter_bloc 9. Same task as lucia_screen.dart.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grpc/grpc.dart';

import '../src/generated/helloworld.pbgrpc.dart';

sealed class Load {}

final class Loading extends Load {}

final class Failed extends Load {
  Failed(this.error);
  final Object error;
}

final class Loaded extends Load {
  Loaded(this.reply);
  final HelloReply reply;
}

class GreetingCubit extends Cubit<(Load, Load)> {
  GreetingCubit(this.api) : super((Loading(), Loading())) {
    rename('Ada');
  }
  final GreeterClient api;
  ResponseFuture<HelloReply>? _call;
  StreamSubscription<HelloReply>? _live;

  void rename(String name) {
    final request = HelloRequest()..name = name;
    _stop();
    emit((Loading(), Loading()));
    final call = _call = api.sayHello(request);
    call.then(
      (r) => emit((Loaded(r), state.$2)),
      onError: (Object e) {
        if (identical(call, _call)) emit((Failed(e), state.$2));
      },
    );
    _live = api
        .updates(request)
        .listen(
          (r) => emit((state.$1, Loaded(r))),
          onError: (Object e) => emit((state.$1, Failed(e))),
        );
  }

  void _stop() {
    _call?.cancel();
    _live?.cancel();
  }

  @override
  Future<void> close() {
    _stop();
    return super.close();
  }
}

Widget show(Load load) => switch (load) {
  Loading() => const CircularProgressIndicator(),
  Failed(:final error) => Text('$error'),
  Loaded(:final reply) => Text(reply.message),
};

Widget greetingScreen(GreeterClient api) => BlocProvider(
  create: (_) => GreetingCubit(api),
  child: BlocBuilder<GreetingCubit, (Load, Load)>(
    builder: (context, s) => Column(
      children: [
        TextField(onChanged: context.read<GreetingCubit>().rename),
        show(s.$1),
        show(s.$2),
      ],
    ),
  ),
);
