import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_amount_row.dart';
import '../../../core/widgets/app_states.dart';
import '../data/reports_repository.dart';
import '../models/daily_report.dart';

enum _ExpensePeriod { today, yesterday, week, month, year, custom }

class ExpenseReportScreen extends ConsumerStatefulWidget {
  const ExpenseReportScreen({super.key});

  @override
  ConsumerState<ExpenseReportScreen> createState() =>
      _ExpenseReportScreenState();
}

class _ExpenseReportScreenState extends ConsumerState<ExpenseReportScreen> {
  _ExpensePeriod _period = _ExpensePeriod.today;
  late DateTime _start = _today();
  late DateTime _end = _today();
  late Future<List<ExpenseLineReport>> _future = _load();

  DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  String _date(DateTime value) => value.toIso8601String().substring(0, 10);

  Future<List<ExpenseLineReport>> _load() => ref
      .read(reportsRepositoryProvider)
      .expenseDetails(_date(_start), _date(_end));

  void _setPeriod(_ExpensePeriod period) {
    final today = _today();
    setState(() {
      _period = period;
      switch (period) {
        case _ExpensePeriod.today:
          _start = today;
          _end = today;
          break;
        case _ExpensePeriod.yesterday:
          _start = today.subtract(const Duration(days: 1));
          _end = _start;
          break;
        case _ExpensePeriod.week:
          _start = today.subtract(Duration(days: today.weekday - 1));
          _end = today;
          break;
        case _ExpensePeriod.month:
          _start = DateTime(today.year, today.month);
          _end = today;
          break;
        case _ExpensePeriod.year:
          _start = DateTime(today.year);
          _end = today;
          break;
        case _ExpensePeriod.custom:
          break;
      }
      _future = _load();
    });
  }

  Future<void> _customRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: _today(),
      initialDateRange: DateTimeRange(start: _start, end: _end),
    );
    if (range == null || !mounted) return;
    setState(() {
      _period = _ExpensePeriod.custom;
      _start = range.start;
      _end = range.end;
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Expense Report')),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _chip('Aaj', _ExpensePeriod.today),
                _chip('Kal', _ExpensePeriod.yesterday),
                _chip('Hafta', _ExpensePeriod.week),
                _chip('Mahina', _ExpensePeriod.month),
                _chip('Saal', _ExpensePeriod.year),
                ActionChip(
                  avatar: const Icon(LucideIcons.calendarDays, size: 16),
                  label: const Text('Custom'),
                  onPressed: _customRange,
                  backgroundColor: _period == _ExpensePeriod.custom
                      ? colors.primaryContainer
                      : null,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_date(_start)}  se  ${_date(_end)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _future = _load()),
                  icon: const Icon(LucideIcons.refreshCw),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: FutureBuilder<List<ExpenseLineReport>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const AppLoading();
                  }
                  if (snapshot.hasError) {
                    return AppErrorState(
                      message: snapshot.error is StateError
                          ? (snapshot.error as StateError).message.toString()
                          : 'Expense report load nahi hui.',
                      onRetry: () => setState(() => _future = _load()),
                    );
                  }
                  final rows = snapshot.data ?? [];
                  final active = rows.where((e) => !e.cancelled).toList();
                  final total = active.fold<int>(
                    0,
                    (sum, e) => sum + e.accrued,
                  );
                  final paid = active.fold<int>(0, (sum, e) => sum + e.paid);
                  final pending = active.fold<int>(
                    0,
                    (sum, e) => sum + e.pending,
                  );
                  if (rows.isEmpty) {
                    return const AppEmptyState(
                      message: 'Is period mein koi expense record nahi.',
                    );
                  }
                  return ListView(
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            children: [
                              AppAmountRow(
                                label: 'Kul kharchay',
                                amount: total,
                                strong: true,
                              ),
                              AppAmountRow(label: 'Ada kiya', amount: paid),
                              AppAmountRow(
                                label: 'Baqi',
                                amount: pending,
                                color: pending > 0
                                    ? colors.error
                                    : colors.primary,
                                strong: true,
                              ),
                              Text(
                                '${active.where((e) => e.accrued > 0).length} naye kharchay',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      for (final expense in rows)
                        Card(
                          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        expense.name,
                                        style: theme.textTheme.titleSmall,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.sm,
                                        vertical: AppSpacing.xs,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            (expense.cancelled
                                                    ? colors.onSurfaceVariant
                                                    : expense.pending > 0
                                                    ? colors.error
                                                    : colors.primary)
                                                .withValues(alpha: .1),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        expense.cancelled
                                            ? 'Cancelled'
                                            : expense.pending == 0
                                            ? 'Paid'
                                            : expense.pending == expense.amount
                                            ? 'Pending'
                                            : 'Partial',
                                        style: TextStyle(
                                          color: expense.cancelled
                                              ? colors.onSurfaceVariant
                                              : expense.pending > 0
                                              ? colors.error
                                              : colors.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  '${expense.date} · ${expense.category}',
                                  style: theme.textTheme.bodySmall,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                AppAmountRow(
                                  label: 'Kul raqam',
                                  strong: true,
                                  amount: expense.amount,
                                ),
                                if (!expense.cancelled) ...[
                                  AppAmountRow(
                                    label: 'Is period mein ada kiya',
                                    amount: expense.paid,
                                  ),
                                  AppAmountRow(
                                    label: 'Abhi baqi',
                                    amount: expense.pending,
                                    color: expense.pending > 0
                                        ? colors.error
                                        : colors.primary,
                                  ),
                                ],
                                if (expense.notes.isNotEmpty)
                                  Text(
                                    expense.notes,
                                    style: theme.textTheme.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, _ExpensePeriod period) => ChoiceChip(
    label: Text(label),
    selected: _period == period,
    onSelected: (_) => _setPeriod(period),
  );
}
