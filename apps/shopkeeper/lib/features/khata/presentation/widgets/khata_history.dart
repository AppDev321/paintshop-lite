import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/app_date_group.dart';
import '../../../../core/widgets/history_paged_list.dart';
import '../../../billing/presentation/screens/bill_details_screen.dart';
import '../../models/khata.dart';
import 'khata_history_card.dart';

class KhataHistory extends StatelessWidget {
  const KhataHistory({
    super.key,
    required this.load,
    required this.onBillReturn,
    required this.header,
  });

  final Future<void> Function() onBillReturn;
  final Future<List<KhataEntry>> Function(int) load;
  final Widget header;

  @override
  Widget build(BuildContext context) => HistoryPagedList<KhataEntry>(
    pageSize: 50,
    load: load,
    header: header,
    emptyMessage: 'Abhi koi transaction nahi.',
    itemBuilder: (context, entry, previous) => AppDateGroup(
      date: entry.businessDate ?? entry.date,
      previous: previous?.businessDate ?? previous?.date,
      child: KhataHistoryCard(
        entry: entry,
        onOpenBill: entry.billId == null ? null : () async {
          await openBillDetails(context, entry.billId!);
          if (context.mounted) await onBillReturn();
        },
      ),
    ),
  );
}
