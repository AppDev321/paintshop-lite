import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/daily_report.dart';

class WorkerSettlementInput {
  const WorkerSettlementInput(this.accountId, this.amount, this.allowAdvance);
  final String accountId;
  final int amount;
  final bool allowAdvance;
}

class WorkerSettlementForm extends StatefulWidget {
  const WorkerSettlementForm({
    super.key,
    required this.accounts,
    required this.worker,
    required this.payWorker,
  });

  final List<AccountDailyReport> accounts;
  final WorkerFundsReport worker;
  final bool payWorker;

  @override
  State<WorkerSettlementForm> createState() => _WorkerSettlementFormState();
}

class _WorkerSettlementFormState extends State<WorkerSettlementForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  late String? _account =
      widget.accounts.where((a) => a.category == 'cash').firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  bool _advance = false;

  int _parsed() {
    try {
      return Money.parse(_amount.text);
    } on FormatException {
      return 0;
    }
  }

  int get _amountOwed => widget.worker.balance < 0 ? -widget.worker.balance : 0;
  bool get _needsAdvance => widget.payWorker && _parsed() > _amountOwed;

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
          widget.payWorker
              ? 'Shop se worker ko payment'
              : 'Worker se shop ko payment',
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSelectionField(
          label: 'Shop ka account',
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
          onChanged: (_) => setState(() => _advance = false),
          validator: (value) {
            try {
              if (Money.parse(value ?? '') > 0) return null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
            return 'Raqam zero se zyada honi chahiye.';
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final amount in [50000, 100000, 150000, 200000])
              ActionChip(
                label: Text('Rs. ${Money.format(amount)}'),
                onPressed: () => setState(() {
                  _amount.text = Money.format(amount);
                  _advance = false;
                }),
              ),
            if (widget.worker.balance > 0 && !widget.payWorker)
              ActionChip(
                label: const Text('Poora Khata'),
                onPressed: () => setState(
                  () => _amount.text = Money.format(widget.worker.balance),
                ),
              ),
            if (_amountOwed > 0 && widget.payWorker)
              ActionChip(
                label: const Text('Poora Khata'),
                onPressed: () =>
                    setState(() => _amount.text = Money.format(_amountOwed)),
              ),
          ],
        ),
        if (_needsAdvance)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _advance,
            onChanged: (value) => setState(() => _advance = value ?? false),
            title: const Text(
              'Baqi se zyada raqam worker advance ke taur par dein',
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Hisaab Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _account == null || (_needsAdvance && !_advance)
              ? null
              : () {
                  if (!_form.currentState!.validate()) return;
                  Navigator.pop(
                    context,
                    WorkerSettlementInput(
                      _account!,
                      Money.parse(_amount.text),
                      _advance,
                    ),
                  );
                },
        ),
      ],
    ),
  );
}
