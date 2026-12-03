import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../../../core/utils/money.dart';
import '../../controllers/dashboard_controller.dart';

class DashboardSummary extends StatelessWidget {
  const DashboardSummary({
    super.key,
    required this.data,
    required this.onDetails,
  });
  final DashboardData data;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final report = data.report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(data.shopName, style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          MaterialLocalizations.of(context)
              .formatFullDate(DateTime.parse(report.startDate)),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          margin: EdgeInsets.zero,
          color: colors.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Shop ki kul mojood raqam',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Rs. ${Money.format(report.businessBalance)}',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: report.businessBalance < 0
                        ? colors.error
                        : colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                ReportMetrics(
                  items: [
                    ReportMetric('Opening', report.businessOpening),
                    ReportMetric(
                      'Raqam aayi',
                      report.cashIn,
                      color: colors.primary,
                    ),
                    ReportMetric(
                      'Raqam gayi',
                      report.cashOut,
                      color: colors.error,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Cash, bank, wallet aur worker ki raqam.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Aaj ki sale aur kharchay',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.md),
                ReportMetrics(
                  items: [
                    ReportMetric('Kul sale', report.sales),
                    ReportMetric('Kul bills', report.billCount, isCount: true),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                ReportMetrics(
                  items: [
                    ReportMetric(
                      'Bills se wasool',
                      report.billReceived,
                      color: colors.primary,
                    ),
                    ReportMetric(
                      'Naya udhaar',
                      report.newCredit,
                      color: colors.error,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                ReportMetrics(
                  items: [
                    ReportMetric(
                      'Purana udhaar wasool',
                      report.customerRecovery,
                      color: colors.primary,
                    ),
                    ReportMetric('Advance istemal', report.advanceApplied),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                ReportMetrics(
                  items: [
                    ReportMetric('Naya kharcha', report.expenses),
                    ReportMetric(
                      'Kharcha ada kiya',
                      report.expensesPaid,
                      color: colors.error,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                ReportMetrics(
                  items: [
                    ReportMetric('Maal wapsi', report.returnTotal),
                    ReportMetric(
                      'Refund diya',
                      report.refundPaid,
                      color: colors.error,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                AppButton(
                  label: 'Mukammal hisaab dekhein',
                  icon: LucideIcons.calendarDays,
                  style: AppButtonStyle.secondary,
                  fullWidth: true,
                  onPressed: onDetails,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Rozana ka hisaab', style: theme.textTheme.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                _DayStatus(
                  label: 'Opening',
                  done: report.hasOpening,
                  onTap: onDetails,
                ),
                const SizedBox(height: AppSpacing.sm),
                _DayStatus(
                  label: 'Closing',
                  done: report.hasClosing,
                  onTap: onDetails,
                ),
                if (report.sync.incomplete) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Sync ka kuch hisaab baqi hai. Yeh is device ka record hai.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DayStatus extends StatelessWidget {
  const _DayStatus({
    required this.label,
    required this.done,
    required this.onTap,
  });
  final String label;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        done ? LucideIcons.circleCheck : LucideIcons.clock,
        color: done ? colors.primary : colors.onSurfaceVariant,
      ),
      title: Text(label),
      subtitle: Text(done ? 'Darj ho gayi' : 'Abhi baqi hai'),
      trailing: const Icon(LucideIcons.chevronRight),
      onTap: onTap,
    );
  }
}
