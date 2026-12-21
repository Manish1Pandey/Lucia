import 'dart:async';

/// A request body that reports upload progress (FR-51).
///
/// Read like any stream, it reports the bytes as they are read. On dart:io
/// that follows the socket, because `HttpClientRequest.addStream` waits for
/// the socket before it asks for more. A transport that can see what really
/// went out (the browser one, through `XMLHttpRequest.upload.onprogress`)
/// reads [source] instead and calls [report].
///
/// Internal to `lucia_net`: not exported.
final class ProgressBody extends Stream<List<int>> {
  /// Wraps [source], [total] bytes long; [onSend] hears the progress.
  ProgressBody(this.source, this.total, this._onSend);

  /// The body, without progress counting.
  final Stream<List<int>> source;

  /// The body length in bytes.
  final int total;

  final void Function(int sent, int? total) _onSend;
  int _reported = -1;

  /// Reports that [sent] bytes went out. Values that do not move forward are
  /// dropped, and [sent] is capped at [total].
  void report(int sent) {
    final value = sent > total ? total : sent;
    if (value <= _reported) return;
    _reported = value;
    _onSend(value, total);
  }

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    var sent = 0;
    return source
        .map((chunk) {
          sent += chunk.length;
          if (sent > _reported) _reported = sent;
          _onSend(sent, total);
          return chunk;
        })
        .listen(
          onData,
          onError: onError,
          onDone: onDone,
          cancelOnError: cancelOnError,
        );
  }
}
