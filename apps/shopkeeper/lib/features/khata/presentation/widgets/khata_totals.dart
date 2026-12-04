import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/khata.dart';

class KhataTotals extends StatelessWidget {
  const KhataTotals({
    super.key,
    required this.person,
    required this.painter,
    this.expanded = false,
  });

  final KhataPerson person;
  final bool painter;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final balance = person.balance;
    final color = balance > 0
        ? painter ? AppColors.warningText : theme.colorScheme.error
        : balance == 0 ? AppColors.successText : theme.colorScheme.onSurface;
    final label = painter ? 'Baqi commission' : 'Baqi udhar';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (painter && expanded) ...[
          ReportMetrics(items: [
            ReportMetric('Kul commission', person.earned),
            ReportMetric('Ada kiya', person.paid, color: theme.colorScheme.primary),
          ]),
          const SizedBox(height: AppSpacing.sm),
        ],
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.bodySmall),
                    const SizedBox(height: AppSpacing.xs),
                    KhataStatusChip(
                      label: balance == 0 ? 'Hisaab clear' :
                          balance > 0 ? painter ? 'Ada karna hai' : 'Wasool karna hai' :
                          'Balance check karein',
                      color: color,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  'Rs. ${Money.format(balance)}',
                  textAlign: TextAlign.end,
                  style: (expanded ? theme.textTheme.headlineSmall : theme.textTheme.titleMedium)
                      ?.copyWith(color: color, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class KhataStatusChip extends StatelessWidget {
  const KhataStatusChip({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm, vertical: AppSpacing.xs,
    ),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
    ),
  );
}
