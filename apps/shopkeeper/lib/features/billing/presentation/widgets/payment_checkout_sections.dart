import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../khata/models/khata.dart';
import '../../models/bill.dart';

class CheckoutBillTotal extends StatelessWidget {
  const CheckoutBillTotal({
    super.key,
    required this.subtotal,
    required this.total,
    required this.expanded,
    required this.onDiscount,
  });

  final int subtotal;
  final int? total;
  final bool expanded;
  final VoidCallback? onDiscount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = total;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(AppDimensions.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Bill ki raqam', style: theme.textTheme.bodySmall),
                  Text(
                    amount == null ? '—' : 'Rs. ${Money.format(amount)}',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: onDiscount,
                icon: Icon(
                  expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: AppDimensions.smallIconSize,
                ),
                label: const Text('Discount'),
              ),
            ],
          ),
          if (amount != null && amount != subtotal)
            Text(
              'Kul sale Rs. ${Money.format(subtotal)} · Discount Rs. ${Money.format(subtotal - amount)}',
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

class CheckoutCustomerSection extends StatelessWidget {
  const CheckoutCustomerSection({
    super.key,
    required this.customer,
    required this.onSelect,
    required this.onCreate,
    required this.onClear,
  });

  final KhataPerson? customer;
  final VoidCallback? onSelect, onCreate, onClear;

  @override
  Widget build(BuildContext context) {
    final person = customer;
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
                onTap: onSelect,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.userRound, color: AppColors.primary),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(person?.name ?? 'Cash customer',
                              style: theme.textTheme.titleSmall),
                            Text(
                              person == null
                                  ? 'Customer select karein'
                                  : person.balance > 0
                                      ? 'Purana udhar: Rs. ${Money.format(person.balance)}'
                                      : 'Hisaab clear',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: person != null && person.balance > 0
                                    ? AppColors.errorText
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(LucideIcons.chevronRight, size: 18),
                    ],
                  ),
                ),
              ),
            ),
            if (person != null)
              IconButton(
                tooltip: 'Customer hata dein',
                onPressed: onClear,
                icon: const Icon(LucideIcons.x),
              ),
            IconButton(
              tooltip: 'Naya customer',
              onPressed: onCreate,
              icon: const Icon(LucideIcons.plus, color: AppColors.primary),
            ),
          ],
        ),
      ),
    );
  }
}

class CheckoutCommissionSection extends StatelessWidget {
  const CheckoutCommissionSection({
    super.key,
    required this.entries,
    required this.onAdd,
    required this.onRemove,
  });

  final Map<String, PainterCommissionInput> entries;
  final VoidCallback? onAdd;
  final ValueChanged<String>? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Painter commission', style: theme.textTheme.titleSmall),
                      if (entries.isEmpty)
                        Text('Optional', style: theme.textTheme.bodySmall),
                      if (entries.length > 1)
                        Text(
                          'Kul Rs. ${Money.format(entries.values.fold<int>(0, (sum, entry) => sum + entry.amount))}',
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: onAdd,
                  icon: const Icon(LucideIcons.plus, size: 18),
                  label: const Text('Add'),
                ),
              ],
            ),
            for (final entry in entries.entries)
              Container(
                margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                padding: const EdgeInsets.only(left: AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                        child: Text(entry.value.name, style: theme.textTheme.bodyMedium),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        'Rs. ${Money.format(entry.value.amount)}',
                        textAlign: TextAlign.end,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Commission hata dein',
                      onPressed: onRemove == null ? null : () => onRemove!(entry.key),
                      icon: const Icon(LucideIcons.x, size: 18),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
