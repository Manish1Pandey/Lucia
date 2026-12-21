import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'model.dart';

/// What the panel needs from the running app.
abstract interface class LuciaConnection {
  Future<StoreList> stores();
  Future<LogInfo> log();
  Future<LogInfo> enable();
  Future<LogInfo> jumpTo(int index);
  Future<LogInfo> resume();

  /// The app's live `CachedQuery` objects ([QueryList.none] until the app
  /// makes one).
  Future<QueryList> queries();

  /// Runs [action] on one key ([cell]) or a whole query ([query]); for
  /// [QueryAction.refetchStale], on every query. Returns the queries after.
  Future<QueryList> queryAction(QueryAction action, {int? query, int? cell});

  /// The app's live `SyncQueue` objects ([SyncList.none] until the app
  /// makes one).
  Future<SyncList> syncQueues();

  /// Runs [action] on the queue [queue]; returns the queues after.
  Future<SyncList> syncAction(SyncAction action, int queue);

  /// Fires when the panel should refresh: the app's log changed, the app
  /// (re)connected or restarted, Lucia started in the app.
  Stream<void> get changes;

  /// The state of the link to the app.
  ValueListenable<LinkStatus> get status;
}

/// Where the link to the app stands.
enum LinkState {
  /// No app yet: DevTools has not passed a VM service URI.
  waiting,

  /// Connecting to the app's VM service.
  connecting,

  /// Connected; calls go through.
  connected,

  /// The connection failed or was lost; [LinkStatus.detail] says why.
  failed,
}

/// [state] with a human-readable [detail].
@immutable
final class LinkStatus {
  const LinkStatus(this.state, [this.detail]);

  static const connected = LinkStatus(LinkState.connected);

  final LinkState state;
  final String? detail;

  /// What the panel shows while not connected.
  String get message => switch (state) {
    LinkState.waiting => 'Waiting for DevTools to connect to a running app.',
    LinkState.connecting => 'Connecting to the app...',
    LinkState.connected => 'Connected.',
    LinkState.failed => detail ?? 'The connection to the app failed.',
  };

  @override
  bool operator ==(Object other) =>
      other is LinkStatus && other.state == state && other.detail == detail;

  @override
  int get hashCode => Object.hash(state, detail);

  @override
  String toString() => 'LinkStatus($state, $detail)';
}

/// Shows a value the way the panel prints it.
String show(Object? value) => value is String ? value : jsonEncode(value);
