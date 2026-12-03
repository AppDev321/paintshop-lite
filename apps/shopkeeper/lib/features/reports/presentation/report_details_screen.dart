import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../models/daily_report.dart';
import 'widgets/report_summary.dart';
import 'widgets/report_detail_sections.dart';

class ReportDetailsScreen extends StatelessWidget {
  const ReportDetailsScreen({super.key, required this.report});
  final DailyReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Mukammal Hisaab')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Text(
              report.startDate == report.endDate
                  ? report.startDate
                  : '${report.startDate} se ${report.endDate}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            reportCashOverview(context, report),
            const SizedBox(height: AppSpacing.md),
            reportCashDirection(context, report, true),
            const SizedBox(height: AppSpacing.md),
            reportCashDirection(context, report, false),
            const SizedBox(height: AppSpacing.md),
            ReportDetailSections(report: report),
            const SizedBox(height: AppSpacing.md),
            reportAccountSection(context, report),
            const SizedBox(height: AppSpacing.md),
            reportWorkerSection(context, report),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Sale, wasooli aur advance alag hisaab hain. Transfer aamdani ya kharcha nahi hai. Yeh munafa ya stock report nahi hai.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            reportPrintActions(report),
          ],
        ),
      ),
    );
  }
}
