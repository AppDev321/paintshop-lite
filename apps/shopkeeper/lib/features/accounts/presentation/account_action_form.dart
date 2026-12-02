import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/accounts_service.dart';

enum AccountAction { adjust, ownerFunds }

class AccountActionForm extends StatefulWidget {
  const AccountActionForm({
    super.key,
    required this.action,
    required this.accounts,
  });

  final AccountAction action;
  final List<AppSelectionOption> accounts;

  @override
  State<AccountActionForm> createState() => _AccountActionFormState();
}

class _AccountActionFormState extends State<AccountActionForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  String? _account;
  bool _increase = true;
  bool _allowNegative = false;

  bool get _adjustment => widget.action == AccountAction.adjust;

  @override
  void initState() {
    super.initState();
    if (widget.accounts.length == 1) {
      _account = widget.accounts.single.value;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate() || _account == null) {
      return;
    }
    Navigator.pop(context, {
      'account': _account!,
      'amount': _amount.text,
      'reason': _reason.text,
      'increase': _increase ? 'yes' : 'no',
      'negative': _allowNegative ? 'yes' : 'no',
    });
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSelectionField(
            label: 'Account',
            value: _account,
            options: widget.accounts,
            onChanged: (value) => setState(() {
              _account = value;
            }),
          ),
          const SizedBox(height: AppSpacing.md),
          AppSelectionField(
            label: 'Qisam',
            value: _increase ? 'increase' : 'decrease',
            options: _adjustment
                ? const [
                    AppSelectionOption('increase', 'Raqam barhayein'),
                    AppSelectionOption('decrease', 'Raqam kam karein'),
                  ]
                : const [
                    AppSelectionOption('increase', 'Gullak se business mein'),
                    AppSelectionOption('decrease', 'Business se gullak mein'),
                  ],
            onChanged: (value) => setState(() {
              _increase = value == 'increase';
            }),
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: 'Raqam',
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (value) {
              try {
                if (AccountsService.parseMoney(value ?? '') > 0) {
                  return null;
                }
              } on FormatException {
                return 'Sahi raqam likhein.';
              }
              return 'Raqam zero se zyada honi chahiye.';
            },
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: _adjustment ? 'Wajah (zaroori)' : 'Note (optional)',
            controller: _reason,
            maxLines: 2,
            validator: (value) {
              if (_adjustment && (value ?? '').trim().isEmpty) {
                return 'Wajah likhna zaroori hai.';
              }
              return null;
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _allowNegative,
            title: const Text('Kam balance ho to bhi save karein'),
            onChanged: (value) => setState(() {
              _allowNegative = value ?? false;
            }),
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: 'Save Karein',
            icon: Icons.check,
            fullWidth: true,
            onPressed: _account == null ? null : _submit,
          ),
        ],
      ),
    );
  }
}

class AccountRenameForm extends StatefulWidget {
  const AccountRenameForm({super.key, required this.name});
  final String name;

  @override
  State<AccountRenameForm> createState() => _AccountRenameFormState();
}

class _AccountRenameFormState extends State<AccountRenameForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            label: 'Account ka naam',
            controller: _name,
            validator: (value) {
              final name = (value ?? '').trim();
              return name.isEmpty || name.length > 120
                  ? 'Sahi naam likhein.'
                  : null;
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Save Karein',
            icon: Icons.check,
            fullWidth: true,
            onPressed: () {
              if (_form.currentState!.validate()) {
                Navigator.pop(context, _name.text.trim());
              }
            },
          ),
        ],
      ),
    );
  }
}
