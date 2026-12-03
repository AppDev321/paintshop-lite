import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/finance_chip.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../billing/presentation/widgets/bill_payment_form.dart';
import '../../accounts/controllers/accounts_controller.dart';
import '../../expenses/presentation/expenses_screen.dart';
import '../../../core/widgets/app_history_dates.dart';
import 'worker_settlement_screen.dart';
import '../models/daily_report.dart';
import '../controllers/reports_controller.dart';
import 'report_details_screen.dart';
import 'widgets/report_summary.dart';
import 'widgets/report_history_days.dart';
import 'widgets/other_payment_form.dart';
import 'widgets/closing_balance_form.dart';

enum _ReportPeriod { today, yesterday, week, month, year, custom }

class DailyReportScreen extends ConsumerStatefulWidget {
  const DailyReportScreen({super.key, this.history = false});
  final bool history;

  @override
  ConsumerState<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends ConsumerState<DailyReportScreen> {
  late _ReportPeriod _period = widget.history
      ? _ReportPeriod.yesterday
      : _ReportPeriod.today;
  late DateTime _start = widget.history ? _yesterday() : _today();
  late DateTime _end = _start;
  DateTime _yesterday() => _today().subtract(const Duration(days: 1));
  late Future<DailyReport> _future = _load();
  bool _busy = false;

  DateTime _today() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    return DateTime(now.year, now.month, now.day);
  }

  String _date(DateTime value) => value.toIso8601String().substring(0, 10);

  Future<DailyReport> _load() =>
      ref.read(reportsControllerProvider).load(_date(_start), _date(_end));

  void _refresh() => setState(() {
    if (!widget.history) {
      _start = _today();
      _end = _start;
    }
    _future = _load();
  });

  void _setPeriod(_ReportPeriod period) {
    final today = _yesterday();
    setState(() {
      _period = period;
      switch (period) {
        case _ReportPeriod.today:
          _start = today;
          _end = today;
          break;
        case _ReportPeriod.yesterday:
          _start = today;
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
      lastDate: _yesterday(),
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

  Future<void> _opening() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final controller = ref.read(reportsControllerProvider);
      final (:accounts, :workers) = await controller.opening();
      if (!mounted) return;
      if (accounts.isEmpty) {
        showAppMessage(context, 'Opening ke liye account available nahi.');
        return;
      }
      final input = await showAppBottomSheet<DailyOpeningInput>(
        context,
        heightFactor: .90,
        title: 'Aaj ki Opening',
        builder: (_) =>
            DailyOpeningForm(accounts: accounts, workerBalance: workers),
      );
      if (input == null || !mounted) return;
      await controller.saveOpening(input.amounts, input.reason, input.versions);
      if (mounted) {
        ref.invalidate(accountsControllerProvider);
        _refresh();
        showAppMessage(context, 'Opening balance update ho gaya.');
      }
    } catch (error) {
      if (mounted) showAppMessage(context, _error(error), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _otherPayment(DailyReport report) async {
    if (_busy) return;
    if (report.accounts.isEmpty) {
      showAppMessage(
        context,
        'Shop ka payment account available nahi.',
        isError: true,
      );
      return;
    }
    final input = await showAppBottomSheet<OtherPaymentInput>(
      context,
      title: 'Doosri Payment',
      heightFactor: .75,
      builder: (_) => OtherPaymentForm(accounts: report.accounts),
    );
    if (input == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(reportsControllerProvider)
          .otherPayment(input.accountId, input.amount, input.reason);
      if (mounted) {
        _refresh();
        showAppMessage(context, 'Doosri payment save ho gayi.');
      }
    } catch (error) {
      if (mounted) showAppMessage(context, _error(error), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _closing(DailyReport report) async {
    if (_busy) return;
    if (report.accounts.any((a) => !a.hasOpening)) {
      showAppMessage(
        context,
        'Pehle tamam accounts ka opening save karein.',
        isError: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final accounts = report.accounts
          .map(
            (a) => {
              'id': a.id,
              'name': a.name,
              'expected': a.expected,
              'initial': Money.format(
                (a.hasClosing ? a.actualClosing : a.ledgerBalance).clamp(
                  0,
                  99999999999,
                ),
              ),
              'allowOwnerAmount': a.category == 'cash' && !a.hasClosing,
            },
          )
          .toList();
      final amounts = await showAppBottomSheet<DailyBalanceInput>(
        context,
        title: 'Aaj ki Closing',
        builder: (_) => ClosingBalanceForm(
          accounts: accounts,
          buttonLabel: 'Closing Save Karein',
        ),
      );
      if (amounts == null || !mounted) return;
      await ref
          .read(reportsControllerProvider)
          .close(amounts.balances, amounts.ownerAmount);
      if (mounted) {
        _refresh();
        showAppMessage(context, 'Closing balance save ho gaya.');
      }
    } catch (error) {
      if (mounted) showAppMessage(context, _error(error), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _error(Object error) {
    if (error is StateError) return error.message.toString();
    if (error is FormatException) return error.message;
    return 'Report update nahi ho saki. Dobara koshish karein.';
  }

  Widget _actionCard(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback? onTap, {
    String? status,
    Color? statusColor,
    int? amount,
  }) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: theme.colorScheme.primary),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                    if (status != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      FinanceChip(status, amount: amount, color: statusColor),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              const Icon(LucideIcons.chevronRight, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openWorkers(DailyReport report) async {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => WorkerSettlementScreen(
          startDate: report.startDate,
          endDate: report.endDate,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _openExpenses() async {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Kharchay')),
          body: SafeArea(
            child: ExpensesScreen(initialDates: HistoryDates.period('Aaj')),
          ),
        ),
      ),
    );
    if (mounted) _refresh();
  }

  void _openDetails(DailyReport report) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => ReportDetailsScreen(report: report),
      ),
    );
  }

  void _openHistory() {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Purana Hisaab')),
          body: const SafeArea(child: DailyReportScreen(history: true)),
        ),
      ),
    );
  }

  Widget _dailyActions(DailyReport report) {
    final hasOpening =
        report.accounts.isNotEmpty &&
        report.accounts.every((a) => a.hasOpening);
    final hasClosing =
        report.accounts.isNotEmpty &&
        report.accounts.every((a) => a.hasClosing);
    final workerCash = report.workers.fold<int>(0, (sum, w) => sum + w.balance);
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Rozana ke kaam', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        _actionCard(
          LucideIcons.wallet,
          'Opening Balance',
          'Subah ki raqam darj karein',
          _busy ? null : _opening,
          status: hasOpening ? 'Darj ho gayi' : 'Abhi baqi',
          statusColor: hasOpening ? colors.primary : null,
        ),
        const SizedBox(height: AppSpacing.sm),
        _actionCard(
          LucideIcons.calculator,
          'Closing Balance',
          'Din ke akhir ki raqam gin kar darj karein',
          _busy ? null : () => _closing(report),
          status: hasClosing ? 'Darj ho gayi' : 'Abhi baqi',
          statusColor: hasClosing ? colors.primary : null,
        ),
        const SizedBox(height: AppSpacing.sm),
        _actionCard(
          LucideIcons.users,
          'Worker Hisaab',
          'Worker se len den karein',
          _busy ? null : () => _openWorkers(report),
          status: 'Worker balance',
          amount: workerCash,
          statusColor: workerCash < 0 ? colors.error : colors.primary,
        ),
        const SizedBox(height: AppSpacing.sm),
        _actionCard(
          LucideIcons.receiptText,
          'Kharchay',
          'Naya kharcha aur payment',
          _busy ? null : _openExpenses,
          status: 'Aaj ada kiya',
          amount: report.expensesPaid,
          statusColor: colors.error,
        ),
        const SizedBox(height: AppSpacing.sm),
        _actionCard(
          LucideIcons.banknote,
          'Doosri Payment',
          'Doosri raqam ada karein',
          _busy ? null : () => _otherPayment(report),
          status: 'Aaj ada kiya',
          amount: report.otherPayments,
          statusColor: colors.error,
        ),
      ],
    );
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
          if (widget.history)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final item in [
                    ('Kal', _ReportPeriod.yesterday),
                    ('Hafta', _ReportPeriod.week),
                    ('Mahina', _ReportPeriod.month),
                    ('Saal', _ReportPeriod.year),
                  ]) ...[
                    _periodChip(item.$1, item.$2),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  ActionChip(
                    avatar: const Icon(LucideIcons.calendarDays, size: 16),
                    label: const Text('Custom'),
                    onPressed: _customRange,
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Text(_rangeLabel, style: theme.textTheme.bodySmall),
              ),
              IconButton(
                tooltip: 'Dobara load karein',
                onPressed: _busy ? null : _refresh,
                icon: const Icon(LucideIcons.refreshCw),
              ),
            ],
          ),
          Expanded(
            child: FutureBuilder<DailyReport>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const AppLoading();
                }
                if (snapshot.hasError) {
                  return AppErrorState(
                    message: _error(snapshot.error!),
                    onRetry: _refresh,
                  );
                }
                final report = snapshot.data!;
                return ListView(
                  key: ValueKey('${report.startDate}:${report.endDate}'),
                  children: [
                    if (report.sync.failed > 0 ||
                        report.sync.conflicts > 0 ||
                        (report.sync.lastSyncedAt != null &&
                            report.sync.incomplete))
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Text(
                            'Sync ka hisaab check karein: ${report.sync.pending} baqi, ${report.sync.failed} failed, ${report.sync.conflicts} conflicts.',
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      ),
                    reportCashOverview(context, report),
                    const SizedBox(height: AppSpacing.lg),
                    if (!widget.history) ...[
                      _dailyActions(report),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    _actionCard(
                      LucideIcons.receiptText,
                      widget.history
                          ? 'Period ka mukammal hisaab'
                          : 'Aaj ki mukammal tafseel',
                      'Sales, customers, painters aur accounts',
                      () => _openDetails(report),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (!widget.history)
                      _actionCard(
                        LucideIcons.history,
                        'Purana Hisaab',
                        'Kal, hafta, mahina aur saal',
                        _openHistory,
                      )
                    else ...[
                      const SizedBox(height: AppSpacing.md),
                      ReportHistoryDays(
                        key: ValueKey(
                          'days:${report.startDate}:${report.endDate}',
                        ),
                        start: report.startDate,
                        end: report.endDate,
                        onDetails: _openDetails,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    reportPrintActions(report),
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
