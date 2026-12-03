import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/finance_chip.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/bill.dart';

class DailyOpeningInput {
  const DailyOpeningInput(this.amounts, this.reason, this.versions);
  final Map<String, int> amounts, versions;
  final String reason;
}

class DailyOpeningForm extends StatefulWidget {
  const DailyOpeningForm({
    super.key,
    required this.accounts,
    this.workerBalance = 0,
    this.onSave,
  });
  final List<BillAccount> accounts;
  final int workerBalance;
  final Future<void> Function(DailyOpeningInput)? onSave;
  @override
  State<DailyOpeningForm> createState() => _DailyOpeningFormState();
}

class _DailyOpeningFormState extends State<DailyOpeningForm> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) {
      return;
    }
    final input = DailyOpeningInput(
      {for (final e in _fields.entries) e.key: _parse(e.value.text)!},
      _reason.text.trim(),
      {
        for (final a in widget.accounts)
          if (a.openingVersion != null) a.id: a.openingVersion!,
      },
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave?.call(input);
      if (mounted) {
        Navigator.pop(context, input);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is StateError
              ? error.message.toString()
              : 'Opening save nahi hui. Dobara koshish karein.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  late final _fields = {
    for (final a in widget.accounts)
      a.id: TextEditingController(text: Money.format(a.savedOpening ?? 0)),
  };
  int? _parse(String value) {
    try {
      return Money.parse(value);
    } on FormatException {
      return null;
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _row(String label, int amount, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: AppSpacing.sm),
        Text(
          'Rs. ${Money.format(amount)}',
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final edit = widget.accounts.any((a) => a.savedOpening != null);
    final previous = widget.accounts.fold<int>(
      widget.workerBalance,
      (s, a) => s + a.openingBalance,
    );
    final total = widget.accounts.fold<int>(
      widget.workerBalance,
      (s, a) => s + (_parse(_fields[a.id]!.text) ?? 0),
    );
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            edit
                ? 'Subah ki sahi raqam likhein'
                : 'Aaj shop mein kitni raqam mojood hai?',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            edit
                ? 'Aaj ki sales aur payments nahi badlein gi.'
                : 'Zero bhi theek hai. Asal raqam confirm karein.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            color: colors.primaryContainer,
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Pichli recorded raqam',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Rs. ${Money.format(previous)}',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const Divider(),
                  for (final a in widget.accounts)
                    _row(a.name, a.openingBalance),
                  _row('Worker ke paas', widget.workerBalance),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          for (final a in widget.accounts) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          a.name == 'Cash in Hand'
                              ? LucideIcons.wallet
                              : LucideIcons.creditCard,
                          color: colors.primary,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            a.name,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _row(
                      edit ? 'Pehle darj opening' : 'Pichla balance',
                      a.savedOpening ?? a.openingBalance,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      label: 'Subah ki asal raqam (Rs.)',
                      controller: _fields[a.id],
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        final n = _parse(v ?? '');
                        return n == null || n < 0 || n > 99999999999
                            ? 'Sahi raqam likhein.'
                            : null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    FinanceChip(
                      'Raqam ka farq',
                      amount:
                          (_parse(_fields[a.id]!.text) ?? 0) -
                          (a.savedOpening ?? a.openingBalance),
                      color:
                          (_parse(_fields[a.id]!.text) ?? 0) <
                              (a.savedOpening ?? a.openingBalance)
                          ? colors.error
                          : colors.primary,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          FinanceChip(
            'Worker ki raqam (nahi badlegi)',
            amount: widget.workerBalance,
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: 'Farq ki wajah (optional)',
            controller: _reason,
            maxLines: 2,
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Aaj ki kul opening', style: theme.textTheme.labelLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Rs. ${Money.format(total)}',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (_error != null) ...[
            Text(_error!, style: TextStyle(color: colors.error)),
            const SizedBox(height: AppSpacing.sm),
          ],
          AppButton(
            label: edit ? 'Opening Update Karein' : 'Opening Save Karein',
            icon: LucideIcons.check,
            fullWidth: true,
            loading: _saving,
            onPressed: _saving ? null : _submit,
          ),
        ],
      ),
    );
  }
}
