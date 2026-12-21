// BLoC app code shared by the BLoC stacks (not counted as setup).
import 'dart:async';

import 'package:bloc/bloc.dart';

import '../common.dart';

sealed class CartEvent implements Named {}

final class Add extends CartEvent {
  Add(this.item);
  final String item;
  @override
  String get name => 'add';
}

final class Clear extends CartEvent {
  @override
  String get name => 'clear';
}

final class Checkout extends CartEvent {
  @override
  String get name => 'checkout';
}

/// Not a state change: completes when every earlier event was handled.
final class Drain extends CartEvent {
  final done = Completer<void>();
  @override
  String get name => 'drain';
}

class CartStore extends Bloc<CartEvent, List<String>> {
  CartStore() : super(const []) {
    on<Add>((e, emit) => emit([...state, e.item]));
    on<Clear>((e, emit) => emit(const []));
    on<Checkout>((e, emit) => emit(const []));
    on<Drain>((e, emit) => e.done.complete());
  }

  Future<void> drain() {
    final d = Drain();
    add(d);
    return d.done.future;
  }

  /// In chunks of 100, so the event queue does not pile up.
  Future<void> benchRun(int n) async {
    for (var done = 0; done < n; done += 100) {
      for (var i = done; i < n && i < done + 100; i++) {
        add(Add('x'));
        add(Clear());
      }
      await drain();
    }
  }
}

/// Analytics params for named actions (app knowledge, shared by stacks).
Map<String, Object?>? analyticsFor(String action, Object? before) =>
    action == 'checkout' ? {'items': (before as List).length} : null;
