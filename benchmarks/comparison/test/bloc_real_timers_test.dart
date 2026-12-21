// BLoC scenario steps 3-4 (latest wins, error + retry) with real timers.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/bloc_shop.dart';
import 'package:lucia_comparison/shared.dart';

Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test('BLoC: late slow answer loses; error then retry recovers', () async {
    final api = FakeApi();
    final bloc = SearchBloc(api);
    bloc.add(QueryChanged('slow'));
    await wait(350);
    bloc.add(QueryChanged('pea'));
    await wait(900); // "pea" answers at ~750 ms, "slow" at ~800 ms
    final latest = bloc.state;
    expect(latest, isA<SearchSuccess>());
    expect((latest as SearchSuccess).products.map((p) => p.id), [
      'peach',
      'pear',
    ]);

    api.fail = true;
    bloc.add(QueryChanged('plum'));
    await wait(600);
    expect(bloc.state, isA<SearchFailure>());
    api.fail = false;
    bloc.add(RetryRequested());
    await wait(300);
    expect((bloc.state as SearchSuccess).products.single.id, 'plum');
    await bloc.close();
  });
}
