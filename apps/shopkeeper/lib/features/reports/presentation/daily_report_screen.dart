import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_amount_row.dart';
import '../../../core/widgets/finance_chip.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../billing/data/billing_repository.dart';
import '../../billing/presentation/widgets/bill_payment_form.dart';
import '../../accounts/controllers/accounts_controller.dart';
import '../data/reports_repository.dart';
import '../../expenses/presentation/expenses_screen.dart';
import '../../../core/widgets/app_history_dates.dart';
import 'worker_settlement_screen.dart';
import '../models/daily_report.dart';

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
      ref.read(reportsRepositoryProvider).summary(_date(_start), _date(_end));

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
      final repo = ref.read(billingRepositoryProvider);
      var accounts = await repo.openingAccounts();
      if (accounts.isEmpty) accounts = await repo.openingAccounts(edit: true);
      final workers = await repo.workerOpeningBalance();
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
      await repo.openDay(
        input.amounts,
        reason: input.reason,
        versions: input.versions,
      );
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
    final input = await showAppBottomSheet<_OtherPaymentInput>(
      context,
      title: 'Doosri Payment',
      heightFactor: .75,
      builder: (_) => _OtherPaymentForm(accounts: report.accounts),
    );
    if (input == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(reportsRepositoryProvider)
          .recordOtherPayment(
            accountId: input.accountId,
            amount: input.amount,
            reason: input.reason,
          );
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
      final amounts = await showAppBottomSheet<_DailyBalanceInput>(
        context,
        title: 'Aaj ki Closing',
        builder: (_) => _BalanceForm(
          accounts: accounts,
          buttonLabel: 'Closing Save Karein',
        ),
      );
      if (amounts == null || !mounted) return;
      await ref
          .read(reportsRepositoryProvider)
          .saveClosings(amounts.balances, withdrawal: amounts.ownerAmount);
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

  pw.Widget _pdfRow(String label, int amount) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 4),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Expanded(child: pw.Text(label)),
        pw.Text('Rs. ${Money.format(amount)}'),
      ],
    ),
  );

  Future<Uint8List> _pdf(DailyReport report) async {
    final expenses = await ref
        .read(reportsRepositoryProvider)
        .expenseDetails(report.startDate, report.endDate);
    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Page ${context.pageNumber} / ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
        build: (_) => [
          pw.Text(
            'Paint Shop - Business Report',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Text('${report.startDate}  to  ${report.endDate}'),
          pw.SizedBox(height: 18),
          pw.Text(
            'Sales & Bills',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Sales ki tadaad'),
                pw.Text('${report.billCount}'),
              ],
            ),
          ),
          _pdfRow('Business opening balance', report.businessOpening),
          _pdfRow('Total money in', report.cashIn),
          _pdfRow('Total money out', report.cashOut),
          if (report.openingChange != 0)
            _pdfRow('Opening balance difference', report.openingChange),
          _pdfRow('Business balance at period end', report.businessBalance),
          for (final movement in report.cashMovements)
            _pdfRow(
              '${_cashLabel(movement.type)} ${movement.person}',
              movement.amount,
            ),
          _pdfRow('Total sales', report.sales),
          _pdfRow('Received against bills', report.billReceived),
          _pdfRow('Net sales after returns', report.sales - report.returnTotal),
          pw.SizedBox(height: 10),
          pw.Text(
            'Customer & Returns',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          _pdfRow('Customer recovery', report.customerRecovery),
          _pdfRow('Customer advances', report.customerAdvance),
          _pdfRow('Customer refunds', report.customerRefund),
          _pdfRow('Returns total', report.returnTotal),
          _pdfRow('Returns adjusted against dues', report.returnOffset),
          _pdfRow('Return refunds paid', report.refundPaid),
          pw.SizedBox(height: 10),
          pw.Text(
            'Expenses & Painter',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          _pdfRow('Expenses accrued', report.expenses),
          _pdfRow('Expenses paid', report.expensesPaid),
          _pdfRow('Expenses pending', report.expensesPending),
          ...report.expenseCategories.map(
            (e) =>
                _pdfRow('${e.name} (paid ${Money.format(e.paid)})', e.amount),
          ),
          _pdfRow('Painter commission', report.painterCommission),
          _pdfRow('Painter payments', report.painterPaid),
          _pdfRow('Painter recovery', report.painterRecovery),
          pw.SizedBox(height: 10),
          pw.Text(
            'Owner & Transfers',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          _pdfRow('Owner contribution', report.ownerContribution),
          _pdfRow('Owner withdrawal', report.ownerWithdrawal),
          _pdfRow('Doosri payment', report.otherPayments),
          _pdfRow('Account transfers (not income)', report.transfers),
          _pdfRow(
            'Worker settlements (included in transfers)',
            report.workerSettlements,
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'Account Balances',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.TableHelper.fromTextArray(
            headers: [
              'Account',
              'Opening',
              'In',
              'Out',
              'Expected',
              'Actual',
              'Difference',
            ],
            data: report.accounts
                .map(
                  (a) => [
                    a.name,
                    Money.format(a.opening),
                    Money.format(a.incoming),
                    Money.format(a.outgoing),
                    Money.format(a.expected),
                    a.hasClosing ? Money.format(a.actualClosing) : '-',
                    a.hasClosing ? Money.format(a.difference) : '-',
                  ],
                )
                .toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 8),
          ),
          for (final account in report.accounts) ...[
            pw.SizedBox(height: 8),
            pw.Text(
              account.name,
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            _pdfRow('Balance at period end', account.ledgerBalance),
            _pdfRow('Full period incoming', account.fullIncoming),
            _pdfRow('Full period outgoing', account.fullOutgoing),
            if (account.hasOpening)
              _pdfRow(
                'Recorded balance difference',
                account.ledgerBalance - account.expected,
              ),
            if (!account.hasOpening) pw.Text('Opening not recorded'),
          ],
          if (expenses.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'Individual Expenses',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            pw.TableHelper.fromTextArray(
              headers: [
                'Date',
                'Expense',
                'Total',
                'Paid',
                'Pending',
                'Status',
              ],
              data: expenses
                  .map(
                    (e) => [
                      e.date,
                      e.name,
                      Money.format(e.accrued),
                      Money.format(e.paid),
                      Money.format(e.pending),
                      e.cancelled
                          ? 'Cancelled'
                          : e.pending == 0
                          ? 'Paid'
                          : 'Pending',
                    ],
                  )
                  .toList(),
              cellStyle: const pw.TextStyle(fontSize: 8),
            ),
          ],
          if (report.expenseCategories.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'Expense Categories',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            pw.TableHelper.fromTextArray(
              headers: ['Category', 'Total', 'Paid', 'Pending'],
              data: report.expenseCategories
                  .map(
                    (e) => [
                      e.name,
                      Money.format(e.amount),
                      Money.format(e.paid),
                      Money.format(e.pending),
                    ],
                  )
                  .toList(),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              cellStyle: const pw.TextStyle(fontSize: 8),
            ),
          ],
          if (report.painters.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'Painter-wise Performance',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            pw.TableHelper.fromTextArray(
              headers: [
                'Painter',
                'Sales',
                'Commission',
                'Paid',
                'Recovery',
                'Balance',
              ],
              data: report.painters
                  .map(
                    (p) => [
                      p.name,
                      '${p.billCount}',
                      Money.format(p.commission),
                      Money.format(p.paid),
                      Money.format(p.recovery),
                      Money.format(p.balance),
                    ],
                  )
                  .toList(),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              cellStyle: const pw.TextStyle(fontSize: 8),
            ),
          ],
          if (report.workers.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'Worker-held Business Funds (separate from shop cash)',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            for (final worker in report.workers) ...[
              pw.Text(
                worker.name,
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              _pdfRow('Total incoming', worker.incoming),
              _pdfRow('Total outgoing', worker.outgoing),
              _pdfRow('Current balance', worker.balance),
            ],
          ],
          if (report.sync.incomplete)
            pw.Text(
              'SYNC WARNING: ${report.sync.pending} pending, ${report.sync.failed} failed, ${report.sync.conflicts} conflicts. ${report.sync.stale ? 'Last successful sync is older than 24 hours.' : ''}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          pw.SizedBox(height: 14),
          pw.Text(
            'Sales, recoveries, advances and actual receipts are separate figures. Transfers are not income or expenses.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );
    return document.save();
  }

  Future<void> _print(DailyReport report) async {
    final bytes = await _pdf(report);
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  Future<void> _share(DailyReport report) async {
    final bytes = await _pdf(report);
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'paint-shop-report-${report.startDate}.pdf',
    );
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required List<Widget> rows,
    IconData? icon,
  }) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        leading: Icon(
          icon ?? LucideIcons.receiptText,
          color: theme.colorScheme.primary,
        ),
        title: Text(title, style: theme.textTheme.titleMedium),
        childrenPadding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ],
      ),
    );
  }

  Widget _row(String label, int amount, {Color? color, bool strong = false}) =>
      AppAmountRow(label: label, amount: amount, color: color, strong: strong);

  String _cashLabel(String type) => switch (type) {
    'bill_sale' || 'bill_payment' => 'Sale ki payment',
    'customer_recovery' || 'recovery' => 'Customer se udhaar wasool',
    'customer_advance' => 'Customer ka advance',
    'painter_payment' => 'Painter ko commission payment',
    'painter_advance' => 'Painter ko advance',
    'painter_recovery' => 'Painter se raqam wasool',
    'expense_payment' => 'Kharcha ada kiya',
    'return_refund' || 'return_refund_payment' => 'Maal wapsi refund',
    'owner_transaction' => 'Malik ki raqam',
    'account_adjustment' => 'Balance adjustment (sale nahi)',
    'daily_opening_reconcile' => 'Opening raqam ka farq',
    'account_opening' => 'Account ki shuru ki raqam',
    'other_payment' => 'Doosri payment',
    final value => value.replaceAll('_', ' '),
  };

  Widget _cashOverview(DailyReport report) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Shop ki kul mojood raqam', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            Text('Rs. ${Money.format(report.businessBalance)}',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: report.businessBalance < 0 ? colors.error : colors.primary)),
            const SizedBox(height: AppSpacing.md),
            Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
                FinanceChip('Opening', amount: report.businessOpening),
                FinanceChip('↓ Raqam aayi', amount: report.cashIn, color: colors.primary),
                FinanceChip('↑ Raqam gayi', amount: report.cashOut, color: colors.error),
                if (report.openingChange != 0)
                  FinanceChip('Opening ka farq', amount: report.openingChange),
            ]),
            const SizedBox(height: AppSpacing.sm),
            Text('Cash, bank, wallet aur worker cash shamil hain.', style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _cashDirection(DailyReport report, bool incoming) {
    final theme = Theme.of(context);
    final color = incoming
        ? theme.colorScheme.primary
        : theme.colorScheme.error;
    final grouped = <String, int>{};
    for (final movement in report.cashMovements) {
      if (incoming ? movement.amount <= 0 : movement.amount >= 0) continue;
      final name = _cashLabel(movement.type);
      final label = movement.person.isEmpty
          ? name
          : '$name · ${movement.person}';
      grouped.update(
        label,
        (value) => value + movement.amount.abs(),
        ifAbsent: () => movement.amount.abs(),
      );
    }
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  incoming
                      ? LucideIcons.arrowDownLeft
                      : LucideIcons.arrowUpRight,
                  color: color,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    incoming ? 'Raqam aayi' : 'Raqam gayi',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Rs. ${Money.format(incoming ? report.cashIn : report.cashOut)}',
              style: theme.textTheme.headlineSmall?.copyWith(color: color),
            ),
            const Divider(height: 24),
            for (final entry in grouped.entries) ...[
              _row(entry.key, entry.value, color: color),
              const SizedBox(height: AppSpacing.xs),
            ],
            if (grouped.isEmpty) const Text('Koi entry nahi.'),
          ],
        ),
      ),
    );
  }

  Widget _accountSection(DailyReport report) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return _section(context, title: 'Account-wise Hisaab', icon: LucideIcons.landmark,
      rows: [
        for (final account in report.accounts) ...[
          Text(account.name, style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
            FinanceChip('Opening', amount: account.opening),
            FinanceChip('↓ Aayi', amount: account.incoming, color: colors.primary),
            FinanceChip('↑ Gayi', amount: account.outgoing, color: colors.error),
          ]),
          _row('Hisaab ke mutabiq', account.expected, strong: true,
            color: account.expected < 0 ? colors.error : colors.primary),
          if (!account.hasOpening)
            const FinanceChip('Opening darj nahi hui'),
          if (account.expected != account.opening + account.incoming - account.outgoing)
            _row('Opening ka farq', account.expected - account.opening - account.incoming + account.outgoing),
          if (account.ledgerBalance != account.expected)
            _row('Mojooda raqam', account.ledgerBalance),
          if (account.hasClosing) ...[
            _row('Asal closing', account.actualClosing),
            FinanceChip(account.difference == 0 ? 'Hisaab mil gaya' : 'Closing ka farq',
              amount: account.difference,
              color: account.difference == 0 ? colors.primary : colors.error),
          ] else
            const FinanceChip('Closing abhi baqi'),
          const SizedBox(height: AppSpacing.sm),
          const Divider(),
        ],
        if (report.accounts.isEmpty) const Text('Koi active account nahi.'),
      ],
    );
  }

  Widget _printActions(DailyReport report) => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () => _print(report),
          icon: const Icon(LucideIcons.printer),
          label: const Text('Print'),
        ),
      ),
      const SizedBox(width: AppSpacing.sm),
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () => _share(report),
          icon: const Icon(LucideIcons.share2),
          label: const Text('Share PDF'),
        ),
      ),
    ],
  );

  Widget _actionCard(
    IconData icon, String title, String subtitle, VoidCallback? onTap,
    {String? status, Color? statusColor, int? amount}
  ) {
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
                decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: theme.colorScheme.primary),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Column(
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
              )),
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Mukammal Hisaab')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                Text(
                  '${report.startDate} se ${report.endDate}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                _cashOverview(report),
                const SizedBox(height: AppSpacing.md),
                _cashDirection(report, true),
                const SizedBox(height: AppSpacing.md),
                _cashDirection(report, false),
                const SizedBox(height: AppSpacing.md),
                _section(
                  context,
                  title: 'Sales Report',
                  icon: LucideIcons.receiptText,
                  rows: [
                    Row(
                      children: [
                        const Expanded(child: Text('Sales ki tadaad')),
                        Text(
                          '${report.billCount}',
                          style: theme.textTheme.titleMedium,
                        ),
                      ],
                    ),
                    _row('Kul sale', report.sales, strong: true),
                    _row('Sales se wasool raqam', report.billReceived),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _section(
                  context,
                  title: 'Customer Hisaab',
                  icon: LucideIcons.users,
                  rows: [
                    _row('Purana udhaar wasool', report.customerRecovery),
                    _row('Advance wasool', report.customerAdvance),
                    _row(
                      'Customer refunds',
                      report.customerRefund,
                      color: colors.error,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _section(
                  context,
                  title: 'Maal Wapsi',
                  icon: LucideIcons.undo2,
                  rows: [
                    _row('Kul wapsi', report.returnTotal, strong: true),
                    _row('Udhaar mein adjust', report.returnOffset),
                    _row(
                      'Refund ada kiya',
                      report.refundPaid,
                      color: colors.error,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _section(
                  context,
                  title: 'Kharchay',
                  icon: LucideIcons.wallet,
                  rows: [
                    _row('Naya kharcha', report.expenses, strong: true),
                    _row('Ada kiya', report.expensesPaid, color: colors.error),
                    _row(
                      'Kul baqi kharcha',
                      report.expensesPending,
                      color: report.expensesPending > 0
                          ? colors.error
                          : colors.primary,
                      strong: true,
                    ),
                    for (final category in report.expenseCategories) ...[
                      const Divider(),
                      Text(category.name, style: theme.textTheme.titleSmall),
                      _row('Total', category.amount),
                      _row('Ada kiya', category.paid),
                      _row(
                        'Pending',
                        category.pending,
                        color: category.pending > 0
                            ? colors.error
                            : colors.primary,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _section(
                  context,
                  title: 'Painter Hisaab',
                  icon: LucideIcons.paintbrush,
                  rows: [
                    _row(
                      'Commission bana',
                      report.painterCommission,
                      strong: true,
                    ),
                    _row('Painter ko ada kiya', report.painterPaid, color: colors.error),
                    _row('Painter se wasool', report.painterRecovery, color: colors.primary),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _section(
                  context,
                  title: 'Owner aur Doosri Payments',
                  icon: LucideIcons.walletCards,
                  rows: [
                    _row(
                      'Owner ne shop mein paise dale',
                      report.ownerContribution,
                    ),
                    _row('Owner ne paise nikale', report.ownerWithdrawal, color: colors.error),
                    _row('Doosri Payment', report.otherPayments, color: colors.error),
                    _row('Account transfers (income nahi)', report.transfers),
                    _row(
                      'Worker settlements (included in transfers)',
                      report.workerSettlements,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _accountSection(report),
                const SizedBox(height: AppSpacing.md),
                _section(
                  context,
                  title: 'Worker ka tafseeli hisaab',
                  icon: LucideIcons.users,
                  rows: [
                    const Text(
                      'Yeh raqam worker ke paas mojood business funds hain; shop cash mein dobara count nahi hoti.',
                    ),
                    for (final worker in report.workers) ...[
                      const Divider(),
                      Text(worker.name, style: theme.textTheme.titleSmall),
                      _row('Kul aayi raqam', worker.incoming, color: colors.primary),
                      _row('Kul gayi raqam', worker.outgoing, color: colors.error),
                      _row(
                        worker.balance >= 0
                            ? 'Worker ke paas shop ki raqam'
                            : 'Shop ne worker ko dene hain',
                        worker.balance.abs(),
                        strong: true,
                      ),
                    ],
                    if (report.workers.isEmpty)
                      const Text('Koi worker cash balance record nahi hai.'),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Sale, wasooli, advance aur actual payment alag hisaab hain. Transfers income ya expense nahi hain. Yeh report profit ya inventory report nahi hai.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),

                if (report.corrections.isNotEmpty)
                  _section(
                    context,
                    title: 'Tabdeeliyon ka record',
                    icon: LucideIcons.history,
                    rows: [
                      for (final item in report.corrections)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(item.action),
                          subtitle: Text(
                            '${item.date} · ${item.worker} ${item.reason}',
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: AppSpacing.md),
                _printActions(report),
              ],
            ),
          ),
        ),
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
          status: 'Worker balance', amount: workerCash,
          statusColor: workerCash < 0 ? colors.error : colors.primary,
        ),
        const SizedBox(height: AppSpacing.sm),
        _actionCard(
          LucideIcons.receiptText,
          'Kharchay',
          'Naya kharcha aur payment',
          _busy ? null : _openExpenses,
          status: 'Aaj ada kiya', amount: report.expensesPaid, statusColor: colors.error,
        ),
        const SizedBox(height: AppSpacing.sm),
        _actionCard(
          LucideIcons.banknote,
          'Doosri Payment',
          'Doosri raqam ada karein',
          _busy ? null : () => _otherPayment(report),
          status: 'Aaj ada kiya', amount: report.otherPayments, statusColor: colors.error,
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
                    _cashOverview(report),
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
                      _ReportHistoryDays(
                        key: ValueKey(
                          'days:${report.startDate}:${report.endDate}',
                        ),
                        start: report.startDate,
                        end: report.endDate,
                        onDetails: _openDetails,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    _printActions(report),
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

class _ReportHistoryDays extends ConsumerStatefulWidget {
  const _ReportHistoryDays({
    super.key,
    required this.start,
    required this.end,
    required this.onDetails,
  });
  final String start, end;
  final void Function(DailyReport) onDetails;
  @override
  ConsumerState<_ReportHistoryDays> createState() => _ReportHistoryDaysState();
}

class _ReportHistoryDaysState extends ConsumerState<_ReportHistoryDays> {
  final _reports = <DailyReport>[];
  bool _busy = false, _more = true, _error = false;

  @override
  void initState() {
    super.initState();
    _next();
  }

  Future<void> _next() async {
    if (_busy || !_more) return;
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      final repo = ref.read(reportsRepositoryProvider);
      final days = await repo.historyDays(
        widget.start,
        widget.end,
        before: _reports.isEmpty ? '' : _reports.last.startDate,
      );
      final page = <DailyReport>[];
      for (final day in days.take(20)) {
        page.add(await repo.summary(day, day));
        if (!mounted) return;
      }
      if (!mounted) return;
      setState(() {
        _reports.addAll(page);
        _more = days.length > 20;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Tareekh ke mutabiq hisaab',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: AppSpacing.sm),
      for (final report in _reports)
        Card(
          child: ListTile(
            leading: const Icon(LucideIcons.calendarDays),
            title: Text(report.startDate),
            subtitle: Text(
              'Akhir mein: Rs. ${Money.format(report.businessBalance)}',
            ),
            trailing: const Icon(LucideIcons.chevronRight),
            onTap: () => widget.onDetails(report),
          ),
        ),
      if (_busy)
        const AppLoading()
      else if (_error)
        TextButton(onPressed: _next, child: const Text('Dobara koshish karein'))
      else if (_reports.isEmpty)
        const AppEmptyState(message: 'Is muddat mein koi hisaab nahi.')
      else if (_more)
        TextButton(
          onPressed: _next,
          child: const Text('Aur tareekhein dekhein'),
        ),
    ],
  );
}

class _OtherPaymentInput {
  const _OtherPaymentInput(this.accountId, this.amount, this.reason);
  final String accountId, reason;
  final int amount;
}

class _OtherPaymentForm extends StatefulWidget {
  const _OtherPaymentForm({required this.accounts});
  final List<AccountDailyReport> accounts;

  @override
  State<_OtherPaymentForm> createState() => _OtherPaymentFormState();
}

class _OtherPaymentFormState extends State<_OtherPaymentForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  late String? _account =
      widget.accounts.where((a) => a.category == 'cash').firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSelectionField(
          label: 'Payment kis account se hui?',
          value: _account,
          options: [
            for (final account in widget.accounts)
              AppSelectionOption(account.id, account.name),
          ],
          onChanged: (value) => setState(() => _account = value),
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: _amount,
          label: 'Raqam',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (value) {
            try {
              if (Money.parse(value ?? '') > 0) return null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
            return 'Raqam zero se zyada honi chahiye.';
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: _reason,
          label: 'Payment ki wajah (lazmi)',
          validator: (value) =>
              (value ?? '').trim().isEmpty ? 'Wajah lazmi likhein.' : null,
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Payment Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _account == null
              ? null
              : () {
                  if (!_form.currentState!.validate()) return;
                  Navigator.pop(
                    context,
                    _OtherPaymentInput(
                      _account!,
                      Money.parse(_amount.text),
                      _reason.text.trim(),
                    ),
                  );
                },
        ),
      ],
    ),
  );
}

class _DailyBalanceInput {
  const _DailyBalanceInput(this.balances, this.ownerAmount);
  final Map<String, int> balances;
  final int ownerAmount;
}

class _BalanceForm extends StatefulWidget {
  const _BalanceForm({required this.accounts, required this.buttonLabel})
    : opening = false;
  final List<Map<String, Object?>> accounts;
  final String buttonLabel;
  final bool opening;

  @override
  State<_BalanceForm> createState() => _BalanceFormState();
}

class _BalanceFormState extends State<_BalanceForm> {
  final _form = GlobalKey<FormState>();
  final _owner = TextEditingController(text: '0');
  late final _fields = {
    for (final account in widget.accounts)
      account['id']! as String: TextEditingController(
        text: account['initial'] as String? ?? '0',
      ),
  };

  Map<String, Object?>? get _cash {
    for (final account in widget.accounts) {
      if (widget.opening
          ? (account['name'] as String).startsWith('Cash in Hand')
          : account['allowOwnerAmount'] == true) {
        return account;
      }
    }
    return null;
  }

  int? _parse(String value) {
    try {
      return Money.parse(value);
    } on FormatException {
      return null;
    }
  }

  @override
  void dispose() {
    _owner.dispose();
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cash = _cash;
    final colors = theme.colorScheme;
    final withdrawal = _parse(_owner.text) ?? 0;
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FinanceChip('Accounts ka hisaab (worker ke baghair)', amount: widget.accounts.fold<int>(0, (sum, a) => sum + (a['expected'] as int? ?? 0))),
          const SizedBox(height: AppSpacing.md),
          if (cash != null) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.opening
                          ? 'Malik ghar se raqam laya?'
                          : 'Malik ghar kitni raqam le ja raha hai?',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      widget.opening
                          ? 'Yeh sale nahi hai.'
                          : 'Yeh shop ka kharcha nahi hai.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      label: 'Raqam (Rs.)',
                      controller: _owner,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (value) {
                        final amount = _parse(value ?? '');
                        final initial =
                            _parse(cash['initial'] as String? ?? '0') ?? 0;
                        return amount == null ||
                                amount < 0 ||
                                (!widget.opening && amount > initial)
                            ? 'Sahi raqam likhein.'
                            : null;
                      },
                      onChanged: (value) {
                        final amount = _parse(value);
                        final initial =
                            _parse(cash['initial'] as String? ?? '0') ?? 0;
                        if (amount != null &&
                            amount >= 0 &&
                            (widget.opening || amount <= initial)) {
                          _fields[cash['id']]!.text = Money.format(
                            initial + (widget.opening ? amount : -amount),
                          );
                        }
                        setState(() {});
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          Text(
            widget.opening
                ? 'Actual opening raqam'
                : 'Shop mein baqi actual raqam',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Raqam gin kar confirm karein. Farq report mein alag nazar aayega.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          for (final account in widget.accounts) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(account['name']! as String, style: theme.textTheme.titleMedium),
                  AppAmountRow(label: 'Hisaab ke mutabiq', amount: (account['expected'] as int? ?? 0) - (account == cash ? withdrawal : 0)),
                  const SizedBox(height: AppSpacing.sm),
                  AppTextField(
                    label: 'Asal raqam (Rs.)',
                    controller: _fields[account['id']],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    validator: (value) {
                      final amount = _parse(value ?? '');
                      return amount == null || amount < 0 ? 'Sahi balance likhein.' : null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (_parse(_fields[account['id']]!.text) != null)
                    FinanceChip('Farq',
                      amount: _parse(_fields[account['id']]!.text)! -
                        ((account['expected'] as int? ?? 0) - (account == cash ? withdrawal : 0)),
                      color: _parse(_fields[account['id']]!.text) ==
                        ((account['expected'] as int? ?? 0) - (account == cash ? withdrawal : 0))
                        ? colors.primary : colors.error),
                ]),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          AppButton(
            label: widget.buttonLabel,
            icon: LucideIcons.check,
            fullWidth: true,
            onPressed: () {
              if (_form.currentState!.validate()) {
                Navigator.pop(
                  context,
                  _DailyBalanceInput({
                    for (final entry in _fields.entries)
                      entry.key: Money.parse(entry.value.text),
                  }, cash == null ? 0 : Money.parse(_owner.text)),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
