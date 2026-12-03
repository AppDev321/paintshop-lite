import '../../../core/widgets/app_date_group.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/app_amount_row.dart';
import '../../../core/widgets/app_financial_summary.dart';
import '../../../core/finance/ledger_repository.dart';
import '../../billing/data/billing_repository.dart';
import '../../billing/models/bill.dart';
import '../data/expenses_repository.dart';
import '../models/expense.dart';
import 'expense_details.dart';

class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key, this.initialDates});
  final HistoryDates? initialDates;
  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  final _search = TextEditingController();
  late HistoryDates _dates = widget.initialDates ?? HistoryDates.period('Aaj');
  Timer? _debounce;
  int _generation = 0;
  late Future<List<Expense>> _future = ref
      .read(expensesRepositoryProvider)
      .list('', startDate: _dates.start, endDate: _dates.end);
  late Future<ExpensePeriod> _period = ref
      .read(expensesRepositoryProvider)
      .period(_dates.start, _dates.end);
  bool _busy = false;
  int _limit = 40;
  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    _generation++;
    _limit = 40;
    final future = ref
        .read(expensesRepositoryProvider)
        .list(
          _search.text.trim(),
          startDate: _dates.start,
          endDate: _dates.end,
        );
    setState(() {
      _future = future;
      _period = ref
          .read(expensesRepositoryProvider)
          .period(_dates.start, _dates.end);
    });
  }

  Future<void> _more() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    final generation = _generation;
    try {
      final current = await _future;
      final next = await ref
          .read(expensesRepositoryProvider)
          .list(
            _search.text.trim(),
            offset: current.length,
            startDate: _dates.start,
            endDate: _dates.end,
          );
      if (mounted && generation == _generation) {
        setState(() {
          _limit = current.length + 40;
          _future = Future.value([...current, ...next]);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _form([Expense? expense, bool editing = false]) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final accounts =
          (await ref.read(billingRepositoryProvider).options()).accounts;
      if (!mounted) {
        return;
      }
      final recent = expense == null
          ? await ref.read(expensesRepositoryProvider).recentNames()
          : <Expense>[];
      if (!mounted) return;
      final input = await showAppBottomSheet<ExpenseInput>(
        context,
        heightFactor: .90,
        title: editing
            ? 'Kharcha Edit Karein'
            : expense == null
            ? 'Naya Kharcha'
            : 'Kharcha Payment',
        builder: (_) => _ExpenseForm(
          accounts: accounts,
          expense: expense,
          editing: editing,
          recent: recent,
        ),
      );
      if (input == null || !mounted) {
        return;
      }
      final repo = ref.read(expensesRepositoryProvider);
      if (editing) {
        await repo.edit(expense!.id, input);
      } else if (expense == null) {
        await repo.save(input);
      } else {
        await repo.pay(expense.id, input.account!, input.paid);
      }
      if (mounted) {
        _reload();
      }
    } catch (e) {
      if (mounted) {
        showAppMessage(
          context,
          e is StateError
              ? e.message.toString()
              : e is FormatException
              ? e.message
              : 'Kharcha save nahi hua.',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _cancel(Expense expense) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kharcha cancel karein?'),
        content: Text(expense.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Nahi'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel karein'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) {
      return;
    }
    try {
      await ref.read(expensesRepositoryProvider).cancel(expense.id);
      if (mounted) {
        _reload();
      }
    } catch (e) {
      if (mounted) {
        showAppMessage(
          context,
          e is StateError ? e.message.toString() : 'Cancel nahi hua.',
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(
            label: 'Naya Kharcha',
            icon: LucideIcons.plus,
            onPressed: _busy ? null : () => _form(),
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: 'Naam, category ya tareekh',
            controller: _search,
            prefixIcon: LucideIcons.search,
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 250), () {
                if (mounted) _reload();
              });
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          AppHistoryDates(
            value: _dates,
            onChanged: (value) {
              _dates = value;
              _reload();
            },
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: FutureBuilder<List<Expense>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const AppLoading();
                }
                if (snapshot.hasError) {
                  return AppErrorState(
                    message: 'Kharchay load nahi huay.',
                    onRetry: _reload,
                  );
                }
                final rows = snapshot.data ?? [];
                return ListView.separated(
                  itemCount:
                      1 +
                      (rows.isEmpty
                          ? 1
                          : rows.length + (rows.length == _limit ? 1 : 0)),
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.md),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return FutureBuilder<ExpensePeriod>(
                        future: _period,
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            return AppErrorState(
                              message: 'Hisaab load nahi hua.',
                              onRetry: _reload,
                            );
                          }
                          if (!snapshot.hasData) return const AppLoading();
                          final p = snapshot.data!;
                          return AppFinancialSummary(
                            title: 'Selected tareekh ka kharcha',
                            balanceLabel: 'Akhir tak kul baqi (tamam kharchay)',
                            balance: p.due,
                            children: [
                              AppAmountRow(
                                label: 'Naye kharchay',
                                amount: p.total,
                                strong: true,
                              ),
                              AppAmountRow(
                                label: 'Kul ada kiya',
                                amount: p.paid,
                                color: colors.error,
                              ),
                              AppAmountRow(
                                label: 'Purana kharcha ada kiya (shamil)',
                                amount: p.oldPaid,
                              ),
                            ],
                          );
                        },
                      );
                    }
                    if (rows.isEmpty) {
                      return const AppEmptyState(
                        message: 'Is tareekh ko koi naya kharcha nahi.',
                      );
                    }
                    final i = index - 1;
                    if (i == rows.length) {
                      return TextButton(
                        onPressed: _busy ? null : _more,
                        child: const Text('Aur dekhein'),
                      );
                    }
                    final e = rows[i];
                    final status = e.cancelled
                        ? 'Cancelled'
                        : e.due == 0
                        ? 'Paid'
                        : e.paid > 0
                        ? 'Partial'
                        : 'Pending';
                    final color = e.cancelled
                        ? colors.onSurfaceVariant
                        : e.due == 0
                        ? colors.primary
                        : e.paid > 0
                        ? const Color(0xFF92400E)
                        : colors.error;
                    return AppDateGroup(
                      date: e.date,
                      previous: i == 0 ? null : rows[i - 1].date,
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    LucideIcons.wallet,
                                    color: colors.primary,
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      e.name,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.sm,
                                      vertical: AppSpacing.xs,
                                    ),
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: .10),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      status,
                                      style: TextStyle(color: color),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                e.category.isEmpty
                                    ? e.date
                                    : '${e.date} · ${e.category}',
                                style: theme.textTheme.bodySmall,
                              ),
                              const Divider(height: 24),
                              AppAmountRow(
                                label: 'Kul kharcha',
                                amount: e.amount,
                                strong: true,
                              ),
                              if (!e.cancelled) ...[
                                AppAmountRow(label: 'Paid', amount: e.paid),
                                const SizedBox(height: AppSpacing.sm),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.xs,
                                  ),
                                  decoration: BoxDecoration(
                                    color: e.due > 0
                                        ? colors.errorContainer
                                        : colors.primaryContainer,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: AppAmountRow(
                                    label: 'Baqi kharcha',
                                    amount: e.due,
                                    strong: true,
                                    color: e.due > 0
                                        ? colors.error
                                        : colors.primary,
                                  ),
                                ),
                              ],
                              if (e.notes.isNotEmpty)
                                Text(e.notes, style: theme.textTheme.bodySmall),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: () =>
                                      openExpenseDetails(context, e.id),
                                  icon: const Icon(
                                    LucideIcons.receiptText,
                                    size: 18,
                                  ),
                                  label: const Text('Details dekhein'),
                                ),
                              ),
                              if (!e.cancelled)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _form(e, true),
                                    icon: const Icon(
                                      LucideIcons.pencil,
                                      size: 18,
                                    ),
                                    label: Text(
                                      e.date ==
                                              businessDate(
                                                DateTime.now()
                                                    .toUtc()
                                                    .toIso8601String(),
                                              )
                                          ? 'Edit'
                                          : 'Correction',
                                    ),
                                  ),
                                ),
                              if (!e.cancelled && e.due > 0) ...[
                                const SizedBox(height: AppSpacing.md),
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  spacing: AppSpacing.md,
                                  children: [
                                    if (e.paid == 0)
                                      TextButton.icon(
                                        onPressed: _busy
                                            ? null
                                            : () => _cancel(e),
                                        icon: Icon(
                                          LucideIcons.x,
                                          color: colors.error,
                                        ),
                                        label: Text(
                                          'Cancel',
                                          style: TextStyle(color: colors.error),
                                        ),
                                      ),
                                    FilledButton.icon(
                                      onPressed: _busy ? null : () => _form(e),
                                      icon: const Icon(LucideIcons.wallet),
                                      label: const Text('Payment'),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpenseForm extends StatefulWidget {
  const _ExpenseForm({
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
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<_ExpenseForm> {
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
                ? 'Correction Save Karein'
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
