import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import 'khata_totals.dart';

class KhataMovementSummary extends StatelessWidget {
  const KhataMovementSummary({
    super.key,
    required this.name,
    required this.painter,
    required this.previousDue,
    required this.balance,
  });

  final String? name;
  final bool painter, previousDue;
  final int? balance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = previousDue || painter
        ? AppColors.warningText : theme.colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              KhataStatusChip(label: painter ? 'Painter' : 'Customer', color: color),
              if (name != null && name!.isNotEmpty)
                Text(name!, style: theme.textTheme.titleSmall),
            ],
          ),
          if (balance != null) ...[
            const SizedBox(height: AppSpacing.sm),
            KhataMovementPreview(
              label: painter ? 'Baqi commission' : 'Mojooda udhar',
              balance: balance!,
              color: balance == 0 ? AppColors.successText : color,
              shaded: false,
            ),
          ],
        ],
      ),
    );
  }
}

class KhataMovementPreview extends StatelessWidget {
  const KhataMovementPreview({
    super.key,
    required this.label,
    required this.balance,
    required this.color,
    this.shaded = true,
  });

  final String label;
  final int balance;
  final Color color;
  final bool shaded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
        const SizedBox(width: AppSpacing.sm),
        Flexible(child: Text(
          'Rs. ${Money.format(balance)}',
          textAlign: TextAlign.end,
          style: theme.textTheme.titleMedium?.copyWith(
            color: color, fontWeight: FontWeight.w700,
          ),
        )),
      ],
    );
    if (!shaded) return row;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(8),
      ),
      child: row,
    );
  }
}
