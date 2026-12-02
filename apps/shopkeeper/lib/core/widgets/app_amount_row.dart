import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../utils/money.dart';

class AppAmountRow extends StatelessWidget {
  const AppAmountRow({
    super.key,
    required this.label,
    required this.amount,
    this.strong = false,
    this.color,
  });

  final String label;
  final int amount;
  final bool strong;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              label,
              style: strong
                  ? theme.textTheme.titleSmall
                  : theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Flexible(
            child: Text(
              'Rs. ${Money.format(amount)}',
              textAlign: TextAlign.end,
              style:
                  (strong
                          ? theme.textTheme.titleLarge
                          : theme.textTheme.titleSmall)
                      ?.copyWith(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
