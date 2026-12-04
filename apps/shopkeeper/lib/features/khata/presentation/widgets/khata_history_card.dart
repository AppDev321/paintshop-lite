import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/shop_date_time.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/khata.dart';
import 'khata_totals.dart';

class KhataHistoryCard extends StatelessWidget {
  const KhataHistoryCard({
    super.key,
    required this.entry,
    this.onOpenBill,
  });

  final KhataEntry entry;
  final VoidCallback? onOpenBill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final paid = entry.billPaid;
    final due = paid == null ? 0 : entry.amount - paid;
    final isRecovery = entry.label.startsWith('Wasooli - ') && entry.amount < 0;
    final isPayment = entry.label.startsWith('Payment - ') && entry.amount < 0;
    final isReturn = entry.label == 'Return - udhar adjustment' && entry.amount < 0;
    final isCommission = entry.label.startsWith('Commission - ');
    final isPrevious = entry.label == 'Purana udhar';
    final reduction = isRecovery || isPayment || isReturn;
    final status = paid != null
        ? due <= 0 ? 'Paid' : paid > 0 ? 'Partial' : 'Udhar'
        : isRecovery ? 'Wasool hua'
        : isPayment ? 'Ada kiya'
        : isReturn ? 'Udhar kam hua'
        : isCommission ? 'Commission bani'
        : isPrevious ? 'Udhar darj hua'
        : 'Hisaab';
    final color = paid != null
        ? due <= 0 ? AppColors.successText : paid > 0 ? AppColors.warningText : colors.error
        : isRecovery ? AppColors.successText
        : isPayment ? colors.error
        : isReturn ? colors.primary
        : isCommission || isPrevious ? AppColors.warningText
        : colors.onSurfaceVariant;
    final title = isRecovery ? 'Udhar ki wasooli'
        : isPayment ? 'Painter payment'
        : isReturn ? 'Maal wapsi - udhar adjust'
        : entry.label;
    final method = isRecovery || isPayment
        ? entry.label.split(' - ').last
        : null;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppDimensions.radius),
        onTap: onOpenBill,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    paid != null ? LucideIcons.receiptText
                        : isRecovery ? LucideIcons.arrowDownLeft
                        : isPayment ? LucideIcons.arrowUpRight
                        : isCommission ? LucideIcons.paintbrush
                        : LucideIcons.wallet,
                    size: 20,
                    color: color,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleSmall),
                        const SizedBox(height: AppSpacing.xs),
                        Text(shopDateTime(entry.date, businessDate: entry.businessDate), style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                  if (onOpenBill != null)
                    Icon(LucideIcons.chevronRight, size: 18, color: colors.primary),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              if (paid != null) ...[
                Wrap(children: [KhataStatusChip(label: status, color: color)]),
                const SizedBox(height: AppSpacing.sm),
                ReportMetrics(items: [
                  ReportMetric('Kul sale', entry.amount),
                  ReportMetric('Bill par wasool', paid, color: colors.primary),
                  ReportMetric('Bill ka udhar', due, color: colors.error),
                ]),
              ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          KhataStatusChip(label: status, color: color),
                          if (method != null)
                            KhataStatusChip(label: method, color: colors.onSurfaceVariant),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        'Rs. ${Money.format(reduction ? entry.amount.abs() : entry.amount)}',
                        textAlign: TextAlign.end,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: color, fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
