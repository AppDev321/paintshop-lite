import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_colors.dart';
import '../../models/bill.dart';

export '../../models/bill_date_time.dart';

class BillStatusChip extends StatelessWidget {
  const BillStatusChip({super.key, required this.bill});

  final BillSummary bill;

  @override
  Widget build(BuildContext context) {
    final (label, background, foreground) = bill.cancelled
        ? ('Cancel', AppColors.errorSurface, AppColors.errorText)
        : bill.due <= 0
        ? ('Paid', AppColors.successSurface, AppColors.successText)
        : bill.paid == 0
        ? ('Udhaar', AppColors.errorSurface, AppColors.errorText)
        : ('Partial', AppColors.warningSurface, AppColors.warningText);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
      ),
    );
  }
}
