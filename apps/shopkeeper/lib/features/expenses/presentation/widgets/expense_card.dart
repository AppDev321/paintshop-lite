import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/shop_date_time.dart';
import '../../../billing/models/lite_payment.dart';
import '../../models/lite_expense.dart';

class ExpenseCard extends StatelessWidget {
  const ExpenseCard({super.key, required this.expense, this.onEdit});
  final LiteExpense expense;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cash = expense.method == PaymentMethod.cash;
    final tone = expense.cancelled
        ? theme.colorScheme.onSurfaceVariant : AppColors.errorText;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              backgroundColor: tone.withValues(alpha: .08),
              child: Icon(LucideIcons.wallet, color: tone, size: 20),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(expense.description, style: theme.textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.xs),
                  Text(shopDateTime(expense.createdAt, businessDate: expense.date),
                    style: theme.textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      _chip(context, cash ? 'Cash' : 'Online', theme.colorScheme.primary),
                      if (expense.cancelled) _chip(context, 'Cancel', tone),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text('Rs. ${Money.format(expense.amount)}',
                    style: theme.textTheme.titleMedium?.copyWith(color: tone,
                      fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            if (onEdit != null)
              IconButton(
                tooltip: 'Tafseel edit karein',
                onPressed: onEdit,
                icon: const Icon(LucideIcons.pencil, size: 20),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color)),
  );
}
