import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';

class KhataNonCashForm extends StatefulWidget {
  const KhataNonCashForm({
    super.key,
    required this.opening,
    required this.maximum,
  });
  final bool opening;
  final int maximum;
  @override
  State<KhataNonCashForm> createState() => _NonCashFormState();
}

class _NonCashFormState extends State<KhataNonCashForm> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.opening ? '' : Money.format(widget.maximum),
  );
  bool _advance = false;
  @override
  void dispose() {
    _amount.dispose();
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
          widget.opening
              ? 'Pehle se baqi raqam ya advance darj karein.'
              : 'Advance ko baqi hisaab mein adjust karein.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        if (widget.opening) ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Baqi hisaab')),
              ButtonSegment(value: true, label: Text('Advance')),
            ],
            selected: {_advance},
            onSelectionChanged: (v) => setState(() => _advance = v.first),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        AppTextField(
          label: 'Raqam (Rs.)',
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            try {
              final amount = Money.parse(v ?? '');
              return amount <= 0 || (!widget.opening && amount > widget.maximum)
                  ? 'Sahi raqam likhein.'
                  : null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(context, (
                amount: Money.parse(_amount.text),
                advance: _advance,
              ));
            }
          },
        ),
      ],
    ),
  );
}
