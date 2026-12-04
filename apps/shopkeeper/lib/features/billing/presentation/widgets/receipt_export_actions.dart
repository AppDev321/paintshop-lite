import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/bill.dart';
import '../../use_cases/bill_export.dart';

class ReceiptExportActions extends StatefulWidget {
  const ReceiptExportActions({super.key, required this.bill});

  final BillReceipt bill;

  @override
  State<ReceiptExportActions> createState() => _ReceiptExportActionsState();
}

class _ReceiptExportActionsState extends State<ReceiptExportActions> {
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
