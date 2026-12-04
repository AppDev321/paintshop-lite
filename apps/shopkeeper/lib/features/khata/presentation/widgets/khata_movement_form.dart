import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/models/lite_payment.dart';

typedef KhataFormValue = ({int amount, PaymentMethod method, String notes});

class KhataMovementForm extends StatefulWidget {
  const KhataMovementForm({super.key, this.previousDue = false, this.maximum});
  final bool previousDue;
  final int? maximum;

  @override
  State<KhataMovementForm> createState() => _KhataMovementFormState();
}

class _KhataMovementFormState extends State<KhataMovementForm> {
  final _key = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _key,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.maximum != null) ...[
          Text(
            'Baqi raqam: Rs. ${Money.format(widget.maximum!)}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        AppTextField(
          label: 'Raqam (Rs.)',
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (value) {
            try {
              final amount = Money.parse(value ?? '');
              if (amount > 0 &&
                  amount <= 99999999999 &&
                  (widget.maximum == null || amount <= widget.maximum!)) {
                return null;
              }
            } on FormatException catch (error) {
              return error.message;
            }
            return 'Sahi raqam likhein.';
          },
        ),
        if (!widget.previousDue) ...[
          const SizedBox(height: AppSpacing.md),
          const Text('Payment ka tareeqa'),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              ChoiceChip(
                label: const Text('Cash'),
                selected: _method == PaymentMethod.cash,
                onSelected: (_) => setState(() => _method = PaymentMethod.cash),
              ),
              ChoiceChip(
                label: const Text('Online'),
                selected: _method == PaymentMethod.online,
                onSelected: (_) =>
                    setState(() => _method = PaymentMethod.online),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        AppTextField(label: 'Note (optional)', controller: _notes),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: () {
            if (!_key.currentState!.validate()) return;
            Navigator.pop<KhataFormValue>(context, (
              amount: Money.parse(_amount.text),
              method: _method,
              notes: _notes.text.trim(),
            ));
          },
        ),
      ],
    ),
  );
}
