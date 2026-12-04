import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/history_day_list.dart';
import '../../../../core/widgets/history_day_summary.dart';
import '../../models/lite_report.dart';
import 'lite_report_summary.dart';

class ReportPeriodHistory extends StatelessWidget {
  const ReportPeriodHistory({
    super.key,
    required this.report,
    required this.heading,
    required this.load,
    required this.onOpenDay,
    required this.onOpenPeriod,
  });

  final LiteReport report;
  final String heading;
  final Future<List<LiteTransactionDay>> Function(String?) load;
  final ValueChanged<String> onOpenDay;
  final VoidCallback onOpenPeriod;

  @override
  Widget build(BuildContext context) => HistoryDayList(
    load: (before) async {
      final days = await load(before);
      return days.map((day) => HistoryDaySummary(
        date: day.date,
        count: day.count,
        billCount: day.billCount,
        sales: day.sales,
        total: day.received,
        secondary: day.paid,
      )).toList(growable: false);
    },
    onOpen: onOpenDay,
    header: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LiteReportSummary(report: report, heading: heading, showBreakdown: false),
        OutlinedButton(
          onPressed: onOpenPeriod,
          child: const Text('Mukammal report dekhein'),
        ),
        const SizedBox(height: AppSpacing.sm),
      ],
    ),
    totalLabel: 'Kul wasool',
    secondaryLabel: 'Kul adaigi',
    countLabel: 'entries',
    totalColor: AppColors.successText,
    secondaryColor: AppColors.errorText,
  );
}
