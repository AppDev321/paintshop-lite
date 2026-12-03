import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/daily_report.dart';

class OtherPaymentInput {
  const OtherPaymentInput(this.accountId, this.amount, this.reason);
  final String accountId, reason;
  final int amount;
}

class OtherPaymentForm extends StatefulWidget {
  const OtherPaymentForm({super.key, required this.accounts});
  final List<AccountDailyReport> accounts;

  @override
  State<OtherPaymentForm> createState() => _OtherPaymentFormState();
}

class _OtherPaymentFormState extends State<OtherPaymentForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  late String? _account =
      widget.accounts.where((a) => a.category == 'cash').firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSelectionField(
          label: 'Payment kis account se hui?',
          value: _account,
          options: [
            for (final account in widget.accounts)
              AppSelectionOption(account.id, account.name),
          ],
          onChanged: (value) => setState(() => _account = value),
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: _amount,
          label: 'Raqam',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (value) {
            try {
              if (Money.parse(value ?? '') > 0) return null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
            return 'Raqam zero se zyada honi chahiye.';
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: _reason,
          label: 'Payment ki wajah (lazmi)',
          validator: (value) =>
              (value ?? '').trim().isEmpty ? 'Wajah lazmi likhein.' : null,
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Payment Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _account == null
              ? null
              : () {
                  if (!_form.currentState!.validate()) return;
                  Navigator.pop(
                    context,
                    OtherPaymentInput(
                      _account!,
                      Money.parse(_amount.text),
                      _reason.text.trim(),
                    ),
                  );
                },
        ),
      ],
    ),
  );
}
