import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/history_day_list.dart';
import '../../../../core/widgets/history_day_summary.dart';
import '../../models/lite_report.dart';

class TransactionDays extends StatelessWidget {
  const TransactionDays({
    super.key,
    required this.initial,
    required this.load,
    required this.onOpen,
    required this.header,
    required this.showSales,
  });

  final List<LiteTransactionDay> initial;
  final Future<List<LiteTransactionDay>> Function(String) load;
  final ValueChanged<String> onOpen;
  final Widget header;
  final bool showSales;

  @override
  Widget build(BuildContext context) => HistoryDayList(
    load: (before) async {
      final days = before == null ? initial : await load(before);
      return days.map((day) => HistoryDaySummary(
        date: day.date, count: day.count,
        total: day.received, secondary: day.paid,
        sales: showSales ? day.sales : null,
        billCount: showSales ? day.billCount : null,
      )).toList(growable: false);
    },
    onOpen: onOpen,
    header: header,
    totalLabel: 'Raqam aayi',
    secondaryLabel: 'Raqam gayi',
    countLabel: 'entries',
    totalColor: AppColors.successText,
    secondaryColor: AppColors.errorText,
  );
}
