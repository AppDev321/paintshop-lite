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
import '../../billing/data/billing_repository.dart';
import '../../billing/models/bill.dart';
import '../data/expenses_repository.dart';
import '../models/expense.dart';
import 'expense_details.dart';
import 'widgets/expense_form.dart';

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
    if (editing && expense?.canEdit != true) {
      showAppMessage(
        context,
        'Sirf aaj aur kal ka kharcha edit ho sakta hai.',
        isError: true,
      );
      return;
    }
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
        builder: (_) => ExpenseForm(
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
    if (_busy || !expense.canEdit) return;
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
                      const SizedBox(height: AppSpacing.sm),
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
                            balanceLabel: 'Tamam baqi kharchay',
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
                                label: 'Is mein purana kharcha',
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
                        ? 'Cancel'
                        : e.due == 0
                        ? 'Ada ho gaya'
                        : e.paid > 0
                        ? 'Kuch baqi'
                        : 'Baqi';
                    final color = e.cancelled
                        ? colors.onSurfaceVariant
                        : e.due == 0
                        ? colors.primary
                        : colors.error;
                    return AppDateGroup(
                      date: e.date,
                      previous: i == 0 ? null : rows[i - 1].date,
                      child: Card(
                        margin: EdgeInsets.zero,
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            InkWell(
                              onTap: () => openExpenseDetails(context, e.id),
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          LucideIcons.wallet,
                                          color: colors.primary,
                                          size: 22,
                                        ),
                                        const SizedBox(width: AppSpacing.sm),
                                        Expanded(
                                          child: Text(
                                            e.name,
                                            style: theme.textTheme.titleMedium,
                                          ),
                                        ),
                                        Text(
                                          'Rs. ${Money.format(e.amount)}',
                                          style: theme.textTheme.titleMedium,
                                        ),
                                        const SizedBox(width: AppSpacing.xs),
                                        const Icon(
                                          LucideIcons.chevronRight,
                                          size: 18,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            e.category.isEmpty
                                                ? status
                                                : '${e.category} · $status',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(color: color),
                                          ),
                                        ),
                                        if (!e.cancelled && e.due > 0)
                                          Text(
                                            'Baqi: Rs. ${Money.format(e.due)}',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(color: colors.error),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (e.canEdit || (!e.cancelled && e.due > 0)) ...[
                              const Divider(height: 1),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                ),
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: AppSpacing.xs,
                                  children: [
                                    if (e.canEdit && e.paid == 0)
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _cancel(e),
                                        child: Text(
                                          'Cancel',
                                          style: TextStyle(color: colors.error),
                                        ),
                                      ),
                                    if (e.canEdit)
                                      TextButton.icon(
                                        onPressed: _busy
                                            ? null
                                            : () => _form(e, true),
                                        icon: const Icon(
                                          LucideIcons.pencil,
                                          size: 16,
                                        ),
                                        label: const Text('Edit'),
                                      ),
                                    if (!e.cancelled && e.due > 0)
                                      TextButton.icon(
                                        onPressed: _busy
                                            ? null
                                            : () => _form(e),
                                        icon: const Icon(
                                          LucideIcons.wallet,
                                          size: 16,
                                        ),
                                        label: const Text('Payment'),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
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
