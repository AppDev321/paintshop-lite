import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/billing_controller.dart';
import '../../use_cases/bill_export.dart';
import '../../models/bill.dart';
import '../widgets/bill_status_chip.dart';
import '../widgets/bill_correction_form.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../../core/widgets/finance_metrics.dart';

final billReceiptProvider = FutureProvider.autoDispose
    .family<BillReceipt, String>(
      (ref, id) => ref.watch(billRecordsControllerProvider).receipt(id),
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
      appBar: AppBar(
        title: const Text('Sale Details'),
        actions: [
          if (receipt.asData != null)
            IconButton(
              tooltip: 'Sale correction',
              icon: const Icon(LucideIcons.pencil),
              onPressed: () async {
                final bill = receipt.asData!.value;
                final input = await showAppBottomSheet<BillCorrection>(
                  context,
                  title: 'Sale Correction',
                  builder: (_) => BillCorrectionForm(bill: bill),
                );
                if (input == null || !context.mounted) {
                  return;
                }
                try {
                  await runAppProgress<bool>(
                    context,
                    message: 'Sale update ho rahi hai...',
                    action: () async {
                      await ref
                          .read(billRecordsControllerProvider)
                          .correctBill(billId, input);
                      return true;
                    },
                  );
                  if (context.mounted) {
                    ref.invalidate(billReceiptProvider(billId));
                  }
                } catch (error) {
                  if (context.mounted) {
                    showAppMessage(
                      context,
                      error is StateError
                          ? error.message.toString()
                          : error is FormatException
                          ? error.message
                          : 'Sale update nahi hui.',
                      isError: true,
                    );
                  }
                }
              },
            ),
        ],
      ),
      body: SafeArea(
        child: receipt.when(
          loading: () => const AppLoading(),
          error: (_, _) => AppErrorState(
            message: 'Sale load nahi hui.',
            onRetry: () => ref.invalidate(billReceiptProvider(billId)),
          ),
          data: (bill) => _ReceiptContent(bill: bill),
        ),
      ),
    );
  }
}

class _ReceiptContent extends StatefulWidget {
  const _ReceiptContent({required this.bill});
  final BillReceipt bill;

  @override
  State<_ReceiptContent> createState() => _ReceiptContentState();
}

class _ReceiptContentState extends State<_ReceiptContent> {
  BillReceipt get bill => widget.bill;
  bool _busy = false;

  Future<void> _export(String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final saved = await BillExport.run(bill, action);
      if (mounted && saved) showAppMessage(context, 'PDF save ho gayi.');
    } catch (error) {
      if (mounted) {
        showAppMessage(
          context,
          error is StateError
              ? error.message.toString()
              : 'PDF export nahi hui.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _amount(
    BuildContext context,
    String label,
    int amount, {
    bool strong = false,
  }) => AppAmountRow(label: label, amount: amount, strong: strong);

  Widget _highlight(
    BuildContext context,
    String label,
    int amount, {
    required bool warning,
  }) {
    final color = amount == 0
        ? Theme.of(context).colorScheme.primary
        : warning
        ? AppColors.warningText
        : AppColors.errorText;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: amount == 0
            ? Theme.of(context).colorScheme.primaryContainer
            : warning
            ? AppColors.warningSurface
            : AppColors.errorSurface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Flexible(
            child: Text(
              'Rs. ${Money.format(amount)}',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: color, fontWeight: FontWeight.w700),
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Future<void> _copy(BuildContext context) async {
    try {
      await BillExport.copy(bill);
      if (context.mounted) showAppMessage(context, 'Receipt copy ho gaya.');
    } catch (_) {
      if (context.mounted) {
        showAppMessage(context, 'Receipt copy nahi hua.', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = bill.summary;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        _card([
          Row(
            children: [
              Expanded(
                child: Text(s.number, style: theme.textTheme.titleLarge),
              ),
              BillStatusChip(bill: s),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(billDateTime(s), style: theme.textTheme.bodySmall),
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
          Row(
            children: [
              Icon(
                LucideIcons.package,
                color: theme.colorScheme.primary,
                size: 20,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Maal ki details',
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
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
          const SizedBox(height: AppSpacing.sm),
          const SizedBox(height: AppSpacing.sm),
          _amount(context, 'Subtotal', bill.subtotal),
          if (bill.discount > 0)
            _highlight(context, 'Discount', bill.discount, warning: true),
          _amount(context, 'Kul raqam', s.total, strong: true),
        ]),
        const SizedBox(height: AppSpacing.md),
        _card([
          Row(
            children: [
              Icon(
                LucideIcons.wallet,
                color: theme.colorScheme.primary,
                size: 20,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Payment ka hisaab',
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final payment in bill.payments)
            _amount(
              context,
              payment.status == 'confirmed'
                  ? payment.account
                  : '${payment.account} (${payment.status})',
              payment.amount,
            ),
          const SizedBox(height: AppSpacing.md),
          ReportMetrics(
            items: [
              ReportMetric('Wasool', s.paid, color: theme.colorScheme.primary),
              ReportMetric(
                'Baqi udhaar',
                s.due,
                color: theme.colorScheme.error,
              ),
            ],
          ),
        ]),
        if (bill.customerCurrentDue != null) ...[
          const SizedBox(height: AppSpacing.md),
          _card([
            Row(
              children: [
                Icon(LucideIcons.wallet, color: theme.colorScheme.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Customer Khata',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (s.previousDue != null)
              _amount(context, 'Sale se pehle udhaar', s.previousDue!),
            if (s.oldRecovery > 0)
              _amount(context, 'Purana udhaar wasooli', s.oldRecovery),
            if (s.advanceApplied > 0)
              _amount(context, 'Advance adjustment', s.advanceApplied),

            const SizedBox(height: AppSpacing.sm),
            _highlight(
              context,
              'Abhi kul baqi udhaar',
              bill.customerCurrentDue!,
              warning: false,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Customer ke tamam sales ka current hisaab',
              style: theme.textTheme.bodySmall,
            ),
          ]),
        ],
        if (bill.commissions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          _card([
            Row(
              children: [
                Icon(LucideIcons.userRound, color: theme.colorScheme.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Painter Commission',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final commission in bill.commissions)
              _amount(context, commission.name, commission.amount),
            const SizedBox(height: AppSpacing.sm),
            _amount(
              context,
              'Kul commission',
              bill.commissions.fold<int>(0, (sum, c) => sum + c.amount),
              strong: true,
            ),
            Text('Sirf shop record ke liye', style: theme.textTheme.bodySmall),
          ]),
        ],
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: AppButton(
                label: 'Print Receipt',
                icon: LucideIcons.printer,
                onPressed: _busy ? null : () => _export('print'),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: AppButton(
                label: 'Share PDF',
                icon: LucideIcons.share2,
                style: AppButtonStyle.secondary,
                onPressed: _busy ? null : () => _export('share'),
              ),
            ),
          ],
        ),
        if (defaultTargetPlatform == TargetPlatform.windows) ...[
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: 'PDF Save Karein',
            icon: LucideIcons.download,
            style: AppButtonStyle.secondary,
            onPressed: _busy ? null : () => _export('save'),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        AppButton(
          style: AppButtonStyle.text,
          label: 'Receipt Copy Karein',
          icon: LucideIcons.copy,
          fullWidth: true,
          onPressed: () => _copy(context),
        ),
      ],
    );
  }
}
