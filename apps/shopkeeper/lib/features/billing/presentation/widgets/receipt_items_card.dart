import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../models/bill.dart';
import 'receipt_section.dart';

class ReceiptItemsCard extends StatelessWidget {
  const ReceiptItemsCard({super.key, required this.bill});

  final BillReceipt bill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = bill.summary;
    final returned = <String, int>{};
    final returnedAmounts = <String, int>{};
    for (final record in bill.returns) {
      for (final item in record.items) {
        returned.update(item.id, (n) => n + item.quantity, ifAbsent: () => item.quantity);
        returnedAmounts.update(item.id, (n) => n + item.amount, ifAbsent: () => item.amount);
      }
    }
    return receiptCard([
          Row(children: [
            Expanded(child: Text('Maal aur rate', style: theme.textTheme.titleMedium)),
            receiptChip(context, '${bill.lines.length} items'),
          ]),
          const SizedBox(height: AppSpacing.sm),
          for (final line in bill.lines) ...[
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .45),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(line.product.name, style: theme.textTheme.titleSmall)),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(child: Text('Rs. ${Money.format(line.total)}',
                        textAlign: TextAlign.end, style: theme.textTheme.titleSmall)),
                    ],
                  ),
                  if (line.product.details.isNotEmpty)
                    Text(line.product.details, style: theme.textTheme.bodySmall),
                  Text('${line.quantityText} ${line.product.unit} × Rs. ${Money.format(line.rate)}',
                    style: theme.textTheme.bodySmall),
                  if ((returned[line.itemId] ?? 0) > 0) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(spacing: AppSpacing.xs, runSpacing: AppSpacing.xs, children: [
                      receiptChip(context, 'Wapis: ${receiptQuantity(returned[line.itemId]!)} ${line.product.unit}'),
                      receiptChip(context, 'Baqi: ${receiptQuantity(line.quantity - returned[line.itemId]!)} ${line.product.unit}'),
                    ]),
                    receiptAmountTable(context, [
                      ('Wapsi (discount ke baad)', returnedAmounts[line.itemId]!),
                    ]),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          receiptAmountTable(context, [
            ('Subtotal', bill.subtotal),
            if (bill.discount > 0) ('Discount', -bill.discount),
            if (bill.corrections.isNotEmpty && bill.originalTotal != null)
              ('Original bill', bill.originalTotal!),
            if (bill.corrections.isNotEmpty)
              ('Correction ke baad bill', s.total)
            else if (bill.returns.isNotEmpty)
              ('Wapsi se pehle bill', s.total),
            if (bill.returns.isNotEmpty) ...[
              ('Maal wapsi', -bill.returnedValue),
              if (bill.returnDeduction != 0)
                ('Refund mein katoti', bill.returnDeduction),
              if (bill.returnCredit > 0) ('Udhar adjust', bill.returnCredit),
            ],
          ]),
          if (bill.returns.isNotEmpty)
            receiptAmountTable(context, [('Refund diya', bill.returnRefund)]),
        ]);
  }
}
