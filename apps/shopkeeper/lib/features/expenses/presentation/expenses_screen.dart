import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/shop_date_time.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/app_amount_row.dart';
import '../controllers/expenses_controller.dart';
import '../models/lite_expense.dart';
import '../../billing/models/lite_payment.dart';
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
  bool _busy = false;
  bool _moreAvailable = true;
  int _generation = 0;
  late Future<List<LiteExpense>> _future = _load();
  late Future<LiteExpensePeriod> _period = _loadPeriod();

  ExpensesController get _controller => ref.read(expensesControllerProvider);

  Future<List<LiteExpense>> _load({int offset = 0}) => _controller.list(
    _search.text.trim(),
    offset: offset,
    startDate: _dates.start,
    endDate: _dates.end,
  );

  Future<LiteExpensePeriod> _loadPeriod() =>
      _controller.period(_dates.start, _dates.end);

  void _reload() {
    _generation++;
    setState(() {
      _moreAvailable = true;
      _future = _load();
      _period = _loadPeriod();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _error(Object e) {
    if (!mounted) return;
    showAppMessage(
      context,
      e is StateError
          ? e.message.toString()
          : e is FormatException
          ? e.message
          : 'Kharcha save ya load nahi hua (${e.runtimeType}).',
      isError: true,
    );
  }

  Future<void> _more() async {
    if (_busy) return;
    final generation = _generation;
    setState(() => _busy = true);
    try {
      final current = await _future;
      if (!mounted || generation != _generation) return;
      final next = await _load(offset: current.length);
      if (mounted && generation == _generation) {
        setState(() {
          _future = Future.value([...current, ...next]);
          _moreAvailable = next.length == 40;
        });
      }
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _form([LiteExpense? existing]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final value = await showAppBottomSheet<ExpenseFormValue>(
        context,
        heightFactor: .85,
        title: existing == null ? 'Naya Kharcha' : 'Tafseel Edit Karein',
        builder: (_) => ExpenseForm(expense: existing),
      );
      if (value == null || !mounted) return;
      await _controller.submit(
        value.description,
        value.amount,
        value.date,
        value.method,
        existing: existing,
      );
      if (mounted) _reload();
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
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
          label: 'Kharcha talash karein',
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
          child: FutureBuilder<List<LiteExpense>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return AppErrorState(
                  message: 'Kharchay load nahi huay.',
                  onRetry: _reload,
                );
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const AppLoading();
              }
              final rows = snapshot.data ?? [];
              final more = _moreAvailable && rows.length >= 40;
              return ListView.separated(
                itemCount:
                    1 + (rows.isEmpty ? 1 : rows.length + (more ? 1 : 0)),
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, index) {
                  if (index == 0) return _summary();
                  if (rows.isEmpty) {
                    return const AppEmptyState(message: 'Koi kharcha nahi.');
                  }
                  if (index > rows.length) {
                    return TextButton(
                      onPressed: _busy ? null : _more,
                      child: const Text('Aur dekhein'),
                    );
                  }
                  return _ExpenseCard(
                    expense: rows[index - 1],
                    onEdit: _busy || rows[index - 1].cancelled
                        ? null
                        : () => _form(rows[index - 1]),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );

  Widget _summary() => FutureBuilder<LiteExpensePeriod>(
    future: _period,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return AppErrorState(
          message: 'Hisaab load nahi hua.',
          onRetry: _reload,
        );
      }
      if (!snapshot.hasData) return const AppLoading();
      final period = snapshot.data!;
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            children: [
              AppAmountRow(
                label: 'Kul kharcha',
                amount: period.total,
                strong: true,
              ),
              AppAmountRow(label: 'Cash', amount: period.cash),
              AppAmountRow(label: 'Online', amount: period.online),
            ],
          ),
        ),
      );
    },
  );
}

class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard({required this.expense, this.onEdit});
  final LiteExpense expense;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    expense.description,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (onEdit != null)
                  IconButton(
                    tooltip: 'Tafseel edit karein',
                    onPressed: onEdit,
                    icon: const Icon(LucideIcons.pencil),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                Text(shopDateTime(expense.createdAt, businessDate: expense.date), style: theme.textTheme.bodySmall),
                Text(expense.method == PaymentMethod.cash ? 'Cash' : 'Online'),
                if (expense.cancelled) const Text('Cancel'),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Rs. ${Money.format(expense.amount)}',
              style: theme.textTheme.titleLarge,
            ),
          ],
        ),
      ),
    );
  }
}
