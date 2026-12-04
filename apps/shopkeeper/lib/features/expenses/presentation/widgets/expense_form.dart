import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_history_dates.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/models/lite_payment.dart';
import '../../models/lite_expense.dart';

typedef ExpenseFormValue = ({String description, int amount, String date, PaymentMethod method});

class ExpenseForm extends StatefulWidget {
  const ExpenseForm({super.key, this.expense});
  final LiteExpense? expense;

  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  final _key = GlobalKey<FormState>();
  late final _description = TextEditingController(text: widget.expense?.description ?? '');
  final _amount = TextEditingController();
  late String _date = HistoryDates.date(HistoryDates.today());
  PaymentMethod _method = PaymentMethod.cash;

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    super.dispose();
  }

  int? _parse(String value) {
    try {
      return Money.parse(value);
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.expense != null;
    return Form(
      key: _key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppTextField(
            label: 'Kharcha ki tafseel',
            hint: 'Misal: Bijli ka bill',
            controller: _description,
            prefixIcon: LucideIcons.wallet,
            validator: (v) => (v ?? '').trim().isEmpty || (v ?? '').trim().length > 300
                ? 'Sahi tafseel likhein.' : null,
          ),
          if (!editing) ...[
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              label: 'Raqam (Rs.)',
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              validator: (v) {
                final amount = _parse(v ?? '');
                return amount == null || amount <= 0 || amount > 99999999999
                    ? 'Sahi raqam likhein.' : null;
              },
            ),
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              icon: const Icon(LucideIcons.calendarDays),
              label: Text(MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(_date))),
              onPressed: () async {
                final date = await showDatePicker(context: context,
                  initialDate: DateTime.parse(_date), firstDate: DateTime(2000),
                  lastDate: HistoryDates.today());
                if (date != null && mounted) setState(() => _date = HistoryDates.date(date));
              },
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Payment ka tareeqa', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                ChoiceChip(label: const Text('Cash'), selected: _method == PaymentMethod.cash,
                  onSelected: (_) => setState(() => _method = PaymentMethod.cash)),
                ChoiceChip(label: const Text('Online'), selected: _method == PaymentMethod.online,
                  onSelected: (_) => setState(() => _method = PaymentMethod.online)),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Save Karein', icon: LucideIcons.check, fullWidth: true,
            onPressed: () {
              if (!_key.currentState!.validate()) return;
              Navigator.pop<ExpenseFormValue>(context, (
                description: _description.text.trim(),
                amount: widget.expense?.amount ?? _parse(_amount.text)!,
                date: widget.expense?.date ?? _date,
                method: widget.expense?.method ?? _method,
              ));
            },
          ),
        ],
      ),
    );
  }
}
