import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/models/bill.dart';

class RefundForm extends StatefulWidget {
  const RefundForm({super.key, required this.accounts, required this.maximum});
  final List<BillAccount> accounts;
  final int maximum;
  @override
  State<RefundForm> createState() => _RefundFormState();
}

class _RefundFormState extends State<RefundForm> {
  late final _amount = TextEditingController(
    text: Money.format(widget.maximum),
  );
  late String? _account =
      widget.accounts.where((a) => a.defaultCash).firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  final _key = GlobalKey<FormState>();
  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _key,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ReportMetrics(
          items: [
            ReportMetric(
              'Baqi refund',
              widget.maximum,
              color: Theme.of(context).colorScheme.error,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Refund raqam (Rs.)',
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            try {
              final n = Money.parse(v ?? '');
              return n <= 0 || n > widget.maximum
                  ? 'Sahi raqam likhein.'
                  : null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppSelectionField(
          label: 'Refund kis account se dein?',
          value: _account,
          options: widget.accounts
              .map((a) => AppSelectionOption(a.id, a.name))
              .toList(),
          onChanged: (v) => setState(() => _account = v),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Refund Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _account == null
              ? null
              : () {
                  if (_key.currentState!.validate()) {
                    Navigator.pop(
                      context,
                      BillPaymentPart(_account!, Money.parse(_amount.text)),
                    );
                  }
                },
        ),
      ],
    ),
  );
}
