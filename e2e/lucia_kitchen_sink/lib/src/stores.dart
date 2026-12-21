import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_net/lucia_net.dart';

/// A counter that is saved and can be undone.
final class Counter extends Store<int> with Persist<int>, Undo<int> {
  Counter() : super(0);

  void add(int by) => set(state + by);

  @override
  String get persistKey => 'ks.counter';

  @override
  Object? toJson(int state) => state;

  @override
  int fromJson(Object? json) => json! as int;
}

typedef PrefsData = ({bool dark, bool followSystem});

/// Look settings, saved.
final class Prefs extends Store<PrefsData> with Persist<PrefsData> {
  Prefs() : super((dark: false, followSystem: true));

  void setDark(bool dark) => set((dark: dark, followSystem: false));
  void followSystem() => set((dark: state.dark, followSystem: true));

  @override
  String get persistKey => 'ks.prefs';

  @override
  Object? toJson(PrefsData state) => {
    'dark': state.dark,
    'followSystem': state.followSystem,
  };

  @override
  PrefsData fromJson(Object? json) {
    final m = json! as Map<String, Object?>;
    return (dark: m['dark']! as bool, followSystem: m['followSystem']! as bool);
  }
}

/// A text kept through a system restore (not on disk): `Restore`.
final class Draft extends Store<String> with Restore<String> {
  Draft() : super('');

  void edit(String text) => set(text);

  @override
  String get restoreKey => 'draft';

  @override
  Object? toRestorable(String state) => state;

  @override
  String fromRestorable(Object? data) => data! as String;
}

/// The sign-up form: text cells with checks, and a server answer.
final class SignUpForm extends Store<String?> {
  SignUpForm(this.net) : super(null);

  final Net net;

  late final name = own(TextCell(validate: Validators.required('Enter a name')));
  late final email = own(TextCell(validate: Validators.email('Enter a valid email')));
  late final password = own(
    TextCell(validate: Validators.minLength(8, 'At least 8 characters')),
  );
  late final confirm = own(
    TextCell(validate: Validators.sameAs(password, 'Passwords differ')),
  );
  late final form = own(FormCells([name, email, password, confirm]));

  /// Sends the form; the state becomes the welcome text.
  Future<bool> submit() => form.submit(() async {
    try {
      final user = await net.post(
        '/signup',
        json: {
          'name': name.state,
          'email': email.state,
          'password': password.state,
        },
        as: (json) => json['name']! as String,
      );
      set('Welcome $user');
      form.markSaved();
    } on NetHttpError catch (e) {
      if (e.status == 409) {
        email.showError('This email is already used.');
      } else {
        rethrow;
      }
    }
  });
}

/// An item from the server.
typedef Item = ({int id, String title});

/// Items from `/items`: loading, error and retry.
final class Items extends AsyncStore<List<Item>> {
  Items(this.net);

  final Net net;

  /// The next load asks the server to fail.
  final failNext = false.cell;

  Future<void> refresh({int delayMs = 600}) {
    final fail = failNext.peek;
    failNext.value = false;
    return load(
      () => net.getList(
        '/items',
        query: {'delay': delayMs, if (fail) 'fail': 1},
        item: (json) => (id: json['id']! as int, title: json['title']! as String),
      ),
    );
  }
}

/// The live socket: state, messages in, messages out.
final class Live extends Store<List<String>> {
  Live(this.net) : super(const []);

  final Net net;
  NetSocket? _socket;
  StreamSubscription<Object>? _sub;

  NetSocket get socket => _socket ??= _open();

  /// Whether [socket] was opened (it opens on first use).
  final opened = false.cell;

  /// The socket's state name, or `idle` before it is opened.
  String get stateName => opened.state ? socket.state.state.name : 'idle';

  NetSocket _open() {
    final s = net.socket(
      '/ws',
      reconnect: const RetryPolicy(times: 50, delay: Duration(milliseconds: 300)),
      maxDelay: const Duration(seconds: 2),
      stableAfter: const Duration(milliseconds: 500),
      reconnectJitter: 0,
    );
    _sub = s.messages.listen((m) => set([...state, '$m']));
    scheduleMicrotask(() => opened.value = true);
    return s;
  }

  void send(String text) => socket.send(text);

  Future<int> kick() async =>
      (await net.get('/ws-kick', as: (json) => json['kicked']! as int));

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    _socket?.dispose();
    super.dispose();
  }
}
