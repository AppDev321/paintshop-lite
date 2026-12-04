import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import 'app_widgets.dart';
import 'finance_metrics.dart';
import 'history_day_summary.dart';

class HistoryPeriodCard extends StatelessWidget {
  const HistoryPeriodCard({
    super.key,
    required this.future,
    required this.title,
    required this.countLabel,
    required this.totalLabel,
    required this.secondaryLabel,
    this.extraLabel,
    this.showRecordCount = true,
    this.showBillCount = true,
    this.totalColor,
    this.secondaryColor,
    required this.onRetry,
  });

  final Future<HistoryDaySummary> future;
  final String title, countLabel, totalLabel, secondaryLabel;
  final Color? totalColor, secondaryColor;
  final String? extraLabel;
  final bool showRecordCount, showBillCount;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => FutureBuilder<HistoryDaySummary>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const AppLoading();
      }
      if (snapshot.hasError || !snapshot.hasData) {
        return AppErrorState(message: 'Kul hisaab load nahi hua.', onRetry: onRetry);
      }
      final value = snapshot.data!;
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              ReportMetrics(items: [
                if (showRecordCount)
                  ReportMetric(countLabel, value.count, isCount: true),
                if (showBillCount && value.billCount != null)
                  ReportMetric('Kul bills', value.billCount!, isCount: true),
                if (value.sales != null)
                  ReportMetric('Kul sale', value.sales!),
                ReportMetric(totalLabel, value.total, color: totalColor),
                if (value.secondary != null)
                  ReportMetric(secondaryLabel, value.secondary!, color: secondaryColor),
                if (extraLabel != null && value.extraAmount != null)
                  ReportMetric(extraLabel!, value.extraAmount!),
              ]),
            ],
          ),
        ),
      );
    },
  );
}
