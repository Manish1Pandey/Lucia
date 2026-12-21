import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class Clock implements Disposable {
  Clock() {
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => seconds.value++);
  }
  final seconds = 0.cell;
  late final Timer _timer;

  @override
  void dispose() => _timer.cancel();
}

Widget clockView() => Scope.watch(Clock.new, (c) => Text('${c.seconds} s'));
