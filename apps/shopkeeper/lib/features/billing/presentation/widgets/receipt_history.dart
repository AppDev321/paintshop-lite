import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/bill.dart';
import 'receipt_section.dart';
import 'receipt_correction_history.dart';
import 'receipt_payment_history.dart';
import 'receipt_return_history.dart';

class ReceiptHistory extends StatelessWidget {
  const ReceiptHistory({super.key, required this.bill});

  final BillReceipt bill;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ReceiptPaymentHistory(bill: bill),
      if (bill.customerCurrentDue != null) ...[
        const SizedBox(height: AppSpacing.sm),
        _CustomerHistory(bill: bill),
      ],
      if (bill.commissions.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.sm),
        _CommissionHistory(bill: bill),
      ],
      if (bill.corrections.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.sm),
        ReceiptCorrectionHistory(corrections: bill.corrections),
      ],
      if (bill.returns.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.sm),
        ReceiptReturnHistory(bill: bill),
      ],
    ],
  );
}

class _CustomerHistory extends StatelessWidget {
  const _CustomerHistory({required this.bill});

  final BillReceipt bill;

  @override
  Widget build(BuildContext context) {
    final due = bill.customerCurrentDue!;
    final tone = due == 0 ? AppColors.successText
        : due > 0 ? AppColors.errorText : AppColors.warningText;
    return ReceiptHistorySection(
      title: 'Customer khata',
      icon: LucideIcons.userRound,
      summary: 'Kul udhar: Rs. ${Money.format(due)}',
      status: due == 0 ? 'Hisaab clear' : due > 0 ? 'Wasool karna hai' : 'Balance check',
      color: tone,
      children: () => [
        receiptHistoryPanel(context, [
          receiptAmountTable(context, [
            if (bill.summary.previousDue != null)
              ('Sale se pehle udhar', bill.summary.previousDue!),
            if (bill.summary.oldRecovery > 0)
              ('Purana udhar wasooli', bill.summary.oldRecovery),
          ]),
          ReportMetrics(items: [
            ReportMetric('Customer ka kul baqi udhar', due, color: tone),
          ]),
          const SizedBox(height: AppSpacing.xs),
          Text('Is mein customer ke tamam bills aur wasooli shamil hain.',
              style: Theme.of(context).textTheme.bodySmall),
        ]),
      ],
    );
  }
}

class _CommissionHistory extends StatelessWidget {
  const _CommissionHistory({required this.bill});

  final BillReceipt bill;

  @override
  Widget build(BuildContext context) {
    final total = bill.commissions.fold<int>(0, (sum, c) => sum + c.amount);
    return ReceiptHistorySection(
      title: 'Painter commission',
      icon: LucideIcons.paintbrush,
      summary: 'Rs. ${Money.format(total)}',
      status: '${bill.commissions.length} entries',
      children: () => [
        receiptHistoryPanel(context, [
          receiptAmountTable(context, [
            for (final commission in bill.commissions)
              (commission.name, commission.amount),
          ]),
          const SizedBox(height: AppSpacing.xs),
          ReportMetrics(items: [
            ReportMetric('Is bill ki kul commission', total),
          ]),
        ]),
      ],
    );
  }
}
