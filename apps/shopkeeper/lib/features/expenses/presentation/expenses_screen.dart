import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/lite_repository_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_date_group.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/history_day_list.dart';
import '../../../core/widgets/history_day_summary.dart';
import '../../../core/widgets/history_period_card.dart';
import '../../../core/widgets/history_paged_list.dart';
import '../../../core/widgets/history_selected_day.dart';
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
  int _generation = 0;
  Future<HistoryDaySummary>? _consolidated;
  String _query = '';
  String? _day;
  Future<LiteExpensePeriod>? _period;

  ExpensesController get _controller => ref.read(expensesControllerProvider);

  bool get _grouped => _day == null &&
      (_dates.start.isEmpty || _dates.start != _dates.end);

  Future<List<LiteExpense>> _load(int offset) => _controller.list(
    _query,
    offset: offset,
    limit: 41,
    startDate: _day ?? _dates.start,
    endDate: _day ?? _dates.end,
  );

  Future<LiteExpensePeriod> _loadPeriod() =>
      _controller.period(_day ?? _dates.start, _day ?? _dates.end);

  void _reload({bool resetDay = false}) {
    _debounce?.cancel();
    setState(() {
      _query = _search.text.trim();
      if (resetDay) _day = null;
      _generation++;
      _consolidated = null;
      _period = null;
    });
  }

  void _selectDay(String? day) {
    setState(() {
      _day = day;
      _generation++;
      _consolidated = null;
      _period = null;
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

  Widget _periodHeader() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [HistoryPeriodCard(
    future: _consolidated ??= ref.read(liteExpensesRepositoryProvider)
        .historyPeriod(search: _query, startDate: _day ?? _dates.start, endDate: _day ?? _dates.end),
    title: _day != null ? 'Din ka kul hisaab' : '${_dates.label} ka kul hisaab',
    countLabel: 'Kul kharchay',
    totalLabel: 'Kul kharcha',
    secondaryLabel: 'Cash kharcha',
    totalColor: AppColors.errorText,
    onRetry: _reload,
  ), const SizedBox(height: AppSpacing.sm), _summary()]);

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
              if (mounted) _reload(resetDay: true);
            });
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        AppHistoryDates(
          value: _dates,
          onChanged: (value) {
            _dates = value;
            _reload(resetDay: true);
          },
        ),
        const SizedBox(height: AppSpacing.md),
        if (_day != null)
          HistorySelectedDay(date: _day!, onBack: () => _selectDay(null)),
        Expanded(
          child: _grouped
              ? HistoryDayList(
                  key: ValueKey(_generation),
                  load: (before) => ref.read(liteExpensesRepositoryProvider)
                      .historyDays(search: _query, startDate: _dates.start,
                        endDate: _dates.end, before: before),
                  onOpen: _selectDay,
                  totalLabel: 'Kul kharcha',
                  secondaryLabel: 'Cash kharcha',
                  countLabel: 'kharchay',
                  totalColor: AppColors.errorText,
                  header: _periodHeader(),
                )
              : HistoryPagedList<LiteExpense>(
                  key: ValueKey(_generation),
                  pageSize: 40,
                  emptyMessage: 'Koi kharcha nahi.',
                  load: _load,
                  header: _periodHeader(),
                  itemBuilder: (context, expense, previous) => AppDateGroup(
                    date: expense.date,
                    previous: previous?.date,
                    child: ExpenseCard(
                      expense: expense,
                      onEdit: _busy || expense.cancelled
                          ? null : () => _form(expense),
                    ),
                  ),
                ),
        ),
      ],
    ),
  );

  Widget _summary() => FutureBuilder<LiteExpensePeriod>(
    future: _period ??= _loadPeriod(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return AppErrorState(
          message: 'Hisaab load nahi hua.',
          onRetry: _reload,
        );
      }
      if (!snapshot.hasData) return const AppLoading();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_query.isNotEmpty)
            Text('Kul tareekh ka hisaab (search se alag)',
              style: Theme.of(context).textTheme.bodySmall),
          ExpenseSummary(period: snapshot.data!),
        ],
      );
    },
  );
}
