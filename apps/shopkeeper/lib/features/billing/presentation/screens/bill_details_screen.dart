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

  Widget _correctionItem(ReceiptCorrectionItem item) => Align(
    alignment:Alignment.centerLeft,
    child:Text('${item.name}: ${receiptQuantity(item.quantity)} ${item.unit} x Rs. ${Money.format(item.rate)}'),
  );

  List<Widget> _returnedQuantities() {
    final quantities = <String,int>{};
    final items = <String,ReceiptReturnedItem>{};
    for (final returned in bill.returns) {
      for (final item in returned.items) {
        items[item.id] = item;
        quantities.update(item.id,(n)=>n+item.quantity,ifAbsent:()=>item.quantity);
      }
    }
    return [
      for (final item in items.values)
        Padding(
          padding:const EdgeInsets.only(bottom:AppSpacing.sm),
          child:Text('${item.name}: ${receiptQuantity(item.sold)} ${item.unit} sale, '
            '${receiptQuantity(quantities[item.id]!)} wapis, '
            '${receiptQuantity(item.sold-quantities[item.id]!)} baqi'),
        ),
    ];
  }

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
          if (s.customerPhone.isNotEmpty) Text(s.customerPhone),
          Text('Worker: ${bill.worker}', style: theme.textTheme.bodySmall),
          if (bill.returns.isNotEmpty)
            Text('Maal wapsi darj hai', style: TextStyle(color:theme.colorScheme.primary,fontWeight:FontWeight.w600)),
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
          if (bill.returns.isNotEmpty) const Text('Yeh maal wapsi se pehle ki sale hai.'),
        ]),
        if (bill.corrections.isNotEmpty || bill.returns.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          _card([
            Text('Sale ka updated hisaab', style:theme.textTheme.titleMedium),
            if (bill.corrections.isNotEmpty) ...[
              if (bill.originalTotal != null)
                _amount(context,'Original bill',bill.originalTotal!),
              if (bill.originalTotal == null)
                const Text('Original raqam history mein available nahi.'),
              _amount(context,'Correction ke baad bill',s.total),
            ] else
              _amount(context,'Original bill',s.total),
            if (bill.returns.isNotEmpty) ...[
              _amount(context,'Maal wapsi',-bill.returnedValue),
              if (bill.returnDeduction != 0)
                _amount(context,'Refund mein katoti',bill.returnDeduction),
              _amount(context,'Maal wapsi ka refund',bill.returnRefund),
              if (bill.returnCredit > 0)
                _amount(context,'Udhar mein adjust',bill.returnCredit),
            ],
            _amount(context,'Final sale',bill.finalSale,strong:true),
            if (bill.returns.isNotEmpty) ...[
              _amount(context,'Refund ke baad bill ki wasooli',bill.netBillReceived),
              _amount(context,'Wapsi ke baad bill ka udhar',bill.billDueAfterReturn),
              if (bill.customerCurrentDue != null)
                const Text('Alag se ki gayi wasooli ka current balance customer khata mein dekhein.'),
              const SizedBox(height:AppSpacing.sm),
              ..._returnedQuantities(),
              const Text('Maal wapsi ke baad sale correction available nahi.'),
            ],
          ]),
        ],
        if (bill.corrections.isNotEmpty) ...[
          const SizedBox(height:AppSpacing.md),
          _card([
            ExpansionTile(
              tilePadding:EdgeInsets.zero,
              title:Text('Sale Correction History (${bill.corrections.length})'),
              children:[
                for (final correction in bill.corrections) ...[
                  const Divider(),
                  Align(alignment:Alignment.centerLeft,child:Text(correction.date)),
                  if(correction.beforeTotal!=null)
                    _amount(context,'Pehle',correction.beforeTotal!),
                  if(correction.afterTotal!=null)
                    _amount(context,'Baad mein',correction.afterTotal!),
                  if(correction.beforeItems.isNotEmpty) ...[
                    const Align(alignment:Alignment.centerLeft,child:Text('Pehle ka maal')),
                    for(final item in correction.beforeItems) _correctionItem(item),
                  ],
                  if(correction.afterItems.isNotEmpty) ...[
                    const Align(alignment:Alignment.centerLeft,child:Text('Updated maal')),
                    for(final item in correction.afterItems) _correctionItem(item),
                  ],
                  if(correction.additional>0) _amount(context,'Mazeed wasool',correction.additional),
                  if(correction.refund>0) _amount(context,'Correction refund',correction.refund),
                  if(correction.reason.isNotEmpty) Text(correction.reason),
                ],
              ],
            ),
          ]),
        ],
        if (bill.returns.isNotEmpty) ...[
          const SizedBox(height:AppSpacing.md),
          _card([
            ExpansionTile(
              tilePadding:EdgeInsets.zero,
              title:Text('Maal Wapsi History (${bill.returns.length})'),
              initiallyExpanded:true,
              children:[
                for(final returned in bill.returns) ...[
                  const Divider(),
                  Align(alignment:Alignment.centerLeft,child:Text(returned.reference,style:theme.textTheme.titleSmall)),
                  Align(alignment:Alignment.centerLeft,child:Text(returned.date)),
                  for(final item in returned.items)
                    ListTile(contentPadding:EdgeInsets.zero,title:Text(item.name),
                      subtitle:Text('${receiptQuantity(item.quantity)} ${item.unit} wapis'),
                      trailing:Text('Rs. ${Money.format(item.amount)}')),
                  _amount(context,'Kul wapsi',returned.total),
                  _amount(context,'Refund diya',returned.refund),
                  if(returned.credit>0) _amount(context,'Udhar adjust',returned.credit),
                  if(returned.deduction!=0) _amount(context,'Refund mein katoti',returned.deduction),
                  if(returned.reason.isNotEmpty) Text(returned.reason),
                ],
              ],
            ),
          ]),
        ],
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
                  ? payment.method
                  : '${payment.method} (${payment.status})',
              payment.amount,
            ),
          const SizedBox(height: AppSpacing.md),
          ReportMetrics(
            items: [
              ReportMetric(bill.returns.isEmpty?'Wasool':'Wapsi se pehle wasool', s.paid, color: theme.colorScheme.primary),
              ReportMetric(
                bill.returns.isEmpty?'Baqi udhaar':'Wapsi se pehle udhar',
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
