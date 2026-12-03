import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../../core/widgets/app_financial_summary.dart';
import '../../../../core/finance/ledger_repository.dart';
import '../../../billing/models/bill.dart';
import '../../models/expense.dart';

class ExpenseForm extends StatefulWidget {
  const ExpenseForm({
    super.key,
    required this.accounts,
    this.expense,
    this.editing = false,
    this.recent = const [],
  });
  final bool editing;
  final List<Expense> recent;
  final List<BillAccount> accounts;
  final Expense? expense;
  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.editing ? widget.expense!.name : '',
  );
  late final _amount = TextEditingController(
    text: widget.editing ? Money.format(widget.expense!.amount) : '',
  );
  late final _category = TextEditingController(
    text: widget.editing ? widget.expense!.category : '',
  );
  late final _notes = TextEditingController(
    text: widget.editing ? widget.expense!.notes : '',
  );
  late final _paid = TextEditingController(
    text: widget.expense == null ? '' : Money.format(widget.expense!.due),
  );
  late String _date = widget.editing
      ? widget.expense!.date
      : businessDate(DateTime.now().toUtc().toIso8601String());
  late String? _account =
      widget.accounts.where((a) => a.defaultCash).firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  bool _full = true;
  int? _money(String v) {
    try {
      return Money.parse(v.trim().isEmpty ? '0' : v);
    } on FormatException {
      return null;
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _amount, _category, _notes, _paid]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.expense;
    final amount = widget.editing
        ? (_money(_amount.text) ?? 0)
        : existing?.due ?? _money(_amount.text) ?? 0;
    final paid = widget.editing
        ? existing!.paid
        : existing == null && _full
        ? amount
        : _money(_paid.text) ?? 0;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Form(
      key: _key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (existing == null || widget.editing) ...[
            Text('Kharcha ki details', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.md),
            if (existing == null && widget.recent.isNotEmpty) ...[
              Text('Recent kharchay', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final item in widget.recent)
                    ActionChip(
                      label: Text(item.name),
                      onPressed: () => setState(() {
                        _name.text = item.name;
                        _category.text = item.category;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            AppTextField(
              label: 'Kharcha ka naam',
              prefixIcon: LucideIcons.wallet,
              hint: 'Misal: Shop rent',
              controller: _name,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Naam likhein.' : null,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              label: 'Category (optional)',
              controller: _category,
              prefixIcon: LucideIcons.tag,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              label: 'Kul raqam (Rs.)',
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              validator: (v) =>
                  (_money(v ?? '') ?? 0) <= 0 ? 'Sahi raqam likhein.' : null,
            ),
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              onPressed: widget.editing
                  ? null
                  : () async {
                      final today = DateTime.parse(
                        businessDate(DateTime.now().toUtc().toIso8601String()),
                      );
                      final date = await showDatePicker(
                        context: context,
                        initialDate: DateTime.parse(_date),
                        firstDate: DateTime(2000),
                        lastDate: today,
                      );
                      if (date != null && mounted) {
                        setState(
                          () => _date = date.toIso8601String().substring(0, 10),
                        );
                      }
                    },
              icon: const Icon(LucideIcons.calendarDays),
              label: Text(
                'Tareekh: ${MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(_date))}',
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Payment details', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            if (!widget.editing)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pura paid'),
                  subtitle: const Text('Off karein agar kuch raqam baqi hai.'),
                  value: _full,
                  onChanged: (v) => setState(() => _full = v),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
          ] else
            AppAmountRow(
              label: 'Baqi kharcha',
              amount: existing.due,
              strong: true,
            ),
          if (!widget.editing && (existing != null || !_full))
            AppTextField(
              label: 'Abhi paid (Rs.)',
              controller: _paid,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              validator: (v) {
                final n = _money(v ?? '');
                return n == null || n > amount || (existing != null && n <= 0)
                    ? 'Sahi payment likhein.'
                    : null;
              },
            ),
          if (paid > 0 && !widget.editing) ...[
            const SizedBox(height: AppSpacing.md),
            AppSelectionField(
              label: 'Payment account',
              value: _account,
              options: widget.accounts
                  .map((a) => AppSelectionOption(a.id, a.name))
                  .toList(),
              onChanged: (v) => setState(() => _account = v),
            ),
          ],
          if (existing == null || widget.editing) ...[
            const SizedBox(height: AppSpacing.md),
            AppTextField(label: 'Note (optional)', controller: _notes),
            const SizedBox(height: AppSpacing.lg),
            AppFinancialSummary(
              title: 'Kharcha ka hisaab',
              balanceLabel: 'Baqi kharcha',
              balance: amount - paid,
              children: [
                AppAmountRow(
                  label: 'Kul kharcha',
                  amount: amount,
                  strong: true,
                ),
                AppAmountRow(label: 'Paid', amount: paid),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: widget.editing
                ? 'Edit Save Karein'
                : existing == null
                ? 'Kharcha Save Karein'
                : 'Payment Save Karein',
            icon: LucideIcons.check,
            fullWidth: true,
            onPressed:
                widget.editing && amount < paid ||
                    (!widget.editing && paid > 0 && _account == null)
                ? null
                : () {
                    if (_key.currentState!.validate()) {
                      Navigator.pop(
                        context,
                        ExpenseInput(
                          _name.text,
                          _date,
                          amount,
                          paid,
                          _account,
                          _category.text,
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
}
