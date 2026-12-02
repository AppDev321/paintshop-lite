import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/account.dart';

class AccountForm extends StatefulWidget {
  const AccountForm({super.key});
  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  final name = TextEditingController();
  final amount = TextEditingController(text: '0');
  String category = 'bank';
  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppTextField(controller: name, label: 'Account ka naam'),
      const SizedBox(height: AppSpacing.md),
      AppSelectionField(
        label: 'Account ki qisam',
        value: category,
        options: const [
          AppSelectionOption('bank', 'Bank'),
          AppSelectionOption('wallet', 'JazzCash / Easypaisa'),
        ],
        onChanged: (value) => setState(() => category = value),
      ),
      const SizedBox(height: AppSpacing.md),
      AppTextField(
        controller: amount,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        label: 'Shuru ki raqam',
      ),
      const SizedBox(height: AppSpacing.lg),
      AppButton(
        label: 'Save Karein',
        icon: Icons.check,
        fullWidth: true,
        onPressed: () => Navigator.pop(context, {
          'name': name.text,
          'category': category,
          'amount': amount.text,
        }),
      ),
    ],
  );
}

class TransferForm extends StatefulWidget {
  const TransferForm({super.key, required this.rows});
  final List<Account> rows;
  @override
  State<TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends State<TransferForm> {
  final _form = GlobalKey<FormState>();
  String? from;
  String? to;
  final amount = TextEditingController();
  final notes = TextEditingController();
  bool negative = false;

  bool get _needsConfirmation {
    final selected = widget.rows.where((account) => account.id == from);
    if (selected.isEmpty) {
      return false;
    }
    try {
      return Money.parse(amount.text) > selected.first.balance;
    } on FormatException {
      return false;
    }
  }

  @override
  void dispose() {
    amount.dispose();
    notes.dispose();
    super.dispose();
  }

  List<AppSelectionOption> get items => widget.rows
      .map(
        (r) => AppSelectionOption(
          r.id,
          r.name,
          subtitle: 'Rs. ${Money.format(r.balance)}',
        ),
      )
      .toList();
  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSelectionField(
          label: 'Kis account se',
          value: from,
          options: items.where((item) => item.value != to).toList(),
          onChanged: (value) => setState(() {
            from = value;
            negative = false;
          }),
        ),
        const SizedBox(height: AppSpacing.md),
        AppSelectionField(
          label: 'Kis account mein',
          value: to,
          options: items.where((item) => item.value != from).toList(),
          onChanged: (value) => setState(() => to = value),
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          label: 'Raqam',
          onChanged: (_) => setState(() => negative = false),
          validator: (value) {
            try {
              if (Money.parse(value ?? '') > 0) {
                return null;
              }
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
            return 'Raqam zero se zyada honi chahiye.';
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(controller: notes, label: 'Note (optional)'),
        const SizedBox(height: AppSpacing.sm),
        if (_needsConfirmation)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: negative,
            onChanged: (v) => setState(() => negative = v ?? false),
            title: const Text('Kam balance ho to bhi transfer karein'),
          ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Transfer Karein',
          icon: Icons.swap_horiz,
          fullWidth: true,
          onPressed:
              from == null ||
                  to == null ||
                  from == to ||
                  (_needsConfirmation && !negative)
              ? null
              : () {
                  if (!_form.currentState!.validate()) {
                    return;
                  }
                  Navigator.pop(context, {
                    'from': from!,
                    'to': to!,
                    'amount': amount.text,
                    'notes': notes.text,
                    'negative': negative ? 'yes' : 'no',
                  });
                },
        ),
      ],
    ),
  );
}
