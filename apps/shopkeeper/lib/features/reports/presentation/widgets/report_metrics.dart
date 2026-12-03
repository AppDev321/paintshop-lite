import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/utils/money.dart';

import '../../../../core/widgets/finance_metrics.dart';
export '../../../../core/widgets/finance_metrics.dart';

class ReportBalanceCard extends StatelessWidget {
  const ReportBalanceCard({
    super.key,
    required this.name,
    required this.balanceLabel,
    required this.balance,
    required this.metrics,
    this.details = const [],
    this.icon,
  });
  final String name, balanceLabel;
  final int balance;
  final List<ReportMetric> metrics;
  final List<Widget> details;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outline),
        borderRadius: BorderRadius.circular(AppDimensions.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  color: colors.primary,
                  size: AppDimensions.smallIconSize,
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(child: Text(name, style: theme.textTheme.titleSmall)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(balanceLabel, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Rs. ${Money.format(balance)}',
            style: theme.textTheme.headlineSmall?.copyWith(
              color: balance < 0 ? colors.error : colors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ReportMetrics(items: metrics),
          if (details.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            ...details,
          ],
        ],
      ),
    );
  }
}
