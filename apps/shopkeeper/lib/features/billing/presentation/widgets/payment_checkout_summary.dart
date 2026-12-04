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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Icon(LucideIcons.check, size: 18, color: AppColors.successText),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: Text(
            'Kul wasool: Rs. ${Money.format(value.totalReceived)}',
            style: theme.textTheme.titleSmall?.copyWith(color: AppColors.successText),
          )),
        ]),
        if (value.newDue > 0 || value.recovered > 0 || value.customerDue > 0) ...[
          const SizedBox(height: AppSpacing.sm),
          ReportMetrics(items: [
            ReportMetric('Bill se wasool', value.salePaid, color: AppColors.successText),
            if (value.recovered > 0)
              ReportMetric('Udhar ki wasooli', value.recovered, color: AppColors.successText),
            if (value.newDue > 0)
              ReportMetric('Naya udhar', value.newDue, color: AppColors.errorText),
            ReportMetric('Kul baqi udhar', value.customerDue, color: AppColors.errorText),
          ]),
        ] else
          Text('Koi udhar baqi nahi.', style: theme.textTheme.bodySmall),
      ],
    );
  }
}
