import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import 'app_amount_row.dart';

class AppFinancialSummary extends StatelessWidget {
  const AppFinancialSummary({
    super.key,
    required this.title,
    required this.children,
    required this.balanceLabel,
    required this.balance,
  });

  final String title;
  final List<Widget> children;
  final String balanceLabel;
  final int balance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = balance == 0 ? colors.primary : colors.error;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            ...children,
            const Divider(height: 24),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: balance == 0
                    ? colors.primaryContainer
                    : colors.errorContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: AppAmountRow(
                label: balanceLabel,
                amount: balance,
                strong: true,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
