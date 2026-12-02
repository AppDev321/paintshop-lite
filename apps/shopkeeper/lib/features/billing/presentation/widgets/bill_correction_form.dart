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
  Widget build(BuildContext context) => Column(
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
      Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Purana total: Rs. ${Money.format(widget.bill.summary.total)}',
              ),
              if (_discount > 0)
                Text('Existing discount: Rs. ${Money.format(_discount)}'),
              const Divider(),
              Text(
                'Naya total: Rs. ${Money.format(_total)}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text('Wasool: Rs. ${Money.format(_paid)}'),
              if (_total >= _paid)
                Text('Baqi: Rs. ${Money.format(_total - _paid)}'),
              if (_total < _paid)
                Text(
                  'Rs. ${Money.format(_paid - _total)} extra wasool ho chuke hain. Is correction ke liye refund ya advance settlement zaroori hai.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      AppButton(
        label: 'Correction Save Karein',
        icon: LucideIcons.check,
        fullWidth: true,
        onPressed: _total <= 0 || _total < _paid
            ? null
            : () {
                Navigator.pop(
                  context,
                  BillCorrection(
                    List.of(_lines),
                    _discount,
                    widget.bill.summary.paid,
                    widget.bill.version,
                  ),
                );
              },
      ),
    ],
  );
}
