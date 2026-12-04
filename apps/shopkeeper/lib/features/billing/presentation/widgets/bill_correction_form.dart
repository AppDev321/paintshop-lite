import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../models/bill.dart';

typedef BillDiscountCorrection = ({int discount, String reason});

class BillCorrectionForm extends StatefulWidget {
  const BillCorrectionForm({super.key, required this.bill});
  final BillReceipt bill;
  @override
  State<BillCorrectionForm> createState() => _BillCorrectionFormState();
}

class _BillCorrectionFormState extends State<BillCorrectionForm> {
  late final _discount = TextEditingController(
    text: Money.format(widget.bill.discount),
  );
  final _reason = TextEditingController();

  @override
  void dispose() {
    _discount.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    int? discount;
    try {
      discount = Money.parse(_discount.text);
    } on FormatException {
      discount = null;
    }
    final b = widget.bill;
    final total = discount == null ? null : b.subtotal - discount;
    final valid =
        total != null && total >= b.summary.paid && discount != b.discount;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(b.summary.number, style: Theme.of(context).textTheme.titleMedium),
        AppAmountRow(label: 'Subtotal', amount: b.subtotal),
        AppAmountRow(label: 'Pehle se wasool', amount: b.summary.paid),
        AppTextField(
          label: 'Discount (Rs.)',
          controller: _discount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        if (total != null)
          AppAmountRow(label: 'Naya total', amount: total, strong: true),
        if (total != null && total < b.summary.paid)
          const Text(
            'Pehle se wasool raqam se kam total ke liye refund zaroori hai.',
          ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(label: 'Wajah (optional)', controller: _reason),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Correction Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: valid
              ? () => Navigator.pop<BillDiscountCorrection>(context, (
                  discount: discount!,
                  reason: _reason.text.trim(),
                ))
              : null,
        ),
      ],
    );
  }
}
