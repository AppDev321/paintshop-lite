import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/models/bill.dart';
import '../../models/khata.dart';

class KhataMovementForm extends StatefulWidget {
  const KhataMovementForm({
    super.key,
    required this.accounts,
    required this.advance,
    required this.maximum,
    this.painter = false,
  });
  final List<BillAccount> accounts;
  final bool advance;
  final bool painter;
  final int maximum;
  @override
  State<KhataMovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends State<KhataMovementForm> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.advance ? '' : Money.format(widget.maximum),
  );
  final _notes = TextEditingController();
  late String? _account =
      widget.accounts.where((a) => a.defaultCash).firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.painter
              ? 'Painter ko raqam dein'
              : 'Customer se raqam wasool karein',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (!widget.advance) ...[
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Baqi hisaab: Rs. ${Money.format(widget.maximum)}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        AppTextField(
          label: 'Raqam (Rs.)',
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            try {
              final n = Money.parse(v ?? '');
              return n <= 0 || (!widget.advance && n > widget.maximum)
                  ? 'Sahi raqam likhein.'
                  : null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppSelectionField(
          label: widget.painter
              ? 'Raqam kis account se dein?'
              : 'Raqam kis account mein aayi?',
          value: _account,
          options: widget.accounts
              .map((a) => AppSelectionOption(a.id, a.name))
              .toList(),
          onChanged: (v) => setState(() => _account = v),
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(label: 'Note (zaroori nahi)', controller: _notes),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _account == null
              ? null
              : () {
                  if (_form.currentState!.validate()) {
                    Navigator.pop(
                      context,
                      KhataMovement(
                        _account!,
                        Money.parse(_amount.text),
                        widget.advance,
                        _notes.text,
                      ),
                    );
                  }
                },
        ),
      ],
    ),
  );
}
