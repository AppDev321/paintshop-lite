import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/lite_payment.dart';

class PaymentCheckoutSummary extends StatelessWidget {
  const PaymentCheckoutSummary({super.key, required this.allocation, this.error});

  final LitePaymentAllocation? allocation;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final value = allocation;
    final theme = Theme.of(context);
    if (value == null) {
      return Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.errorSurface,
          borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
        ),
        child: Text(error ?? 'Raqam aur customer selection check karein.',
          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.errorText)),
      );
    }
    final hasDue = value.customerDue > 0;
    final color = hasDue ? AppColors.warningText : AppColors.successText;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: hasDue ? AppColors.warningSurface : AppColors.successSurface,
        borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(hasDue ? LucideIcons.info : LucideIcons.check, size: 18, color: color),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kul wasool: Rs. ${Money.format(value.totalReceived)}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: AppColors.successText,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(hasDue ? 'Udhar baqi hai' : 'Hisaab clear',
                      style: theme.textTheme.bodySmall?.copyWith(color: color)),
                  ],
                ),
              ),
            ],
          ),
          if (hasDue || value.recovered > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            ReportMetrics(items: [
              if (value.recovered > 0)
                ReportMetric('Bill se wasool', value.salePaid, color: AppColors.successText),
              if (value.recovered > 0)
                ReportMetric('Udhar ki wasooli', value.recovered, color: AppColors.successText),
              if (value.newDue > 0)
                ReportMetric('Naya udhar', value.newDue, color: AppColors.errorText),
              if (value.remainingPreviousDue > 0 && value.newDue > 0)
                ReportMetric('Purana baqi udhar', value.remainingPreviousDue, color: AppColors.errorText),
              if (value.customerDue > 0 && (value.newDue == 0 || value.remainingPreviousDue > 0))
                ReportMetric('Kul baqi udhar', value.customerDue, color: AppColors.errorText),
            ]),
          ],
        ],
      ),
    );
  }
}
