import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/shop_date_time.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/bill.dart';
import 'receipt_section.dart';

class ReceiptReturnHistory extends StatelessWidget {
  const ReceiptReturnHistory({super.key, required this.bill});

  final BillReceipt bill;

  @override
  Widget build(BuildContext context) => ReceiptHistorySection(
    title: 'Maal wapsi',
    icon: LucideIcons.undo2,
    summary: 'Rs. ${Money.format(bill.returnedValue)}',
    status: '${bill.returns.length} wapsi',
    children: () => [
      for (final record in bill.returns.reversed)
        _ReturnCard(record: record),
    ],
  );
}

class _ReturnCard extends StatelessWidget {
  const _ReturnCard({required this.record});

  final ReceiptReturn record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return receiptHistoryPanel(context, [
      Text(record.reference, style: theme.textTheme.titleSmall),
      const SizedBox(height: AppSpacing.xs),
      Text(shopDateTime(record.createdAt, businessDate: record.date),
          style: theme.textTheme.bodySmall),
      const SizedBox(height: AppSpacing.sm),
      Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          if (record.refund > 0)
            receiptChip(context, 'Refund diya', color: AppColors.errorText),
          if (record.credit > 0)
            receiptChip(context, 'Udhar adjust', color: AppColors.successText),
          if (record.deduction != 0)
            receiptChip(context, 'Katoti', color: AppColors.warningText),
        ],
      ),
      const SizedBox(height: AppSpacing.sm),
      receiptAmountTable(context, [
        for (final item in record.items)
          ('${item.name} · ${receiptQuantity(item.quantity)} ${item.unit}', item.amount),
      ]),
      const SizedBox(height: AppSpacing.sm),
      receiptAmountTable(context, [('Kul wapsi', record.total)]),
      const SizedBox(height: AppSpacing.xs),
      ReportMetrics(items: [
        ReportMetric('Refund diya', record.refund, color: AppColors.errorText),
        if (record.credit > 0)
          ReportMetric('Udhar adjust', record.credit, color: AppColors.successText),
        if (record.deduction != 0)
          ReportMetric('Refund mein katoti', record.deduction, color: AppColors.warningText),
      ]),
      if (record.reason.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.sm),
        Text('Wajah: ${record.reason}', style: theme.textTheme.bodySmall),
      ],
    ]);
  }
}
