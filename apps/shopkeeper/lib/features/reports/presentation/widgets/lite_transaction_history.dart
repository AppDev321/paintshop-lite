import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/app_date_group.dart';
import '../../../../core/widgets/history_paged_list.dart';
import '../../../billing/presentation/screens/bill_details_screen.dart';
import '../../models/lite_report.dart';
import 'transaction_card.dart';

class LiteTransactionHistory extends StatelessWidget {
  const LiteTransactionHistory({
    super.key,
    required this.initial,
    required this.load,
    this.header,
  });

  final List<LiteTransaction> initial;
  final Future<List<LiteTransaction>> Function(int) load;
  final Widget? header;

  @override
  Widget build(BuildContext context) => HistoryPagedList<LiteTransaction>(
    pageSize: 50,
    load: (offset) async => offset == 0 ? initial : await load(offset),
    header: header,
    emptyMessage: 'Koi len den nahi.',
    itemBuilder: (context, row, previous) => AppDateGroup(
      date: row.date,
      previous: previous?.date,
      child: TransactionCard(
        transaction: row,
        onOpenBill: row.billId == null
            ? null : () => openBillDetails(context, row.billId!),
      ),
    ),
  );
}
