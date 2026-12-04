import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/shop_date_time.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/return_record.dart';

class ReturnHistoryCard extends StatelessWidget {
  const ReturnHistoryCard({
    super.key,
    required this.record,
    this.onOpenBill,
    this.onPrint,
  });

  final ReturnRecord record;
  final VoidCallback? onOpenBill, onPrint;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final theme = Theme.of(context), colors = theme.colorScheme;
    final color = colors.primary;
    return Card(
  margin: EdgeInsets.zero,
  child: Padding(
    padding: const EdgeInsets.all(AppSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              LucideIcons.undo2,
              color: color,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                r.number,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                r.deduction > 0 ? 'Katoti' : 'Clear',
                style: TextStyle(color: color),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Icon(
              LucideIcons.calendarDays,
              size: 15,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                shopDateTime(r.createdAt, businessDate: r.date),
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Wapsi No.  ${r.displayReference}',
          style: theme.textTheme.labelMedium?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (r.reason.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: colors.secondaryContainer,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: colors.secondary.withValues(
                  alpha: .25,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.messageSquareText,
                      size: 16,
                      color: colors.onSecondaryContainer,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      'Wapsi ki wajah',
                      style: theme.textTheme.labelMedium
                          ?.copyWith(
                            color: colors
                                .onSecondaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  r.reason,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(
                        color:
                            colors.onSecondaryContainer,
                      ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        ReportMetrics(
          items: [
            ReportMetric('Kul wapsi', r.total),
            ReportMetric(
              'Refund diya',
              r.refund,
              color: colors.error,
            ),
            if (r.offset > 0)
              ReportMetric('Udhaar adjust', r.offset),
            if (r.deduction > 0)
              ReportMetric('Refund mein katoti', r.deduction),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            if (r.billId != null)
              TextButton.icon(
                onPressed: onOpenBill,
                icon: const Icon(
                  LucideIcons.receiptText,
                  size: 18,
                ),
                label: const Text('Original Sale'),
              ),
            TextButton.icon(
              onPressed: onPrint,
              icon: const Icon(
                LucideIcons.printer,
                size: 18,
              ),
              label: const Text('Print Receipt'),
            ),
          ],
        ),
      ],
    ),
  ),
);
  }
}
