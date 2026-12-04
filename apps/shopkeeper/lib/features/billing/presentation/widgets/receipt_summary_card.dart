import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../models/bill.dart';
import '../../../../core/widgets/finance_metrics.dart';
import 'bill_status_chip.dart';
import 'receipt_section.dart';

class ReceiptSummaryCard extends StatelessWidget {
  const ReceiptSummaryCard({super.key, required this.bill});

  final BillReceipt bill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = bill.summary;
    final due = bill.billDueAfterReturn;
    return receiptCard([
          Row(
            children: [
              Expanded(child: Text(s.number, style: theme.textTheme.titleMedium)),
              BillStatusChip(bill: s),
            ],
          ),
          Text(billDateTime(s), style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.md),
          Text(s.customer.isEmpty ? 'Cash customer' : s.customer,
            style: theme.textTheme.titleMedium),
          if (s.customerPhone.isNotEmpty)
            Text(s.customerPhone, style: theme.textTheme.bodySmall),
          Text('Bill banane wala: ${bill.worker}', style: theme.textTheme.bodySmall),
          if (bill.returns.isNotEmpty || bill.corrections.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                if (bill.corrections.isNotEmpty)
                  receiptChip(context, 'Correction: ${bill.corrections.length}'),
                if (bill.returns.isNotEmpty)
                  receiptChip(context, 'Maal wapsi: ${bill.returns.length}'),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Final sale'),
                const SizedBox(height: AppSpacing.xs),
                Text('Rs. ${Money.format(bill.finalSale)}',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onPrimaryContainer,
                  )),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ReportMetrics(items: [
            ReportMetric('Net bill wasooli', bill.netBillReceived,
              color: theme.colorScheme.primary),
            ReportMetric('Bill ka baqi udhar', due, color: theme.colorScheme.error),
          ]),
          if (bill.customerCurrentDue != null) ...[
            const SizedBox(height: AppSpacing.sm),
            receiptAmountTable(context, [('Customer ka kul udhar', bill.customerCurrentDue!)]),
            if (due != bill.customerCurrentDue)
              Text('Khata mein tamam bills aur alag wasooli shamil hain.',
                style: theme.textTheme.bodySmall),
          ],
        ]);
  }
}
