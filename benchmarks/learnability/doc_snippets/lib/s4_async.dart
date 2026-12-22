import 'package:flutter/material.dart';
import 'package:signals/signals_flutter.dart';
class User { User({required this.name}); final String name; }
class AuthApi { Future<User> signIn(String e, String p) async => User(name: e); }
final authApi = AuthApi();
class HomeScreen extends StatelessWidget { const HomeScreen({super.key, required this.user}); final User user; @override Widget build(BuildContext c) => const SizedBox(); }
final authState = asyncSignal<User>(AsyncState.loading());

Future<void> login(String email, String password) async {
  try {
    authState.setLoading(); // Set UI to loading state
    final user = await authApi.signIn(email, password);
    authState.setValue(user); // Push success data
  } catch (err, stack) {
    authState.setError(err, stack); // Push error state
  }
}
Future<void> b() async {
final loginSignal = asyncSignal<User>(AsyncState.loading());
Future.delayed(Duration(seconds: 2), () {
  loginSignal.setValue(User(name: 'Charlie'));
});
final user = await loginSignal.future;
print(user.name);
}
class W extends StatelessWidget { const W({super.key});
@override
Widget build(BuildContext context) {
  final state = authState.watch(context);

  return state.map(
    data: (user) => HomeScreen(user: user),
    error: (error, stackTrace) => ErrorWidget(error),
    loading: () => const CircularProgressIndicator(),
  );
}
}
String sw(AsyncState<int> state) {
final value = switch (state) {
    AsyncDataRefreshing<int> r => 'Refreshing with value: ${r.value}',
    AsyncDataReloading<int> r => 'Reloading with value: ${r.value}',
    AsyncData<int> data => 'Stable value: ${data.value}',
    AsyncErrorRefreshing<int> r => 'Refreshing error: ${r.error}',
    AsyncErrorReloading<int> r => 'Reloading error: ${r.error}',
    AsyncError<int> error => 'Stable error: ${error.error}',
    AsyncLoading<int>() => 'Pure Loading State (no prior data)',
};
return value;
}
void c() {
  final numbers = listSignal<int>([1, 2, 3]);
  effect(() {
    print('List content: $numbers, Length: ${numbers.length}');
  });
  numbers.add(4);
  numbers[0] = 10;
  numbers << [5, 6];
}
class UserProfileView extends SignalWidget {
  const UserProfileView({super.key});
  @override
  Widget build(BuildContext context) {
    final username = signal('Rody');
    return Column(children: [Text('Name: ${username.value}')]);
  }
}
