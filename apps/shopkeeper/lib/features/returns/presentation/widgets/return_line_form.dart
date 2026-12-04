import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../billing/models/bill.dart';
import '../../models/return_record.dart';
import '../../models/return_quantity.dart';

class ReturnLineForm extends StatefulWidget {
  const ReturnLineForm({super.key, required this.item, this.initialQuantity});
  final ReturnableItem item;
  final int? initialQuantity;
  @override
  State<ReturnLineForm> createState() => _ReturnLineFormState();
}

class _ReturnLineFormState extends State<ReturnLineForm> {
  late final _qty = TextEditingController(
    text: formatReturnQuantity(widget.initialQuantity ?? widget.item.quantity),
  );

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    int? quantity, amount;
    try {
      quantity = BillLine.parseQuantity(_qty.text);
      amount = item.amountFor(quantity);
    } on FormatException {
      amount = null;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(item.name, style: Theme.of(context).textTheme.titleMedium),
        Text('Available: ${formatReturnQuantity(item.quantity)} ${item.unit}'),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final choice in [
              (label: 'Poori', value: item.quantity),
              (label: 'Aadhi', value: item.quantity ~/ 2),
            ])
              if (choice.value > 0)
                ChoiceChip(
                  label: Text(choice.label),
                  selected: quantity == choice.value,
                  onSelected: (_) => setState(() {
                    _qty.text = formatReturnQuantity(choice.value);
                  }),
                ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        AppTextField(
          label: 'Wapsi ki tadaad (custom)',
          controller: _qty,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        if (amount != null)
          AppAmountRow(
            label: 'Discount ke baad wapsi',
            amount: amount,
            strong: true,
          )
        else
          const Text('Available quantity ke andar tadaad likhein.'),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: widget.initialQuantity == null ? 'Add Karein' : 'Update Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: amount == null
              ? null
              : () => Navigator.pop(
                  context,
                  ReturnLine(item.id, item.name, item.unit, quantity!, amount!),
                ),
        ),
      ],
    );
  }
}
