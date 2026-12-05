import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../printing/data/thermal_printer.dart';
import '../../../printing/data/thermal_receipt.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/bill.dart';
import '../../use_cases/bill_export.dart';

class ReceiptExportActions extends ConsumerStatefulWidget {
  const ReceiptExportActions({super.key, required this.bill});

  final BillReceipt bill;

  @override
  ConsumerState<ReceiptExportActions> createState() => _ReceiptExportActionsState();
}

class _ReceiptExportActionsState extends ConsumerState<ReceiptExportActions> {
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

  Future<void> _thermal() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final printer = ref.read(thermalPrinterProvider);
      final settings = await printer.load();
      final sent = await printer.printLines(
        ThermalReceipt.lines(bill, settings.widthMm), settings,
        name: 'Receipt ${bill.summary.number}',
      );
      if (mounted && sent) showAppMessage(context, 'Receipt print service ko bhej di.');
    } catch (e) {
      if (mounted) {
        showAppMessage(context,
        e is StateError ? e.message.toString() : 'Thermal print nahi hua.',
        isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppButton(label: 'Thermal Receipt Print', icon: LucideIcons.printer,
        onPressed: _busy ? null : _thermal, fullWidth: true),
      const SizedBox(height: AppSpacing.sm),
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
