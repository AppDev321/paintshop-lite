import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/bill.dart';
import 'bill_line_form.dart';

class BillCorrectionForm extends StatefulWidget {
  const BillCorrectionForm({super.key, required this.bill});
  final BillReceipt bill;
  @override
  State<BillCorrectionForm> createState() => _BillCorrectionFormState();
}

class _BillCorrectionFormState extends State<BillCorrectionForm> {
  late final _lines = [...widget.bill.lines];
  late final _discount = TextEditingController(
    text: Money.format(widget.bill.discount),
  );
  final _form = GlobalKey<FormState>();
  int get _subtotal => _lines.fold<int>(0, (sum, line) => sum + line.total);
  @override
  void dispose() {
    _discount.dispose();
    super.dispose();
  }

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
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.bill.summary.number,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: AppSpacing.sm),
        const Text('Wasool raqam change nahi hogi.'),
        for (var i = 0; i < _lines.length; i++)
          ListTile(
            title: Text(_lines[i].product.name),
            subtitle: Text(
              '${_lines[i].quantityText} × Rs. ${Money.format(_lines[i].rate)}',
            ),
            trailing: const Icon(LucideIcons.pencil),
            onTap: () => _edit(i),
          ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Discount',
          controller: _discount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            try {
              final discount = Money.parse(v ?? '');
              return discount >= _subtotal ||
                      _subtotal - discount < widget.bill.summary.paid
                  ? 'Raqam check karein.'
                  : null;
            } on FormatException {
              return 'Sahi discount likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        Text('Subtotal: Rs. ${Money.format(_subtotal)}'),
        Text('Wasool: Rs. ${Money.format(widget.bill.summary.paid)}'),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Correction Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(
                context,
                BillCorrection(
                  List.of(_lines),
                  Money.parse(_discount.text),
                  widget.bill.summary.paid,
                  widget.bill.version,
                ),
              );
            }
          },
        ),
      ],
    ),
  );
}
