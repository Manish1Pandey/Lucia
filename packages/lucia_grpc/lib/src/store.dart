import 'dart:async';

import 'package:lucia/lucia.dart';

/// A unary gRPC call as an async store (FR-GRPC-31): Lucia's
/// [AsyncDerived] under a gRPC name.
///
/// [request] builds the request from other stores and is tracked: when the
/// request it builds changes (`==`; protoc messages compare by value), the
/// call runs again and the call still in flight is cancelled
/// (`RST_STREAM`). Disposing the cell cancels it too. Earlier data stays
/// while the next answer loads; a failure becomes [AsyncError].
///
/// Pass a client method as the call: a `Future<Res> Function(Req)` tear-off.
///
/// ```dart
/// final reply = GrpcCell(
///   () => HelloRequest()..name = name.value,
///   greeter.sayHello,
/// );
/// // Watch((c) => Text(reply.value.data?.message ?? '...'))
/// ```
typedef GrpcCell<Req, Res> = AsyncDerived<Req, Res>;

/// A server-streaming gRPC call as an async store (FR-GRPC-32): it holds
/// the newest message.
///
/// [request] is tracked as in [GrpcCell]: when the request it builds
/// changes, the open stream is cancelled (`RST_STREAM`) and a new call
/// starts. Disposing the cell cancels the stream. Starts loading; each
/// message becomes [AsyncData]; a failure becomes [AsyncError] (earlier
/// data kept); a stream that ends keeps its last message. [reload] opens
/// the call again (a Retry button).
///
/// ```dart
/// final price = GrpcStreamCell(
///   () => Ticker()..symbol = symbol.value,
///   quotes.watch,
/// );
/// ```
final class GrpcStreamCell<Req, Res> extends AsyncStore<Res> {
  /// Opens [open] with the request [request] builds, again whenever that
  /// request changes; [label] names the cell in DevTools.
  GrpcStreamCell(
    Req Function() request,
    Stream<Res> Function(Req request) open, {
    super.label,
  }) : _request = request,
       _openFor = open {
    effect(_track);
  }

  final Req Function() _request;
  final Stream<Res> Function(Req request) _openFor;
  late Req _last;
  bool _hasRequest = false;

  void _track() {
    final Req value;
    try {
      value = _request();
    } catch (error, stackTrace) {
      _hasRequest = false;
      untracked(() {
        listenTo(Stream<Res>.error(error, stackTrace));
      });
      return;
    }
    if (_hasRequest && value == _last) return;
    _hasRequest = true;
    _last = value;
    untracked(() => _start(value));
  }

  void _start(Req request) {
    final Stream<Res> stream;
    try {
      stream = _openFor(request);
    } catch (error, stackTrace) {
      listenTo(Stream<Res>.error(error, stackTrace));
      return;
    }
    listenTo(stream);
  }

  /// Opens the call again for the current request, keeping the data
  /// meanwhile. Does nothing while [request] throws.
  Future<void> reload() {
    if (_hasRequest) _start(_last);
    return Future<void>.value();
  }
}
