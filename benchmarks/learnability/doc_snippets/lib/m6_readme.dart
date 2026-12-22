import 'package:mobx/mobx.dart';
class Profile {}
class Api { Future<Profile> fetchProfile(String id) async => Profile(); }
final api = Api();
void a() {
final counter = Observable(0);
final dispose = autorun((_) {
  print('Count: ${counter.value}');
});
runInAction(() => counter.value++);
dispose();
final query = Observable('');
final disposer = reaction<String>(
  (_) => query.value,
  (q) => print(q),
  debounce: 300,
);
disposer.cancelPending();
disposer();
}
