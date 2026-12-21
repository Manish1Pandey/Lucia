import 'package:flutter_lucia/flutter_lucia.dart';

import '../data/api.dart';
import '../data/models.dart';

typedef SessionData = ({String token, User user});

/// Who is signed in; kept across restarts.
final class Session extends Store<SessionData?> with Persist<SessionData?> {
  Session() : super(null);

  /// Set by the app once the network exists (it needs this store's token).
  late Api api;

  String? get token => state?.token;
  User? get user => state?.user;

  final signingIn = Mutation<void>(event: 'sign_in');
  final signingUp = Mutation<void>(event: 'sign_up');
  final renaming = Mutation<void>(event: 'rename');

  Future<void> signIn(String email, String password) =>
      signingIn.run(() async => _start(await api.signIn(email, password)));

  Future<void> signUp(String name, String email, String password) => signingUp
      .run(() async => _start(await api.signUp(name, email, password)));

  void _start(SessionData data) {
    set(data);
    Lucia.analytics?.user('${data.user.id}');
    Lucia.crashes?.user('${data.user.id}');
    logger.i('signed in', data: {'user': data.user.id});
  }

  /// Ends the session on the server (best effort) and here.
  Future<void> signOut() async {
    try {
      if (state != null) await api.signOut();
    } on Object catch (e) {
      logger.w('sign-out call failed: ${e.runtimeType}');
    } finally {
      _end();
      signingIn.reset();
      signingUp.reset();
    }
  }

  /// The server no longer accepts the token (a 401 on a signed-in call).
  /// Returns false: there is no refresh token, so the call fails.
  Future<bool> expired() async {
    if (state != null) {
      logger.w('session expired');
      _end();
    }
    return false;
  }

  void _end() {
    set(null);
    Lucia.analytics?.reset();
    Lucia.crashes?.user(null);
  }

  Future<void> rename(String name) => renaming.run(() async {
    final user = await api.rename(name);
    final current = state;
    if (current != null) set((token: current.token, user: user));
  });

  @override
  String get persistKey => 'flowboard.session';

  @override
  Object? toJson(SessionData? state) => state == null
      ? null
      : {'token': state.token, 'user': state.user.toJson()};

  @override
  SessionData? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return (
      token: json['token'] as String,
      user: User.fromJson(json['user'] as Map<String, dynamic>),
    );
  }
}
