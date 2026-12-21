import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'common.dart';

class OrdersState {
  const OrdersState({this.orders, this.error});
  final List<Order>? orders;
  final Object? error;
}

class OrdersCubit extends Cubit<OrdersState> {
  OrdersCubit() : super(const OrdersState()) {
    unawaited(load());
  }

  Future<void> load() async {
    try {
      emit(OrdersState(orders: await fetchOrders()));
    } catch (e) {
      emit(OrdersState(orders: state.orders, error: e));
    }
  }
}

class BlocOrders extends StatelessWidget {
  const BlocOrders({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<OrdersCubit, OrdersState>(
    builder: (context, s) => RefreshIndicator(
      onRefresh: context.read<OrdersCubit>().load,
      child: s.error != null
          ? Text('${s.error}')
          : s.orders == null
          ? const Spinner()
          : OrderList(s.orders!),
    ),
  );
}

// At the root, once: BlocProvider(create: (_) => OrdersCubit(), ...)
