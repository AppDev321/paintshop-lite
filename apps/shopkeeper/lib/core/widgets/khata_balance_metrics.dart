import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../theme/app_dimensions.dart';
import '../utils/money.dart';

class KhataBalanceMetrics extends StatelessWidget {
  const KhataBalanceMetrics({
    super.key,
    required this.balance,
    required this.advance,
    required this.painter,
  });
  final int balance, advance;
  final bool painter;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final tiles = [
          _BalanceTile(
            label: painter ? 'Painter ko dena hai' : 'Baqi udhaar',
            amount: balance,
            color: balance > 0 ? colors.error : colors.onSurfaceVariant,
          ),
          _BalanceTile(
            label: 'Advance',
            amount: advance,
            color: advance > 0 ? colors.primary : colors.onSurfaceVariant,
          ),
        ];
        if (constraints.maxWidth <
            240 * MediaQuery.textScalerOf(context).scale(14) / 14) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tiles.first,
              const SizedBox(height: AppSpacing.sm),
              tiles.last,
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tiles.first),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: tiles.last),
            ],
          ),
        );
      },
    );
  }
}

class _BalanceTile extends StatelessWidget {
  const _BalanceTile({
    required this.label,
    required this.amount,
    required this.color,
  });
  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Rs. ${Money.format(amount)}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
