import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/bill.dart';
import '../screens/bill_details_screen.dart';
import 'bill_status_chip.dart';
import '../../../../core/widgets/finance_metrics.dart';

class BillSavedSummary extends StatelessWidget {
  const BillSavedSummary({super.key, required this.bill, this.saved = false});
  final BillSummary bill;
  final bool saved;

  Widget _amount(
    BuildContext context,
    String label,
    int amount, {
    bool due = false,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            'Rs. ${Money.format(amount)}',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: due && amount > 0 ? theme.colorScheme.error : null,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (saved)
          Center(
            child: CircleAvatar(
              radius: 28,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(
                LucideIcons.check,
                size: 32,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        if (saved)
          Text(
            'Bill save ho gaya',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          bill.number,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        Text(
          billDateTime(bill),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
        if (bill.customer.isNotEmpty)
          Text(bill.customer, textAlign: TextAlign.center),
        const SizedBox(height: AppSpacing.lg),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              children: [
                Text('Kul raqam', style: theme.textTheme.bodyMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Rs. ${Money.format(bill.total)}',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                ReportMetrics(
                  items: [
                    ReportMetric(
                      'Wasool',
                      bill.paid,
                      color: theme.colorScheme.primary,
                    ),
                    ReportMetric(
                      'Is sale ka baqi',
                      bill.due,
                      color: theme.colorScheme.error,
                    ),
                  ],
                ),
                if (bill.previousDue != null) ...[
                  _amount(
                    context,
                    'Purana udhaar',
                    bill.previousDue!,
                    due: true,
                  ),
                  _amount(context, 'Purana udhaar wasooli', bill.oldRecovery),
                  _amount(context, 'Total wasool', bill.totalReceived),
                ],
                if (bill.customerDue != null) ...[
                  _amount(
                    context,
                    'Kul baqi udhaar',
                    bill.customerDue!,
                    due: true,
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (saved) ...[
          AppButton(
            label: 'Sale Details',
            icon: LucideIcons.receiptText,
            style: AppButtonStyle.secondary,
            fullWidth: true,
            onPressed: () => openBillDetails(context, bill.id),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        AppButton(
          label: saved ? 'Agli Sale' : 'Band Karein',
          icon: saved ? LucideIcons.plus : LucideIcons.check,
          fullWidth: true,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}
