import '../../../../core/widgets/app_date_group.dart';
import '../../../billing/presentation/screens/bill_details_screen.dart';
import '../../../billing/presentation/screens/bill_history_screen.dart';
import '../../../expenses/presentation/expenses_screen.dart';
import '../../../expenses/presentation/expense_details.dart';
import '../../../returns/presentation/returns_screen.dart';

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_history_dates.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/account.dart';

enum HistoryAction { edit, deactivate }

class AccountHistory extends StatefulWidget {
  const AccountHistory({
    super.key,
    required this.account,
    required this.load,
    required this.canManage,
    required this.loadPeriod,
    required this.loadGroups,
    this.initialDates,
  });

  final Account account;
  final HistoryDates? initialDates;
  final Future<List<AccountTransaction>> Function(
    int offset,
    String start,
    String end,
    String group,
  )
  load;
  final Future<List<AccountMovementGroup>> Function(String start, String end)
  loadGroups;
  final bool canManage;
  final Future<AccountPeriod> Function(String start, String end) loadPeriod;

  @override
  State<AccountHistory> createState() => _AccountHistoryState();
}

class _AccountHistoryState extends State<AccountHistory> {
  late HistoryDates _dates = widget.initialDates ?? HistoryDates.period('Aaj');
  late Future<List<AccountMovementGroup>> _groups = widget.loadGroups(
    _dates.start,
    _dates.end,
  );
  late Future<AccountPeriod> _period = widget.loadPeriod(
    _dates.start,
    _dates.end,
  );
  Account get account => widget.account;

  void _openGroup(AccountMovementGroup group) {
    final dates = _dates;
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(group.label)),
          body: SafeArea(
            child: _GroupHistory(
              account: account,
              dates: dates,
              group: group,
              load: widget.load,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<AccountMovementGroup>>(
    future: _groups,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const AppLoading();
      }
      if (snapshot.hasError) {
        return const AppErrorState(message: 'Hisaab load nahi hua.');
      }
      if (!snapshot.hasData) {
        return const AppLoading();
      }
      final groups = snapshot.data!;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.canManage) ...[
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Edit Karein',
                    icon: Icons.edit_outlined,
                    style: AppButtonStyle.secondary,
                    onPressed: !account.active
                        ? null
                        : () => Navigator.pop(context, HistoryAction.edit),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton(
                    label: 'Account Hatayein',
                    icon: LucideIcons.trash2,
                    style: AppButtonStyle.text,
                    onPressed: account.balance != 0
                        ? null
                        : () =>
                              Navigator.pop(context, HistoryAction.deactivate),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          AppHistoryDates(
            value: _dates,
            onChanged: (value) => setState(() {
              _dates = value;
              _groups = widget.loadGroups(value.start, value.end);
              _period = widget.loadPeriod(value.start, value.end);
            }),
          ),
          const SizedBox(height: AppSpacing.md),
          FutureBuilder<AccountPeriod>(
            future: _period,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const AppErrorState(
                  message: 'Period ka hisaab load nahi hua.',
                );
              }
              if (snapshot.connectionState == ConnectionState.waiting ||
                  !snapshot.hasData) {
                return const AppLoading();
              }
              final p = snapshot.data!;
              return Card(
                margin: EdgeInsets.zero,
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Akhir mein baqi',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Rs. ${Money.format(p.closing)}',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: p.closing < 0
                                  ? AppColors.error
                                  : AppColors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      ReportMetrics(
                        items: [
                          ReportMetric('Opening', p.opening),
                          ReportMetric(
                            'Raqam aayi',
                            p.incoming,
                            color: AppColors.primary,
                          ),
                          ReportMetric(
                            'Raqam gayi',
                            p.outgoing,
                            color: AppColors.error,
                          ),
                        ],
                      ),
                      if (p.openingChange != 0) ...[
                        const SizedBox(height: AppSpacing.sm),
                        ReportMetrics(
                          items: [
                            ReportMetric('Opening ka farq', p.openingChange),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          if (groups.isEmpty)
            const AppEmptyState(
              message: 'Abhi koi entry nahi hai.',
              icon: Icons.receipt_long_outlined,
            )
          else ...[
            Text(
              'Raqam ki tafseel',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final group in groups)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openGroup(group),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  group.label,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                              Text(
                                '${group.count} entries',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              const Icon(LucideIcons.chevronRight, size: 16),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          ReportMetrics(
                            items: [
                              if (group.incoming > 0)
                                ReportMetric(
                                  'Raqam aayi',
                                  group.incoming,
                                  color: AppColors.primary,
                                ),
                              if (group.outgoing > 0)
                                ReportMetric(
                                  'Raqam gayi',
                                  group.outgoing,
                                  color: AppColors.error,
                                ),
                              if (group.incoming == 0 && group.outgoing == 0)
                                const ReportMetric('Raqam', 0),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      );
    },
  );
}

class _TransactionCard extends StatelessWidget {
  const _TransactionCard({required this.account, required this.transaction});
  final Account account;
  final AccountTransaction transaction;

  String get _time {
    final date = DateTime.tryParse(transaction.createdAt);
    if (date == null) return transaction.businessDate;
    final pk = date.toUtc().add(const Duration(hours: 5));
    final hour = pk.hour % 12 == 0 ? 12 : pk.hour % 12;
    final minute = pk.minute.toString().padLeft(2, '0');
    final recorded = HistoryDates.date(pk);
    return '$recorded · $hour:$minute ${pk.hour < 12 ? 'AM' : 'PM'}';
  }

  void _details(BuildContext context) {
    final t = transaction;
    showAppBottomSheet<void>(
      context,
      title: 'Len den ki tafseel',
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final color = t.amount >= 0 ? AppColors.primary : AppColors.error;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              margin: EdgeInsets.zero,
              color: color.withValues(alpha: .07),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.typeLabel, style: theme.textTheme.labelLarge),
                    const SizedBox(height: AppSpacing.sm),
                    Text(t.title, style: theme.textTheme.titleLarge),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      '${t.amount >= 0 ? '+' : '-'} Rs. ${Money.format(t.amount.abs())}',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (t.saleNumber.isNotEmpty) _detail('Sale no.', t.saleNumber),
            if (t.person.isNotEmpty)
              _detail(
                t.kind.startsWith('painter_') ? 'Painter' : 'Customer',
                t.person,
              ),
            if (t.sourceTotal != null)
              _detail(
                'Kul raqam (mojooda)',
                'Rs. ${Money.format(t.sourceTotal!)}',
              ),
            _detail('Account', account.name),
            _detail('Hisaab ki tareekh', t.businessDate),
            _detail('Darj karne ka waqt (PKT)', _time),
            if (t.worker.isNotEmpty) _detail('Darj kiya', t.worker),
            if (t.counterpart.isNotEmpty)
              _detail(
                t.amount >= 0 ? 'Kis account se' : 'Kis account mein',
                t.counterpart,
              ),
            if (t.sourceNote.isNotEmpty) _detail('Note', t.sourceNote),
            if (t.reason.isNotEmpty && t.reason != t.sourceNote)
              _detail('Wajah', t.reason),
            const SizedBox(height: AppSpacing.md),
            Text('Account ka balance', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            ReportMetrics(
              items: [
                ReportMetric(
                  'Pehle balance',
                  t.runningBalance - t.amount,
                  color: t.runningBalance - t.amount < 0
                      ? AppColors.error
                      : null,
                ),
                ReportMetric(
                  'Entry ke baad',
                  t.runningBalance,
                  color: t.runningBalance < 0
                      ? AppColors.error
                      : AppColors.primary,
                ),
              ],
            ),
            if (t.sourceId != null && t.kind == 'expense_payment') ...[
              const SizedBox(height: AppSpacing.md),
              AppButton(
                label: 'Kharchay ki details dekhein',
                icon: LucideIcons.receiptText,
                fullWidth: true,
                onPressed: () => openExpenseDetails(sheetContext, t.sourceId!),
              ),
            ],
            if (t.sourceId != null &&
                (t.kind == 'bill_sale' ||
                    t.kind == 'bill_payment' ||
                    t.kind == 'bill_sale_reversal')) ...[
              const SizedBox(height: AppSpacing.md),
              AppButton(
                label: 'Sale Details',
                icon: LucideIcons.receiptText,
                fullWidth: true,
                onPressed: () => openBillDetails(sheetContext, t.sourceId!),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = transaction;
    final theme = Theme.of(context);
    final color = t.amount >= 0 ? AppColors.primary : AppColors.error;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          leading: Icon(
            t.amount >= 0
                ? LucideIcons.arrowDownLeft
                : LucideIcons.arrowUpRight,
            color: color,
          ),
          title: Text(t.title, style: theme.textTheme.titleSmall),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [t.typeLabel, if (t.person.isNotEmpty) t.person].join(' · '),
              ),
              Text(_time, style: theme.textTheme.bodySmall),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '${t.amount >= 0 ? '+' : '-'} Rs. ${Money.format(t.amount.abs())}',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          trailing: const Icon(LucideIcons.chevronRight, size: 18),
          onTap: () => _details(context),
        ),
      ),
    );
  }
}

class _GroupHistory extends StatefulWidget {
  const _GroupHistory({
    required this.account,
    required this.dates,
    required this.group,
    required this.load,
  });
  final Account account;
  final HistoryDates dates;
  final AccountMovementGroup group;
  final Future<List<AccountTransaction>> Function(int, String, String, String)
  load;
  @override
  State<_GroupHistory> createState() => _GroupHistoryState();
}

class _GroupHistoryState extends State<_GroupHistory> {
  final _rows = <AccountTransaction>[];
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
      final rows = await widget.load(
        _rows.length,
        widget.dates.start,
        widget.dates.end,
        widget.group.kind,
      );
      if (!mounted) return;
      setState(() {
        _rows.addAll(rows);
        _more = rows.length == 30;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openModule() {
    final dates = widget.dates;
    final Widget screen;
    switch (widget.group.kind) {
      case 'sales':
        screen = BillHistoryScreen(initialDates: dates);
      case 'expenses':
        screen = Scaffold(
          appBar: AppBar(title: const Text('Kharchay')),
          body: SafeArea(child: ExpensesScreen(initialDates: dates)),
        );
      case 'returns':
        screen = Scaffold(
          appBar: AppBar(title: const Text('Maal Wapsi')),
          body: SafeArea(child: ReturnsScreen(initialDates: dates)),
        );
      default:
        return;
    }
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(AppSpacing.lg),
    children: [
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.account.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                widget.dates.label == 'Sab'
                    ? 'Tamam tareekhein'
                    : widget.dates.start == widget.dates.end
                    ? widget.dates.start
                    : '${widget.dates.start} se ${widget.dates.end}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              ReportMetrics(
                items: [
                  ReportMetric(
                    'Raqam aayi',
                    widget.group.incoming,
                    color: AppColors.primary,
                  ),
                  ReportMetric(
                    'Raqam gayi',
                    widget.group.outgoing,
                    color: AppColors.error,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      if (['sales', 'expenses', 'returns'].contains(widget.group.kind)) ...[
        AppButton(
          label: 'Tamam ${widget.group.label} dekhein',
          style: AppButtonStyle.secondary,
          onPressed: _openModule,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Neeche sirf is account ka len den hai.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.md),
      ],
      for (var i = 0; i < _rows.length; i++)
        AppDateGroup(
          date: _rows[i].businessDate,
          previous: i == 0 ? null : _rows[i - 1].businessDate,
          child: _TransactionCard(
            account: widget.account,
            transaction: _rows[i],
          ),
        ),
      if (_busy)
        const AppLoading()
      else if (_more)
        AppButton(
          label: _error ? 'Dobara koshish karein' : 'Aur dekhein',
          onPressed: _next,
          style: AppButtonStyle.text,
        ),
    ],
  );
}
