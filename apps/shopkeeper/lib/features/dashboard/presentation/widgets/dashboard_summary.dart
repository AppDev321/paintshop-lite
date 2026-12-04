import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/shop_date_time.dart';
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
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                _InfoChip(icon: LucideIcons.calendarDays, label: shopDateTime(data.date)),
                _InfoChip(icon: LucideIcons.receiptText, label: '${r.billCount} bills'),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Aaj ki sale (wapsi ke baad)', style: theme.textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.xs),
                  Text('Rs. ${Money.format(r.netSales)}',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    )),
                  const SizedBox(height: AppSpacing.xs),
                  Text('Kul sale Rs. ${Money.format(r.sales)}',
                    style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            ReportMetrics(items: [
              ReportMetric('Kul wasool', r.received, color: colors.primary),
              ReportMetric('Kul adaigi', r.paid, color: colors.error),
              ReportMetric('Naya udhar', r.newDue, color: colors.error),
              ReportMetric('Udhar ki wasooli', r.recovery, color: colors.primary),
            ]),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: const Text('Sale aur len den ki tafseel'),
              children: [
                if (r.correctionAdjustment != 0)
                  AppAmountRow(
                    label: r.correctionAdjustment > 0
                        ? 'Bills mein izafa (sale mein shamil)'
                        : 'Bills mein kami (sale mein shamil)',
                    amount: r.correctionAdjustment,
                  ),
                AppAmountRow(label: 'Maal wapsi', amount: r.returns),
                if (r.returnDeduction != 0)
                  AppAmountRow(label: 'Refund mein katoti', amount: r.returnDeduction),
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

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.xs),
          Flexible(child: Text(label, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}
