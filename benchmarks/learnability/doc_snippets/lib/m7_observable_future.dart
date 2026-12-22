import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';
part 'm7_observable_future.g.dart';
class Repository {}
class GithubStore = _GithubStore with _$GithubStore;

abstract class _GithubStore with Store {
  static ObservableFuture<List<Repository>> emptyResponse =
      ObservableFuture.value([]);

  @observable
  ObservableFuture<List<Repository>> fetchReposFuture = emptyResponse;
}

class LoadingIndicator extends StatelessWidget {
  const LoadingIndicator(this.store);

  final GithubStore store;

  @override
  Widget build(BuildContext context) => Observer(
      builder: (_) => store.fetchReposFuture.status == FutureStatus.pending
          ? const LinearProgressIndicator()
          : Container());
}
