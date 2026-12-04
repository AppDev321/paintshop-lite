import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/shop_date_time.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../models/bill.dart';
import 'receipt_section.dart';
import 'receipt_correction_history.dart';

class ReceiptHistory extends StatelessWidget {
  const ReceiptHistory({super.key, required this.bill});

  final BillReceipt bill;

  Widget _history(String title, List<Widget> Function() children) =>
      ReceiptHistorySection(
        key: ValueKey(title),
        title: title,
        children: children,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = bill.summary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _history('Payment ki tafseel (${bill.payments.length})', () => [
          for (final payment in bill.payments) ...[
            AppAmountRow(
              label: payment.status == 'confirmed' ? payment.method : '${payment.method} (${payment.status})',
              amount: payment.amount,
            ),
            if (payment.createdAt != null)
              Align(alignment: Alignment.centerLeft,
                child: Text(shopDateTime(payment.createdAt), style: theme.textTheme.bodySmall)),
          ],
          if (bill.returnRefund > 0)
            AppAmountRow(label: 'Maal wapsi refund', amount: -bill.returnRefund),
          AppAmountRow(label: 'Is bill ki net wasooli', amount: bill.netBillReceived, strong: true),
        ]),
        if (bill.customerCurrentDue != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _history('Customer khata', () => [
            if (s.previousDue != null)
              AppAmountRow(label: 'Sale se pehle udhar', amount: s.previousDue!),
            if (s.oldRecovery > 0)
              AppAmountRow(label: 'Purana udhar wasooli', amount: s.oldRecovery),
            AppAmountRow(label: 'Ab kul baqi udhar', amount: bill.customerCurrentDue!, strong: true),
          ]),
        ],
        if (bill.commissions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          _history('Painter commission', () => [
            for (final commission in bill.commissions)
              AppAmountRow(label: commission.name, amount: commission.amount),
            AppAmountRow(label: 'Kul commission',
              amount: bill.commissions.fold<int>(0, (sum, c) => sum + c.amount), strong: true),
          ]),
        ],
        if (bill.corrections.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          ReceiptCorrectionHistory(corrections: bill.corrections),
        ],
        if (bill.returns.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          _history('Maal wapsi (${bill.returns.length})', () => [
            for (final record in bill.returns.reversed) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(record.reference, style: theme.textTheme.titleSmall),
              Text(shopDateTime(record.createdAt, businessDate: record.date),
                style: theme.textTheme.bodySmall),
              for (final item in record.items)
                AppAmountRow(label: '${item.name} · ${receiptQuantity(item.quantity)} ${item.unit}',
                  amount: item.amount),
              AppAmountRow(label: 'Kul wapsi', amount: record.total),
              AppAmountRow(label: 'Refund diya', amount: record.refund),
              if (record.credit > 0) AppAmountRow(label: 'Udhar adjust', amount: record.credit),
              if (record.deduction != 0) AppAmountRow(label: 'Katoti', amount: record.deduction),
              if (record.reason.isNotEmpty) Text(record.reason),
            ],
          ]),
        ],
      ],
    );
  }
}
