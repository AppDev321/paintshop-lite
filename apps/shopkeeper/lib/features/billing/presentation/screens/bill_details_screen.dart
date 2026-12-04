import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/shop_date_time.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/billing_controller.dart';
import '../../use_cases/bill_export.dart';
import '../../models/bill.dart';
import '../../../products/data/products_repository.dart';
import '../../../dashboard/controllers/dashboard_controller.dart';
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
          if (receipt.asData != null &&
              !receipt.asData!.value.summary.cancelled &&
              receipt.asData!.value.returns.isEmpty)
            IconButton(
              tooltip: 'Sale correction',
              icon: const Icon(LucideIcons.pencil),
              onPressed: () async {
                final bill = receipt.asData!.value;
                final products=ref.read(productsRepositoryProvider);
                final input = await showAppBottomSheet<BillDiscountCorrection>(
                  context,
                  title: 'Sale Correction',
                  heightFactor: .90,
                  builder: (_) => BillCorrectionForm(
                    bill: bill,
                    search:(query)=>products.search(query,activeOnly:true),
                    create:(input)=>products.save(input),
                  ),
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
                          .correctBill(
                            billId,
                            bill.version,
                            input.discount,
                            lines:input.lines,
                            additional:input.additional,
                            refund:input.refund,
                            reason: input.reason,
                          );
                      return true;
                    },
                  );
                  if (context.mounted) {
                    ref.invalidate(billReceiptProvider(billId));
                    ref.invalidate(recentBillsProvider);
                    ref.invalidate(dashboardProvider);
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
          if (receipt.asData != null &&
              !receipt.asData!.value.summary.cancelled &&
              receipt.asData!.value.returns.isEmpty &&
              receipt.asData!.value.summary.paid == 0 &&
              receipt.asData!.value.commissions.isEmpty)
            IconButton(
              tooltip: 'Sale cancel karein',
              icon: const Icon(LucideIcons.x),
              onPressed: () async {
                final bill = receipt.asData!.value;
                final reason = await showAppBottomSheet<String>(
                  context,
                  title: 'Sale Cancel Karein',
                  builder: (_) => const _CancelBillForm(),
                );
                if (reason == null || !context.mounted) return;
                try {
                  await ref
                      .read(billRecordsControllerProvider)
                      .cancelBill(billId, bill.version, reason);
                  if (context.mounted) {
                    ref.invalidate(billReceiptProvider(billId));
                  }
                } catch (e) {
                  if (context.mounted) {
                    showAppMessage(
                      context,
                      BillingController.errorMessage(e),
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

  Widget _card(List<Widget> children) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Widget _detailChip(BuildContext context, String label) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.primary)),
    );
  }

  Widget _amountTable(BuildContext context, List<(String, int)> entries) {
    final theme = Theme.of(context);
    return Table(
      columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(2)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (final entry in entries)
          TableRow(children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Text(entry.$1, style: theme.textTheme.bodySmall),
            ),
            Padding(
              padding: const EdgeInsets.only(left: AppSpacing.sm, top: AppSpacing.xs, bottom: AppSpacing.xs),
              child: Text('Rs. ${Money.format(entry.$2)}',
                textAlign: TextAlign.end, style: theme.textTheme.titleSmall),
            ),
          ]),
      ],
    );
  }

  Widget _correctionItem(ReceiptCorrectionItem item) => Align(
    alignment: Alignment.centerLeft,
    child: Text('${item.name}: ${receiptQuantity(item.quantity)} ${item.unit} × Rs. ${Money.format(item.rate)}'),
  );

  Widget _history(String title, List<Widget> Function() children) =>
      _ReceiptHistorySection(
        key: ValueKey(title),
        title: title,
        children: children,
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
    final returned = <String, int>{};
    final returnedAmounts = <String, int>{};
    for (final record in bill.returns) {
      for (final item in record.items) {
        returned.update(item.id, (n) => n + item.quantity, ifAbsent: () => item.quantity);
        returnedAmounts.update(item.id, (n) => n + item.amount, ifAbsent: () => item.amount);
      }
    }
    final due = bill.billDueAfterReturn;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        _card([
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
                  _detailChip(context, 'Correction: ${bill.corrections.length}'),
                if (bill.returns.isNotEmpty)
                  _detailChip(context, 'Maal wapsi: ${bill.returns.length}'),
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
            _amountTable(context, [('Customer ka kul udhar', bill.customerCurrentDue!)]),
            if (due != bill.customerCurrentDue)
              Text('Khata mein tamam bills aur alag wasooli shamil hain.',
                style: theme.textTheme.bodySmall),
          ],
        ]),
        const SizedBox(height: AppSpacing.sm),
        _card([
          Row(children: [
            Expanded(child: Text('Maal aur rate', style: theme.textTheme.titleMedium)),
            _detailChip(context, '${bill.lines.length} items'),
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
                      _detailChip(context, 'Wapis: ${receiptQuantity(returned[line.itemId]!)} ${line.product.unit}'),
                      _detailChip(context, 'Baqi: ${receiptQuantity(line.quantity - returned[line.itemId]!)} ${line.product.unit}'),
                    ]),
                    _amountTable(context, [
                      ('Wapsi (discount ke baad)', returnedAmounts[line.itemId]!),
                    ]),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          _amountTable(context, [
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
            _amountTable(context, [('Refund diya', bill.returnRefund)]),
        ]),
        const SizedBox(height: AppSpacing.sm),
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
          _history('Sale correction (${bill.corrections.length})', () => [
            for (final correction in bill.corrections.reversed) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(alignment: Alignment.centerLeft, child: Text(correction.date, style: theme.textTheme.titleSmall)),
              if (correction.beforeTotal != null)
                AppAmountRow(label: 'Pehle', amount: correction.beforeTotal!),
              if (correction.afterTotal != null)
                AppAmountRow(label: 'Baad mein', amount: correction.afterTotal!),
              if (correction.beforeItems.isNotEmpty) ...[
                const Align(alignment: Alignment.centerLeft, child: Text('Pehle ka maal')),
                for (final item in correction.beforeItems) _correctionItem(item),
              ],
              if (correction.afterItems.isNotEmpty) ...[
                const Align(alignment: Alignment.centerLeft, child: Text('Updated maal')),
                for (final item in correction.afterItems) _correctionItem(item),
              ],
              if (correction.additional > 0)
                AppAmountRow(label: 'Mazeed wasool', amount: correction.additional),
              if (correction.refund > 0)
                AppAmountRow(label: 'Correction refund', amount: correction.refund),
              if (correction.reason.isNotEmpty) Text(correction.reason),
            ],
          ]),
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
        const SizedBox(height: AppSpacing.md),
        LayoutBuilder(builder: (context, constraints) {
          final print = AppButton(label: 'Print Receipt', icon: LucideIcons.printer,
            onPressed: _busy ? null : () => _export('print'), fullWidth: true);
          final share = AppButton(label: 'Share PDF', icon: LucideIcons.share2,
            style: AppButtonStyle.secondary, onPressed: _busy ? null : () => _export('share'), fullWidth: true);
          return constraints.maxWidth >= 340 * MediaQuery.textScalerOf(context).scale(14) / 14
            ? Row(children: [Expanded(child: print), const SizedBox(width: AppSpacing.sm), Expanded(child: share)])
            : Column(children: [print, const SizedBox(height: AppSpacing.sm), share]);
        }),
        if (defaultTargetPlatform == TargetPlatform.windows) ...[
          const SizedBox(height: AppSpacing.sm),
          AppButton(label: 'PDF Save Karein', icon: LucideIcons.download,
            style: AppButtonStyle.secondary, onPressed: _busy ? null : () => _export('save')),
        ],
        AppButton(style: AppButtonStyle.text, label: 'Receipt Copy Karein', icon: LucideIcons.copy,
          fullWidth: true, onPressed: () => _copy(context)),
      ],
    );
  }
}

class _ReceiptHistorySection extends StatefulWidget {
  const _ReceiptHistorySection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> Function() children;

  @override
  State<_ReceiptHistorySection> createState() => _ReceiptHistorySectionState();
}

class _ReceiptHistorySectionState extends State<_ReceiptHistorySection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: ExpansionTile(
      title: Text(widget.title),
      shape: const Border(),
      collapsedShape: const Border(),
      onExpansionChanged: (value) => setState(() => _expanded = value),
      childrenPadding: const EdgeInsets.fromLTRB(
        AppSpacing.md, 0, AppSpacing.md, AppSpacing.md,
      ),
      children: _expanded ? widget.children() : const [],
    ),
  );
}

class _CancelBillForm extends StatefulWidget {
  const _CancelBillForm();
  @override
  State<_CancelBillForm> createState() => _CancelBillFormState();
}

class _CancelBillFormState extends State<_CancelBillForm> {
  final _reason = TextEditingController();
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Bill cancel ho jayega. Purana record mehfooz rahega.'),
      const SizedBox(height: AppSpacing.md),
      AppTextField(
        label: 'Cancel ki wajah',
        controller: _reason,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: AppSpacing.lg),
      AppButton(
        label: 'Sale Cancel Karein',
        onPressed: _reason.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _reason.text.trim()),
      ),
    ],
  );
}
