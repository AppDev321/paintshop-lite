import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../../core/widgets/finance_chip.dart';
import '../../../../core/widgets/app_widgets.dart';

class DailyBalanceInput {
  const DailyBalanceInput(this.balances, this.ownerAmount);
  final Map<String, int> balances;
  final int ownerAmount;
}

class ClosingBalanceForm extends StatefulWidget {
  const ClosingBalanceForm({
    super.key,
    required this.accounts,
    required this.buttonLabel,
  }) : opening = false;
  final List<Map<String, Object?>> accounts;
  final String buttonLabel;
  final bool opening;

  @override
  State<ClosingBalanceForm> createState() => _BalanceFormState();
}

class _BalanceFormState extends State<ClosingBalanceForm> {
  final _form = GlobalKey<FormState>();
  final _owner = TextEditingController(text: '0');
  late final _fields = {
    for (final account in widget.accounts)
      account['id']! as String: TextEditingController(
        text: account['initial'] as String? ?? '0',
      ),
  };

  Map<String, Object?>? get _cash {
    for (final account in widget.accounts) {
      if (widget.opening
          ? (account['name'] as String).startsWith('Cash in Hand')
          : account['allowOwnerAmount'] == true) {
        return account;
      }
    }
    return null;
  }

  int? _parse(String value) {
    try {
      return Money.parse(value);
    } on FormatException {
      return null;
    }
  }

  @override
  void dispose() {
    _owner.dispose();
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cash = _cash;
    final colors = theme.colorScheme;
    final withdrawal = _parse(_owner.text) ?? 0;
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FinanceChip(
            'Accounts ka hisaab (worker ke baghair)',
            amount: widget.accounts.fold<int>(
              0,
              (sum, a) => sum + (a['expected'] as int? ?? 0),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (cash != null) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.opening
                          ? 'Malik ghar se raqam laya?'
                          : 'Malik ghar kitni raqam le ja raha hai?',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      widget.opening
                          ? 'Yeh sale nahi hai.'
                          : 'Yeh shop ka kharcha nahi hai.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      label: 'Raqam (Rs.)',
                      controller: _owner,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (value) {
                        final amount = _parse(value ?? '');
                        final initial =
                            _parse(cash['initial'] as String? ?? '0') ?? 0;
                        return amount == null ||
                                amount < 0 ||
                                (!widget.opening && amount > initial)
                            ? 'Sahi raqam likhein.'
                            : null;
                      },
                      onChanged: (value) {
                        final amount = _parse(value);
                        final initial =
                            _parse(cash['initial'] as String? ?? '0') ?? 0;
                        if (amount != null &&
                            amount >= 0 &&
                            (widget.opening || amount <= initial)) {
                          _fields[cash['id']]!.text = Money.format(
                            initial + (widget.opening ? amount : -amount),
                          );
                        }
                        setState(() {});
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          Text(
            widget.opening
                ? 'Actual opening raqam'
                : 'Shop mein baqi actual raqam',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Raqam gin kar confirm karein. Farq report mein alag nazar aayega.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          for (final account in widget.accounts) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      account['name']! as String,
                      style: theme.textTheme.titleMedium,
                    ),
                    AppAmountRow(
                      label: 'Hisaab ke mutabiq',
                      amount:
                          (account['expected'] as int? ?? 0) -
                          (account == cash ? withdrawal : 0),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppTextField(
                      label: 'Asal raqam (Rs.)',
                      controller: _fields[account['id']],
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (value) {
                        final amount = _parse(value ?? '');
                        return amount == null || amount < 0
                            ? 'Sahi balance likhein.'
                            : null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (_parse(_fields[account['id']]!.text) != null)
                      FinanceChip(
                        'Farq',
                        amount:
                            _parse(_fields[account['id']]!.text)! -
                            ((account['expected'] as int? ?? 0) -
                                (account == cash ? withdrawal : 0)),
                        color:
                            _parse(_fields[account['id']]!.text) ==
                                ((account['expected'] as int? ?? 0) -
                                    (account == cash ? withdrawal : 0))
                            ? colors.primary
                            : colors.error,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          AppButton(
            label: widget.buttonLabel,
            icon: LucideIcons.check,
            fullWidth: true,
            onPressed: () {
              if (_form.currentState!.validate()) {
                Navigator.pop(
                  context,
                  DailyBalanceInput({
                    for (final entry in _fields.entries)
                      entry.key: Money.parse(entry.value.text),
                  }, cash == null ? 0 : Money.parse(_owner.text)),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
