import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/bill.dart';
import 'bill_line_form.dart';
import '../../../../core/widgets/app_amount_row.dart';

class BillCorrectionForm extends StatefulWidget {
  const BillCorrectionForm({super.key, required this.bill});
  final BillReceipt bill;
  @override
  State<BillCorrectionForm> createState() => _BillCorrectionFormState();
}

class _BillCorrectionFormState extends State<BillCorrectionForm> {
  late final _lines = [...widget.bill.lines];
  int get _discount => widget.bill.discount;
  int get _total => _subtotal - _discount;
  int get _paid => widget.bill.summary.paid;
  int get _subtotal => _lines.fold<int>(0, (sum, line) => sum + line.total);

  Future<void> _edit(int index) async {
    final line = await showAppBottomSheet<BillLine>(
      context,
      title: 'Maal Edit Karein',
      builder: (_) => BillLineForm(line: _lines[index]),
    );
    if (line != null && mounted) {
      setState(() => _lines[index] = line);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final excess = _total < _paid;
    final changed = List.generate(
      _lines.length,
      (i) =>
          _lines[i].quantity != widget.bill.lines[i].quantity ||
          _lines[i].rate != widget.bill.lines[i].rate,
    ).any((value) => value);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(LucideIcons.receiptText, color: colors.primary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                widget.bill.summary.number,
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.info, color: colors.primary, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Quantity ya rate edit karein. Pehle se wasool raqam change nahi hogi.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text('Maal ki details', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        for (var i = 0; i < _lines.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Card(
              margin: EdgeInsets.zero,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _edit(i),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            LucideIcons.package,
                            color: colors.primary,
                            size: 20,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              _lines[i].product.name,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Maal edit karein',
                            icon: const Icon(LucideIcons.pencil, size: 20),
                            onPressed: () => _edit(i),
                          ),
                        ],
                      ),
                      AppAmountRow(
                        label:
                            '${_lines[i].quantityText} ${_lines[i].product.unit} × Rs. ${Money.format(_lines[i].rate)}',
                        amount: _lines[i].total,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Updated hisaab', style: theme.textTheme.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                AppAmountRow(
                  label: 'Purana total',
                  amount: widget.bill.summary.total,
                ),
                if (_discount > 0)
                  AppAmountRow(label: 'Existing discount', amount: _discount),
                const Divider(height: 24),
                AppAmountRow(label: 'Naya total', amount: _total, strong: true),
                AppAmountRow(label: 'Pehle se wasool', amount: _paid),
                const SizedBox(height: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: excess || _total > _paid
                        ? colors.errorContainer
                        : colors.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: AppAmountRow(
                    label: excess ? 'Extra wasool' : 'Baqi udhaar',
                    amount: excess ? _paid - _total : _total - _paid,
                    strong: true,
                    color: excess || _total > _paid
                        ? colors.error
                        : colors.primary,
                  ),
                ),
                if (excess) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Is correction ke liye refund ya advance settlement zaroori hai.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Correction Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: !changed || _total <= 0 || excess
              ? null
              : () {
                  Navigator.pop(
                    context,
                    BillCorrection(
                      List.of(_lines),
                      _discount,
                      _paid,
                      widget.bill.version,
                    ),
                  );
                },
        ),
      ],
    );
  }
}
