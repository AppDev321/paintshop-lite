import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../../core/widgets/finance_metrics.dart';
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
    final r = data.report;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(data.shopName, style: theme.textTheme.titleMedium),
            Text(
              MaterialLocalizations.of(context).formatMediumDate(
                DateTime.parse(data.date),
              ),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text('Aaj ka hisaab', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            ReportMetrics(items: [
              ReportMetric('Kul sale', r.sales),
              ReportMetric('Kul bills', r.billCount, isCount: true),
              ReportMetric('Naya udhar', r.newDue, color: colors.error),
              ReportMetric('Udhar ki wasooli', r.recovery, color: colors.primary),
              ReportMetric('Kul wasool', r.received, color: colors.primary),
              ReportMetric('Kul adaigi', r.paid, color: colors.error),
            ]),
            const SizedBox(height: AppSpacing.sm),
            AppAmountRow(label: 'Maal wapsi', amount: r.returns),
            if (r.returnDeduction != 0)
              AppAmountRow(label: 'Refund mein katoti', amount: r.returnDeduction),
            AppAmountRow(label: 'Wapsi ke baad sale', amount: r.netSales, strong: true),
            if (r.correctionAdjustment != 0)
              AppAmountRow(label: 'Sale mein correction (+/-)', amount: r.correctionAdjustment),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Cash, online aur adaigi ki tafseel'),
              children: [
                AppAmountRow(label: 'Cash wasool', amount: r.cashReceived),
                AppAmountRow(label: 'Online wasool', amount: r.onlineReceived),
                AppAmountRow(label: 'Kharchay', amount: r.expenses),
                AppAmountRow(label: 'Painter payment', amount: r.commissionPaid),
                AppAmountRow(label: 'Refunds', amount: r.refunds),
              ],
            ),
            AppButton(
              label: 'Mukammal hisaab',
              icon: LucideIcons.calendarDays,
              style: AppButtonStyle.secondary,
              fullWidth: true,
              onPressed: onDetails,
            ),
          ],
        ),
      ),
    );
  }
}
