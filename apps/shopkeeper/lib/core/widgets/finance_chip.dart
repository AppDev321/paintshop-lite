import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../utils/money.dart';

class FinanceChip extends StatelessWidget {
  const FinanceChip(this.label, {super.key, this.amount, this.color});
  final String label;
  final int? amount;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = color ?? theme.colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall?.copyWith(color: tint)),
          if (amount != null)
            Text(
              'Rs. ${Money.format(amount!)}',
              style: theme.textTheme.titleSmall?.copyWith(
                color: tint,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}
