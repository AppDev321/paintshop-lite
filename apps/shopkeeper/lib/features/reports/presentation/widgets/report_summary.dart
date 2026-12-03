import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/reports_controller.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../../core/widgets/finance_chip.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/daily_report.dart';
import 'report_metrics.dart';

Widget reportSection(
  BuildContext context, {
  required String title,
  required List<Widget> rows,
  IconData? icon,
}) {
  final theme = Theme.of(context);
  return Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      leading: Icon(
        icon ?? LucideIcons.receiptText,
        color: theme.colorScheme.primary,
      ),
      title: Text(title, style: theme.textTheme.titleMedium),
      childrenPadding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
      children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
      ],
    ),
  );
}

Widget reportAmount(
  String label,
  int amount, {
  Color? color,
  bool strong = false,
}) => AppAmountRow(label: label, amount: amount, color: color, strong: strong);

Widget reportCashOverview(BuildContext context, DailyReport report) {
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
          Text(
            'Rs. ${Money.format(report.businessBalance)}',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: report.businessBalance < 0 ? colors.error : colors.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ReportMetrics(items: [
            ReportMetric('Opening', report.businessOpening),
            ReportMetric('Raqam aayi', report.cashIn, color: colors.primary),
            ReportMetric('Raqam gayi', report.cashOut, color: colors.error),
          ]),
          if (report.openingChange != 0)
            reportAmount('Opening ka farq', report.openingChange),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Cash, bank, wallet aur worker cash shamil hain.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}

Widget reportCashDirection(
  BuildContext context,
  DailyReport report,
  bool incoming,
) {
  final theme = Theme.of(context);
  final color = incoming ? theme.colorScheme.primary : theme.colorScheme.error;
  final grouped = incoming ? report.incomingGroups : report.outgoingGroups;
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
                incoming ? LucideIcons.arrowDownLeft : LucideIcons.arrowUpRight,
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
          const SizedBox(height: AppSpacing.md),
          for (final entry in grouped.entries) ...[
            reportAmount(entry.key, entry.value, color: color),
            const SizedBox(height: AppSpacing.xs),
          ],
          if (grouped.isEmpty) const Text('Koi entry nahi.'),
        ],
      ),
    ),
  );
}

Widget reportAccountSection(BuildContext context, DailyReport report) {
  final colors = Theme.of(context).colorScheme;
  return reportSection(context, title: 'Accounts ka Hisaab', icon: LucideIcons.landmark, rows: [
    for (final account in report.accounts) ...[
      ReportBalanceCard(
        name: account.name,
        balanceLabel: 'Hisaab ke mutabiq raqam',
        balance: account.expected,
        icon: LucideIcons.wallet,
        metrics: [
          ReportMetric('Opening', account.opening),
          ReportMetric('Aayi', account.incoming, color: colors.primary),
          ReportMetric('Gayi', account.outgoing, color: colors.error),
        ],
        details: [
          if (!account.hasOpening)
            const Align(alignment: Alignment.centerLeft, child: FinanceChip('Opening darj nahi hui')),
          if (account.expected != account.opening + account.incoming - account.outgoing)
            reportAmount('Opening ka farq', account.expected - account.opening - account.incoming + account.outgoing),
          if (account.ledgerBalance != account.expected)
            reportAmount('Mojooda raqam', account.ledgerBalance),
          if (account.hasClosing) ...[
            reportAmount('Asal closing', account.actualClosing),
            Align(alignment: Alignment.centerLeft, child: FinanceChip(
              account.difference == 0 ? 'Hisaab mil gaya' : 'Closing ka farq',
              amount: account.difference, color: account.difference == 0 ? colors.primary : colors.error)),
          ] else
            const Align(alignment: Alignment.centerLeft, child: FinanceChip('Closing abhi baqi')),
        ],
      ),
      if (account != report.accounts.last) const SizedBox(height: AppSpacing.sm),
    ],
    if (report.accounts.isEmpty) const Text('Koi active account nahi.'),
  ]);
}

Widget reportWorkerSection(BuildContext context, DailyReport report) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  return reportSection(context, title: 'Worker ka Hisaab', icon: LucideIcons.users, rows: [
    Text('Worker ke paas shop ki raqam bhi kul balance mein shamil hai.',
      style: theme.textTheme.bodySmall),
    const SizedBox(height: AppSpacing.md),
    for (final worker in report.workers) ...[
      ReportBalanceCard(
        name: worker.name,
        icon: LucideIcons.userRound,
        balanceLabel: worker.balance >= 0 ? 'Worker ke paas shop ki raqam' : 'Shop ne worker ko dene hain',
        balance: worker.balance,
        metrics: [
          ReportMetric('Raqam aayi', worker.incoming, color: colors.primary),
          ReportMetric('Raqam gayi', worker.outgoing, color: colors.error),
        ],
      ),
      if (worker != report.workers.last) const SizedBox(height: AppSpacing.sm),
    ],
    if (report.workers.isEmpty) const Text('Koi worker balance nahi.'),
  ]);
}

Widget reportPrintActions(DailyReport report) => ReportPrintActions(report: report);

class ReportPrintActions extends ConsumerStatefulWidget {
  const ReportPrintActions({super.key, required this.report});
  final DailyReport report;

  @override
  ConsumerState<ReportPrintActions> createState() => _ReportPrintActionsState();
}

class _ReportPrintActionsState extends ConsumerState<ReportPrintActions> {
  bool _busy = false;

  Future<void> _run(bool share) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final detailed = await showDialog<bool>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Report select karein'),
          children: [
            SimpleDialogOption(onPressed: () => Navigator.pop(context, false),
              child: const ListTile(title: Text('Mukhtasar Report'), subtitle: Text('Zaroori hisaab aur balances'))),
            SimpleDialogOption(onPressed: () => Navigator.pop(context, true),
              child: const ListTile(title: Text('Mukammal Report'), subtitle: Text('Tamam tafseel aur len den'))),
          ],
        ),
      );
      if (detailed == null || !mounted) return;
      final controller = ref.read(reportsControllerProvider);
      if (share) {
        await controller.shareReport(widget.report, detailed: detailed);
      } else {
        await controller.printReport(widget.report, detailed: detailed);
      }
    } catch (_) {
      if (mounted) showAppMessage(context, 'Report PDF nahi ban saki.', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: AppButton(label: 'Print', icon: LucideIcons.printer,
      style: AppButtonStyle.secondary, onPressed: _busy ? null : () => _run(false))),
    const SizedBox(width: AppSpacing.sm),
    Expanded(child: AppButton(label: 'Share PDF', icon: LucideIcons.share2,
      style: AppButtonStyle.secondary, onPressed: _busy ? null : () => _run(true))),
  ]);
}
