import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/lite_expense.dart';

class ExpenseSummary extends StatelessWidget {
  const ExpenseSummary({super.key, required this.period});
  final LiteExpensePeriod period;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.errorSurface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Kul kharcha', style: theme.textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.xs),
                  Text('Rs. ${Money.format(period.total)}',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: AppColors.errorText, fontWeight: FontWeight.w700,
                    )),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            ReportMetrics(items: [
              ReportMetric('Cash', period.cash),
              ReportMetric('Online', period.online),
            ]),
          ],
        ),
      ),
    );
  }
}
