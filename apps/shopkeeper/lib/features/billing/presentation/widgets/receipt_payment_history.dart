import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/shop_date_time.dart';
import '../../models/bill.dart';
import 'receipt_section.dart';

class ReceiptPaymentHistory extends StatelessWidget {
  const ReceiptPaymentHistory({super.key, required this.bill});

  final BillReceipt bill;

  @override
  Widget build(BuildContext context) => ReceiptHistorySection(
    title: 'Payment ki tafseel',
    icon: LucideIcons.wallet,
    summary:
        'Refund ke baad wasooli: Rs. ${Money.format(bill.netBillReceived)}',
    status: '${bill.payments.length} entries',
    children: () => [
      for (final payment in bill.payments) _PaymentCard(payment: payment),
      if (bill.returnRefund > 0)
        receiptHistoryPanel(context, [
          receiptChip(context, 'Maal wapsi refund', color: AppColors.errorText),
          const SizedBox(height: AppSpacing.xs),
          receiptAmountTable(context, [('Refund diya', bill.returnRefund)]),
        ]),
      receiptHistoryPanel(context, [
        receiptAmountTable(context, [
          ('Refund ke baad wasooli', bill.netBillReceived),
        ]),
      ]),
    ],
  );
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({required this.payment});

  final ReceiptPayment payment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final confirmed = payment.status == 'confirmed';
    final refund =
        payment.amount < 0 && payment.method.endsWith(' - Correction refund');
    final recovery = payment.method.endsWith(' - Purana udhar');
    final method = payment.method.split(' - ').first;
    final tone = !confirmed
        ? theme.colorScheme.onSurfaceVariant
        : refund
        ? AppColors.errorText
        : AppColors.successText;
    final title = refund
        ? 'Correction refund'
        : recovery
        ? 'Purana udhar ki wasooli'
        : 'Bill payment';
    return receiptHistoryPanel(context, [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              'Rs. ${Money.format(refund ? payment.amount.abs() : payment.amount)}',
              textAlign: TextAlign.end,
              style: theme.textTheme.titleSmall?.copyWith(color: tone),
            ),
          ),
        ],
      ),
      if (payment.createdAt != null) ...[
        const SizedBox(height: AppSpacing.xs),
        Text(shopDateTime(payment.createdAt), style: theme.textTheme.bodySmall),
      ],
      const SizedBox(height: AppSpacing.xs),
      Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          receiptChip(
            context,
            method,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          receiptChip(
            context,
            confirmed
                ? refund
                      ? 'Refund diya'
                      : 'Wasool hua'
                : payment.status == 'cancelled'
                ? 'Cancel'
                : payment.status,
            color: tone,
          ),
        ],
      ),
    ]);
  }
}
