import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/reports_repository.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../../core/widgets/finance_chip.dart';
import '../../models/daily_report.dart';
import '../../models/report_cash_label.dart';
import '../../use_cases/report_pdf.dart';

Widget reportSection(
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
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FinanceChip('Opening', amount: report.businessOpening),
              FinanceChip(
                '↓ Raqam aayi',
                amount: report.cashIn,
                color: colors.primary,
              ),
              FinanceChip(
                '↑ Raqam gayi',
                amount: report.cashOut,
                color: colors.error,
              ),
              if (report.openingChange != 0)
                FinanceChip('Opening ka farq', amount: report.openingChange),
            ],
          ),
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
  final grouped = <String, int>{};
  for (final movement in report.cashMovements) {
    if (incoming ? movement.amount <= 0 : movement.amount >= 0) continue;
    final name = reportCashLabel(movement.type);
    final label = movement.person.isEmpty ? name : '$name · ${movement.person}';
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
          const Divider(height: 24),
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
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  return reportSection(
    context,
    title: 'Account-wise Hisaab',
    icon: LucideIcons.landmark,
    rows: [
      for (final account in report.accounts) ...[
        Text(account.name, style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            FinanceChip('Opening', amount: account.opening),
            FinanceChip(
              '↓ Aayi',
              amount: account.incoming,
              color: colors.primary,
            ),
            FinanceChip(
              '↑ Gayi',
              amount: account.outgoing,
              color: colors.error,
            ),
          ],
        ),
        reportAmount(
          'Hisaab ke mutabiq',
          account.expected,
          strong: true,
          color: account.expected < 0 ? colors.error : colors.primary,
        ),
        if (!account.hasOpening) const FinanceChip('Opening darj nahi hui'),
        if (account.expected !=
            account.opening + account.incoming - account.outgoing)
          reportAmount(
            'Opening ka farq',
            account.expected -
                account.opening -
                account.incoming +
                account.outgoing,
          ),
        if (account.ledgerBalance != account.expected)
          reportAmount('Mojooda raqam', account.ledgerBalance),
        if (account.hasClosing) ...[
          reportAmount('Asal closing', account.actualClosing),
          FinanceChip(
            account.difference == 0 ? 'Hisaab mil gaya' : 'Closing ka farq',
            amount: account.difference,
            color: account.difference == 0 ? colors.primary : colors.error,
          ),
        ] else
          const FinanceChip('Closing abhi baqi'),
        const SizedBox(height: AppSpacing.sm),
        const Divider(),
      ],
      if (report.accounts.isEmpty) const Text('Koi active account nahi.'),
    ],
  );
}

Widget reportPrintActions(DailyReport report) => Consumer(
  builder: (context, ref, _) => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () =>
              ReportPdf(ref.read(reportsRepositoryProvider))
                  .printReport(report),
          icon: const Icon(LucideIcons.printer),
          label: const Text('Print'),
        ),
      ),
      const SizedBox(width: AppSpacing.sm),
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () =>
              ReportPdf(ref.read(reportsRepositoryProvider))
                  .shareReport(report),
          icon: const Icon(LucideIcons.share2),
          label: const Text('Share PDF'),
        ),
      ),
    ],
  ),
);
