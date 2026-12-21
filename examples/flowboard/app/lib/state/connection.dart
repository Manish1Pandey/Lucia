import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_net/lucia_net.dart';

/// Whether the server answered the last call.
final class Connection {
  final online = true.cell;

  late final Interceptor watcher = _Watcher(this);
}

final class _Watcher extends Interceptor {
  _Watcher(this.connection);
  final Connection connection;

  @override
  FutureOr<NetResponse> onResponse(NetResponse response) {
    if (!response.fromCache) connection.online.value = true;
    return response;
  }

  @override
  FutureOr<NetRequest?> onError(NetError error, NetRequest request) {
    switch (error) {
      case NetOffline() || NetTimeout():
        connection.online.value = false;
      case NetHttpError():
        connection.online.value = true;
      default:
    }
    return null;
  }
}
