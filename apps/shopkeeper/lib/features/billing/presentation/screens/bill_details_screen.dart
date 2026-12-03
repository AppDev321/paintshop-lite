import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:printing/printing.dart';
import 'package:file_selector/file_selector.dart';
import 'package:pdf/pdf.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, debugPrint, debugPrintStack;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, MissingPluginException, PlatformException;

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/billing_controller.dart';
import '../../data/bill_pdf.dart';
import '../../models/bill.dart';
import '../widgets/bill_status_chip.dart';
import '../widgets/bill_correction_form.dart';
import '../../../../core/widgets/app_amount_row.dart';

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
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    var stage = 'PDF generation';
    try {
      final bytes = await BillPdf.build(bill);
      if (!mounted) {
        return;
      }
      if (action == 'print') {
        stage = 'Print service';
        await Printing.layoutPdf(
          name: BillPdf.filename(bill),
          format: PdfPageFormat.a5,
          onLayout: (format) => BillPdf.build(bill, format: format),
        );
      } else if (action == 'share') {
        stage = 'Share service';
        await Printing.sharePdf(bytes: bytes, filename: BillPdf.filename(bill));
      } else {
        stage = 'File save';
        final location = await getSaveLocation(
          suggestedName: BillPdf.filename(bill),
        );
        if (location == null) {
          return;
        }
        await XFile.fromData(
          bytes,
          mimeType: 'application/pdf',
          name: BillPdf.filename(bill),
        ).saveTo(location.path);
        if (mounted) {
          showAppMessage(context, 'PDF save ho gayi.');
        }
      }
    } catch (error, stack) {
      debugPrint('Bill export failed ($stage): ${error.runtimeType}');
      if (error is PlatformException) {
        debugPrint('Bill export platform error: ${error.code}');
      }
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        final message = error is MissingPluginException
            ? 'Printing plugin load nahi hua. App ko full rebuild karein.'
            : '$stage mein masla hai. (${error is PlatformException ? error.code : error.runtimeType})';
        showAppMessage(context, message, isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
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
        ? const Color(0xFF92400E)
        : const Color(0xFFB91C1C);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: amount == 0
            ? Theme.of(context).colorScheme.primaryContainer
            : warning
            ? const Color(0xFFFFF4E5)
            : const Color(0xFFFDECEC),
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
    final s = bill.summary;
    final text = StringBuffer()
      ..writeln(bill.shop)
      ..writeln('Receipt: ${s.number}')
      ..writeln(billDateTime(s));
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
        showAppMessage(context, 'Receipt copy ho gaya.');
      }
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
          const Divider(),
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
                  'Payment details',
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
          const Divider(),
          _amount(context, 'Is sale ki payment', s.paid),
          const SizedBox(height: AppSpacing.sm),
          if (s.due > 0)
            _highlight(context, 'Is sale ka baqi', s.due, warning: false)
          else
            _highlight(context, 'Is sale ka baqi', 0, warning: false),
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
            const Divider(),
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
