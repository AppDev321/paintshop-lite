import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_date_group.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/widgets/app_widgets.dart';
import '../controllers/expenses_controller.dart';
import '../models/lite_expense.dart';
import 'widgets/expense_form.dart';
import 'widgets/expense_card.dart';
import 'widgets/expense_summary.dart';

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
      final recent = existing == null ? _controller.recentDescriptions() : null;
      final value = await showAppBottomSheet<ExpenseFormValue>(
        context,
        heightFactor: .85,
        title: existing == null ? 'Naya Kharcha' : 'Tafseel Edit Karein',
        builder: (_) => ExpenseForm(expense: existing, recent: recent),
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
    padding: const EdgeInsets.all(AppSpacing.md),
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
                  final expense = rows[index - 1];
                  return AppDateGroup(
                    date: expense.date,
                    previous: index > 1 ? rows[index - 2].date : null,
                    child: ExpenseCard(
                      expense: expense,
                      onEdit: _busy || expense.cancelled
                          ? null : () => _form(expense),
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
      return ExpenseSummary(period: snapshot.data!);
    },
  );
}
