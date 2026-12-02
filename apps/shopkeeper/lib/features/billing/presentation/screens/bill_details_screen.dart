import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../data/billing_repository.dart';
import '../../models/bill.dart';

final billReceiptProvider = FutureProvider.autoDispose
    .family<BillReceipt, String>(
      (ref, id) => ref.watch(billingRepositoryProvider).receipt(id),
    );

Future<void> openBillDetails(BuildContext context, String id) => Navigator.of(
  context,
  rootNavigator: true,
).push<void>(MaterialPageRoute(builder: (_) => BillDetailsScreen(billId: id)));

class BillDetailsScreen extends ConsumerWidget {
  const BillDetailsScreen({super.key, required this.billId});
  final String billId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipt = ref.watch(billReceiptProvider(billId));
    return Scaffold(
      appBar: AppBar(title: const Text('Bill Details')),
      body: SafeArea(
        child: receipt.when(
          loading: () => const AppLoading(),
          error: (_, _) => AppErrorState(
            message: 'Bill load nahi hua.',
            onRetry: () => ref.invalidate(billReceiptProvider(billId)),
          ),
          data: (bill) => _ReceiptContent(bill: bill),
        ),
      ),
    );
  }
}

class _ReceiptContent extends StatelessWidget {
  const _ReceiptContent({required this.bill});
  final BillReceipt bill;

  Widget _amount(
    BuildContext context,
    String label,
    int amount, {
    bool strong = false,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: strong ? theme.textTheme.titleMedium : null,
            ),
          ),
          Text(
            'Rs. ${Money.format(amount)}',
            style: strong
                ? theme.textTheme.titleLarge
                : theme.textTheme.titleSmall,
          ),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Future<void> _copy(BuildContext context) async {
    final s = bill.summary;
    final text = StringBuffer()
      ..writeln(bill.shop)
      ..writeln('Bill: ${s.number}')
      ..writeln(s.date);
    if (s.customer.isNotEmpty) {
      text.writeln('Customer: ${s.customer}');
    }
    for (final line in bill.lines) {
      text.writeln(
        '${line.product.name} | ${line.quantityText} ${line.product.unit} × Rs. ${Money.format(line.rate)} = Rs. ${Money.format(line.total)}',
      );
    }
    text
      ..writeln('Subtotal: Rs. ${Money.format(bill.subtotal)}')
      ..writeln('Discount: Rs. ${Money.format(bill.discount)}')
      ..writeln('Total: Rs. ${Money.format(s.total)}')
      ..writeln('Wasool: Rs. ${Money.format(s.paid)}')
      ..writeln('Baqi udhaar: Rs. ${Money.format(s.due)}');
    try {
      await Clipboard.setData(ClipboardData(text: text.toString()));
      if (context.mounted) {
        showAppMessage(context, 'Bill copy ho gaya.');
      }
    } catch (_) {
      if (context.mounted) {
        showAppMessage(context, 'Bill copy nahi hua.', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = bill.summary;
    final status = s.due == 0
        ? 'Paid'
        : s.paid == 0
        ? 'Udhaar'
        : 'Partial';
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        _card([
          Row(
            children: [
              Expanded(
                child: Text(s.number, style: theme.textTheme.titleLarge),
              ),
              Text(
                status,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: s.due > 0
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(s.date, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.md),
          Text(
            s.customer.isEmpty ? 'Cash customer' : s.customer,
            style: theme.textTheme.titleMedium,
          ),
          if (bill.phone.isNotEmpty) Text(bill.phone),
          Text('Worker: ${bill.worker}', style: theme.textTheme.bodySmall),
        ]),
        const SizedBox(height: AppSpacing.md),
        _card([
          Text('Maal ki details', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.md),
          for (final line in bill.lines) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.product.name,
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        '${line.quantityText} ${line.product.unit} × Rs. ${Money.format(line.rate)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  'Rs. ${Money.format(line.total)}',
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          const Divider(),
          const SizedBox(height: AppSpacing.sm),
          _amount(context, 'Subtotal', bill.subtotal),
          if (bill.discount > 0) _amount(context, 'Discount', bill.discount),
          _amount(context, 'Kul raqam', s.total, strong: true),
        ]),
        const SizedBox(height: AppSpacing.md),
        _card([
          Text('Payment details', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          for (final payment in bill.payments)
            _amount(
              context,
              payment.status == 'confirmed'
                  ? payment.account
                  : '${payment.account} (${payment.status})',
              payment.amount,
            ),
          const Divider(),
          _amount(context, 'Wasool', s.paid),
          _amount(context, 'Baqi udhaar', s.due, strong: true),
        ]),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Bill Copy Karein',
          icon: LucideIcons.copy,
          fullWidth: true,
          onPressed: () => _copy(context),
        ),
      ],
    );
  }
}
