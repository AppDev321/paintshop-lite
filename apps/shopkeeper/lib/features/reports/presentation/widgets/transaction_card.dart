import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/shop_date_time.dart';
import '../../../billing/models/lite_payment.dart';
import '../../models/lite_report.dart';
import 'transaction_labels.dart';

class TransactionCard extends StatelessWidget {
  const TransactionCard({
    super.key,
    required this.transaction,
    this.onOpenBill,
  });

  final LiteTransaction transaction;
  final VoidCallback? onOpenBill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = transaction;
    final incoming =
        row.type == LiteTransactionType.billPayment ||
        row.type == LiteTransactionType.recovery;
    final outgoing =
        row.type == LiteTransactionType.expense ||
        row.type == LiteTransactionType.painterPayment ||
        row.type == LiteTransactionType.refund;
    final correction =
        row.type == LiteTransactionType.sale &&
        row.description.startsWith('Sale correction - ');
    final tone = incoming
        ? AppColors.successText
        : outgoing
        ? AppColors.errorText
        : correction && row.amount < 0
        ? AppColors.warningText
        : theme.colorScheme.onSurface;
    final direction = incoming
        ? 'Raqam aayi'
        : outgoing
        ? 'Raqam gayi'
        : correction
        ? switch (row.amount) {
            < 0 => 'Sale kam hui',
            > 0 => 'Sale barhi',
            _ => 'Sale ki raqam wahi hai',
          }
        : 'Sirf hisaab';
    final method = row.method == null
        ? null
        : row.method == PaymentMethod.cash
        ? 'Cash'
        : 'Online';
    final category = correction
        ? 'Sale correction'
        : liteTransactionLabel(row.type);
    final description =
        row.type == LiteTransactionType.returned &&
            row.description.startsWith('Return - ')
        ? row.description.replaceFirst('Return - ', 'Maal wapsi - ')
        : row.description;
    final displayAmount = outgoing ? row.amount.abs() : row.amount;
    final sign = correction && displayAmount > 0 ? '+' : '';

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpenBill,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      incoming
                          ? LucideIcons.arrowDownLeft
                          : outgoing
                          ? LucideIcons.arrowUpRight
                          : LucideIcons.receiptText,
                      size: 18,
                      color: tone,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(description, style: theme.textTheme.titleSmall),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          shopDateTime(row.createdAt, businessDate: row.date),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (onOpenBill != null)
                    Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        _chip(
                          context,
                          category,
                          theme.colorScheme.onSurfaceVariant,
                        ),
                        _chip(context, direction, tone),
                        if (method != null)
                          _chip(context, method, theme.colorScheme.primary),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'Rs. $sign${Money.format(displayAmount)}',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: tone,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: AppSpacing.xs,
    ),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
    ),
  );
}
