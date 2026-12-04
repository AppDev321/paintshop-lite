import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/app_widgets.dart';
import '../../models/lite_report.dart';
import 'lite_transaction_history.dart';
import 'transaction_days.dart';

class ReportTransactions extends StatelessWidget {
  const ReportTransactions({
    super.key,
    this.transactions,
    this.days,
    required this.loadTransactions,
    required this.loadDays,
    required this.onOpenDay,
    required this.onRetry,
    required this.showSales,
    required this.header,
  });

  final Future<List<LiteTransaction>>? transactions;
  final Future<List<LiteTransactionDay>>? days;
  final Future<List<LiteTransaction>> Function(int) loadTransactions;
  final Future<List<LiteTransactionDay>> Function(String?) loadDays;
  final ValueChanged<String> onOpenDay;
  final VoidCallback onRetry;
  final bool showSales;
  final Widget Function() header;

  @override
  Widget build(BuildContext context) => transactions != null
      ? FutureBuilder<List<LiteTransaction>>(
          future: transactions,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return AppErrorState(
                message: 'Len den load nahi hua.',
                onRetry: onRetry,
              );
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const AppLoading();
            }
            return LiteTransactionHistory(
              key: ObjectKey(snapshot.data),
              initial: snapshot.data ?? [],
              header: header(),
              load: loadTransactions,
            );
          },
        )
      : FutureBuilder<List<LiteTransactionDay>>(
          future: days,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return AppErrorState(
                message: 'Len den load nahi hua.',
                onRetry: onRetry,
              );
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const AppLoading();
            }
            return TransactionDays(
              key: ObjectKey(snapshot.data),
              initial: snapshot.data ?? [],
              load: loadDays,
              onOpen: onOpenDay,
              showSales: showSales,
              header: header(),
            );
          },
        );
}
