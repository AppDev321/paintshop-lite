import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_history_dates.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/models/lite_payment.dart';
import '../../../subscription/data/license_lifecycle_state.dart';
import '../../models/lite_expense.dart';
import 'expense_suggestions.dart';

typedef ExpenseFormValue = ({
  String description,
  int amount,
  String date,
  PaymentMethod method,
});

class ExpenseForm extends ConsumerStatefulWidget {
  const ExpenseForm({super.key, this.expense, this.recent});
  final LiteExpense? expense;
  final Future<List<String>>? recent;

  @override
  ConsumerState<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<ExpenseForm> {
  final _key = GlobalKey<FormState>();
  late final _description = TextEditingController(text: widget.expense?.description ?? '');
  final _amount = TextEditingController();
  final _amountFocus = FocusNode();
  PaymentMethod _method = PaymentMethod.cash;
  bool _submitted = false;

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  int? _parse(String value) {
    try {
      return Money.parse(value);
    } on FormatException {
      return null;
    }
  }

  String? _descriptionError(String? value) {
    final description = (value ?? '').trim();
    return description.isEmpty || description.length > 300
        ? 'Sahi tafseel likhein.' : null;
  }

  String? _amountError(String? value) {
    final amount = _parse(value ?? '');
    return amount == null || amount <= 0 || amount > 99999999999
        ? 'Sahi raqam likhein.' : null;
  }

  void _select(String value) {
    _description.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    setState(() {});
    _amountFocus.requestFocus();
  }

  void _submit() {
    if (_submitted || !(_key.currentState?.validate() ?? false)) return;
    final existing = widget.expense;
    _submitted = true;
    Navigator.pop<ExpenseFormValue>(context, (
      description: _description.text.trim(),
      amount: existing?.amount ?? _parse(_amount.text)!,
      date: existing?.date ?? HistoryDates.date(HistoryDates.today()),
      method: existing?.method ?? _method,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blocked = ref.watch(licenseLifecycleProvider.select((value) => value?.canWrite == false));
    final editing = widget.expense != null;
    final valid = _descriptionError(_description.text) == null &&
        (editing || _amountError(_amount.text) == null);
    final amount = _parse(_amount.text);
    return Form(
      key: _key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppTextField(
            label: 'Kharcha ki tafseel',
            hint: 'Misal: Chai',
            controller: _description,
            prefixIcon: LucideIcons.wallet,
            validator: _descriptionError,
            textInputAction: editing ? TextInputAction.done : TextInputAction.next,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (!editing) _amountFocus.requestFocus();
            },
          ),
          if (!editing) ...[
            ExpenseSuggestions(
              recent: widget.recent,
              query: _description.text,
              onSelected: _select,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              label: 'Raqam (Rs.)',
              hint: '0',
              controller: _amount,
              focusNode: _amountFocus,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              validator: _amountError,
              onChanged: (_) => setState(() {}),
            ),
            if (_amount.text.isNotEmpty && _amountError(_amount.text) != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(_amountError(_amount.text)!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    )),
              ),
            const SizedBox(height: AppSpacing.md),
            Text('Payment ka tareeqa', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                ChoiceChip(
                  avatar: const Icon(LucideIcons.wallet, size: 18),
                  label: const Text('Cash'),
                  selected: _method == PaymentMethod.cash,
                  onSelected: (_) => setState(() => _method = PaymentMethod.cash),
                ),
                ChoiceChip(
                  avatar: const Icon(LucideIcons.smartphone, size: 18),
                  label: const Text('Online'),
                  selected: _method == PaymentMethod.online,
                  onSelected: (_) => setState(() => _method = PaymentMethod.online),
                ),
              ],
            ),
            if (valid && amount != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: AppColors.errorSurface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(child: Text('Kharcha darj hoga', style: theme.textTheme.bodySmall)),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(child: Text('Rs. ${Money.format(amount)}',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: AppColors.errorText, fontWeight: FontWeight.w700,
                      ))),
                  ],
                ),
              ),
            ],
          ],
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: editing ? 'Tafseel save karein' : 'Kharcha save karein',
            icon: LucideIcons.check,
            fullWidth: true,
            onPressed: valid && !_submitted && !blocked ? _submit : null,
          ),
        ],
      ),
    );
  }
}
