<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Lucia cookbook</h1>

<p align="center"><b>Complete recipes for common screens, each one a full Dart file checked by the tests.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Recipes-2F6868?style=flat" alt="Recipes"> <img src="https://img.shields.io/badge/read-2%20min-1C3C3C" alt="2 min read"></p>

---

**Contents**

- [Log in and log out](#log-in-and-log-out)
- [Infinite list with pages](#infinite-list-with-pages)
- [Form with validation](#form-with-validation)
- [Offline cache with refresh](#offline-cache-with-refresh)
- [Search as you type](#search-as-you-type)

Complete recipes for common screens. Each block is a full Dart file,
checked by the test suite.

## Log in and log out

An `AuthStore` with a `Mutation` for the log-in request, and a `React` that
leaves the app's inner screens on log-out.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

typedef User = ({String id, String name});

abstract interface class AuthApi {
  Future<User> logIn(String email, String password);
}

class AuthStore extends Store<User?> {
  AuthStore(this.api) : super(null);

  final AuthApi api;
  late final request = own(Mutation<User>());

  Future<void> logIn(String email, String password) => request.run(() async {
        final user = await api.logIn(email, password);
        set(user);
        return user;
      });

  void logOut() {
    set(null);
    request.reset();
  }
}

class LoginButton extends StatelessWidget {
  const LoginButton({super.key});

  @override
  Widget build(BuildContext context) => Watch((context) {
        final auth = context.of<AuthStore>();
        return switch (auth.request.state) {
          AsyncLoading() => const Text('Signing in…'),
          AsyncError(:final error) => Text('Could not sign in: $error'),
          _ => GestureDetector(
              onTap: () => auth.logIn('ana@example.com', 'secret'),
              child: const Text('Sign in'),
            ),
        };
      });
}

Widget leaveOnLogout(Widget child) => React<User?>(
      watch: (context) => context.of<AuthStore>().state,
      when: (previous, next) => previous != null && next == null,
      then: (context, _) => Navigator.of(context).popUntil((r) => r.isFirst),
      child: child,
    );
```

## Infinite list with pages

Load the first page, then more on scroll. `droppable` ignores extra
"load more" calls while one is running.

This is the hand-written version. `PagedCell` does the same in a few
lines, with pull-to-refresh, a retry for a failed page and
`loadMoreNear(index)` for the list (guide, "Infinite lists: `PagedCell`",
an *Advanced* section).

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

typedef Page = ({List<String> items, bool hasMore});

abstract interface class FeedApi {
  Future<Page> page(int number);
}

typedef Feed = ({List<String> items, int nextPage, bool hasMore, Object? error});

class FeedStore extends Store<Feed> {
  FeedStore(this.api)
      : super((items: const [], nextPage: 0, hasMore: true, error: null)) {
    loadMore();
  }

  final FeedApi api;

  Future<void> loadMore() => droppable(loadMore, () async {
        if (!state.hasMore) return;
        try {
          final page = await api.page(state.nextPage);
          set((
            items: [...state.items, ...page.items],
            nextPage: state.nextPage + 1,
            hasMore: page.hasMore,
            error: null,
          ));
        } catch (error) {
          set((
            items: state.items,
            nextPage: state.nextPage,
            hasMore: state.hasMore,
            error: error,
          ));
        }
      });

  Future<void> refresh() async {
    set((items: const [], nextPage: 0, hasMore: true, error: null));
    await loadMore();
  }
}
```

## Form with validation

Field values live in the store; validity is `Derived`, so the submit
button enables itself. For text fields with error messages, `TextCell` and
`FormCells` (guide, section 13) do this for you.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

typedef SignUp = ({String email, String password});

abstract interface class Accounts {
  Future<void> create(String email, String password);
}

class SignUpStore extends Store<SignUp> {
  SignUpStore(this.accounts) : super((email: '', password: ''));

  final Accounts accounts;
  late final submit = own(Mutation<void>());

  void email(String value) => set((email: value.trim(), password: state.password));
  void password(String value) => set((email: state.email, password: value));

  late final emailError = own(Derived(() {
    final email = state.email;
    if (email.isEmpty) return null;
    return email.contains('@') ? null : 'Enter a valid email';
  }));

  late final canSubmit = own(Derived(() =>
      state.email.contains('@') && state.password.length >= 8));

  Future<void> send() async {
    if (!canSubmit.state) return;
    await submit.run(() => accounts.create(state.email, state.password));
  }
}
```

## Offline cache with refresh

Show saved data at once, refresh from the network, keep the saved data if
the network fails.

To send writes made offline later, also after a restart, see `SyncQueue`;
for server data shared by many screens, `CachedQuery` (guide, section 3).
Both are *Advanced*: you do not need them to start.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class NewsApi {
  Future<List<String>> headlines();
}

class NewsStore extends Store<List<String>> with Persist<List<String>> {
  NewsStore(this.api) : super(const []);

  final NewsApi api;
  late final refreshing = own(Mutation<void>());

  @override
  String get persistKey => 'news.headlines';

  @override
  Object? toJson(List<String> state) => state;

  @override
  List<String> fromJson(Object? json) => (json! as List).cast<String>();

  Future<void> refresh() => refreshing.run(() async {
        set(await api.headlines()); // on failure, the saved list stays
      });
}
```

Saving needs no setup: Lucia opens its default storage by itself (guide,
section 7).

## Search as you type

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class SearchApi {
  Future<List<String>> search(String query);
}

class SearchStore extends AsyncStore<List<String>> {
  SearchStore(this.api) : super.data(const []);

  final SearchApi api;

  // Waits for a 300 ms pause in typing; a newer search replaces an older
  // one that is still running.
  Future<void> type(String query) =>
      debounced(type, const Duration(milliseconds: 300), () {
        if (query.isEmpty) {
          set(const AsyncData([]));
          return null;
        }
        return load(() => api.search(query));
      });
}
```

---

**Where next:** [Routing](routing.md) · [Start](start.md) · [Guide](guide.md) · [All of Lucia](../README.md)
