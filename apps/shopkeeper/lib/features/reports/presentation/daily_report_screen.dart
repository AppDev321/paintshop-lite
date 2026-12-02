import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_amount_row.dart';
import '../../../core/widgets/app_states.dart';
import '../data/reports_repository.dart';
import '../models/daily_report.dart';

enum _ReportPeriod { today, yesterday, week, month, year, custom }

class DailyReportScreen extends ConsumerStatefulWidget {
  const DailyReportScreen({super.key});

  @override
  ConsumerState<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends ConsumerState<DailyReportScreen> {
  _ReportPeriod _period = _ReportPeriod.today;
  late DateTime _start = _today();
  late DateTime _end = _today();
  late Future<DailyReport> _future = _load();

  DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  String _date(DateTime value) => value.toIso8601String().substring(0, 10);

  Future<DailyReport> _load() => ref
      .read(reportsRepositoryProvider)
      .summary(_date(_start), _date(_end));

  void _setPeriod(_ReportPeriod period) {
    final today = _today();
    setState(() {
      _period = period;
      switch (period) {
        case _ReportPeriod.today:
          _start = today;
          _end = today;
          break;
        case _ReportPeriod.yesterday:
          _start = today.subtract(const Duration(days: 1));
          _end = _start;
          break;
        case _ReportPeriod.week:
          _start = today.subtract(Duration(days: today.weekday - 1));
          _end = today;
          break;
        case _ReportPeriod.month:
          _start = DateTime(today.year, today.month);
          _end = today;
          break;
        case _ReportPeriod.year:
          _start = DateTime(today.year);
          _end = today;
          break;
        case _ReportPeriod.custom:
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
      helpText: 'Report ki tareekh select karein',
      saveText: 'Apply Karein',
    );
    if (range == null || !mounted) return;
    setState(() {
      _period = _ReportPeriod.custom;
      _start = range.start;
      _end = range.end;
      _future = _load();
    });
  }

  String get _rangeLabel {
    final localizations = MaterialLocalizations.of(context);
    final start = localizations.formatMediumDate(_start);
    if (_start == _end) return start;
    return '$start se ${localizations.formatMediumDate(_end)}';
  }

  Widget _amountCard(
    BuildContext context, {
    required String title,
    required List<Widget> rows,
    IconData? icon,
  }) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, color: theme.colorScheme.primary, size: 20),
                  const SizedBox(width: AppSpacing.sm),
                ],
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            ...rows,
          ],
        ),
      ),
    );
  }

  Widget _row(String label, int amount, {Color? color, bool strong = false}) =>
      AppAmountRow(label: label, amount: amount, color: color, strong: strong);

  Widget _countRow(String label, int count) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
    child: Row(children: [Expanded(child: Text(label)), Text('$count', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600))]),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              _periodChip('Aaj', _ReportPeriod.today),
              _periodChip('Kal', _ReportPeriod.yesterday),
              _periodChip('Hafta', _ReportPeriod.week),
              _periodChip('Mahina', _ReportPeriod.month),
              _periodChip('Saal', _ReportPeriod.year),
              ActionChip(
                avatar: const Icon(LucideIcons.calendarDays, size: 16),
                label: const Text('Custom'),
                onPressed: _customRange,
                backgroundColor: _period == _ReportPeriod.custom
                    ? colors.primaryContainer
                    : null,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(_rangeLabel, style: theme.textTheme.bodySmall),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: () => setState(() => _future = _load()),
                icon: const Icon(LucideIcons.refreshCw),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: FutureBuilder<DailyReport>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const AppLoading();
                }
                if (snapshot.hasError) {
                  return AppErrorState(
                    message: snapshot.error is StateError
                        ? (snapshot.error as StateError).message
                        : 'Report load nahi ho saki.',
                    onRetry: () => setState(() => _future = _load()),
                  );
                }
                final report = snapshot.data!;
                return ListView(
                  children: [
                    _amountCard(
                      context,
                      title: 'Sales aur Bills',
                      icon: LucideIcons.receiptText,
                      rows: [
                        _countRow('Total bills', report.billCount),
                        _row('Kul sale', report.sales, strong: true),
                        _row('Bills se wasool raqam', report.billReceived),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _amountCard(
                      context,
                      title: 'Customer Hisaab',
                      icon: LucideIcons.users,
                      rows: [
                        _row('Purana udhaar wasool', report.customerRecovery),
                        _row('Advance wasool', report.customerAdvance),
                        _row('Customer ko refund', report.customerRefund, color: colors.error),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _amountCard(
                      context,
                      title: 'Maal Wapsi',
                      icon: LucideIcons.undo2,
                      rows: [
                        _row('Kul wapsi', report.returnTotal, strong: true),
                        _row('Refund ada kiya', report.refundPaid, color: colors.error),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _amountCard(
                      context,
                      title: 'Kharchay',
                      icon: LucideIcons.wallet,
                      rows: [
                        _row('Kul kharcha', report.expenses, strong: true),
                        _row('Paid', report.expensesPaid),
                        _row('Baqi kharcha', report.expensesPending, color: report.expensesPending > 0 ? colors.error : colors.primary, strong: true),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _amountCard(
                      context,
                      title: 'Painter Hisaab',
                      icon: LucideIcons.paintbrush,
                      rows: [
                        _row('Commission bana', report.painterCommission, strong: true),
                        _row('Painter ko ada kiya', report.painterPaid),
                        _row('Painter se wasool', report.painterRecovery),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Sale, wasooli, advance aur actual payment alag hisaab hain. In raqamon ko mila kar profit nahi nikala jata.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _periodChip(String label, _ReportPeriod period) => ChoiceChip(
    label: Text(label),
    selected: _period == period,
    onSelected: (_) => _setPeriod(period),
  );
}
