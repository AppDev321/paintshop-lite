import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_spacing.dart';
import '../models/daily_report.dart';
import 'widgets/report_summary.dart';

class ReportDetailsScreen extends StatelessWidget {
  const ReportDetailsScreen({super.key, required this.report});
  final DailyReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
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
                reportCashOverview(context, report),
                const SizedBox(height: AppSpacing.md),
                reportCashDirection(context, report, true),
                const SizedBox(height: AppSpacing.md),
                reportCashDirection(context, report, false),
                const SizedBox(height: AppSpacing.md),
                reportSection(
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
                    reportAmount('Kul sale', report.sales, strong: true),
                    reportAmount('Sales se wasool raqam', report.billReceived),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                reportSection(
                  context,
                  title: 'Customer Hisaab',
                  icon: LucideIcons.users,
                  rows: [
                    reportAmount('Purana udhaar wasool', report.customerRecovery),
                    reportAmount('Advance wasool', report.customerAdvance),
                    reportAmount(
                      'Customer refunds',
                      report.customerRefund,
                      color: colors.error,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                reportSection(
                  context,
                  title: 'Maal Wapsi',
                  icon: LucideIcons.undo2,
                  rows: [
                    reportAmount('Kul wapsi', report.returnTotal, strong: true),
                    reportAmount('Udhaar mein adjust', report.returnOffset),
                    reportAmount(
                      'Refund ada kiya',
                      report.refundPaid,
                      color: colors.error,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                reportSection(
                  context,
                  title: 'Kharchay',
                  icon: LucideIcons.wallet,
                  rows: [
                    reportAmount('Naya kharcha', report.expenses, strong: true),
                    reportAmount('Ada kiya', report.expensesPaid, color: colors.error),
                    reportAmount(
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
                      reportAmount('Total', category.amount),
                      reportAmount('Ada kiya', category.paid),
                      reportAmount(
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
                reportSection(
                  context,
                  title: 'Painter Hisaab',
                  icon: LucideIcons.paintbrush,
                  rows: [
                    reportAmount(
                      'Commission bana',
                      report.painterCommission,
                      strong: true,
                    ),
                    reportAmount('Painter ko ada kiya', report.painterPaid, color: colors.error),
                    reportAmount('Painter se wasool', report.painterRecovery, color: colors.primary),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                reportSection(
                  context,
                  title: 'Owner aur Doosri Payments',
                  icon: LucideIcons.walletCards,
                  rows: [
                    reportAmount(
                      'Owner ne shop mein paise dale',
                      report.ownerContribution,
                    ),
                    reportAmount('Owner ne paise nikale', report.ownerWithdrawal, color: colors.error),
                    reportAmount('Doosri Payment', report.otherPayments, color: colors.error),
                    reportAmount('Account transfers (income nahi)', report.transfers),
                    reportAmount(
                      'Worker settlements (included in transfers)',
                      report.workerSettlements,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                reportAccountSection(context, report),
                const SizedBox(height: AppSpacing.md),
                reportSection(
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
                      reportAmount('Kul aayi raqam', worker.incoming, color: colors.primary),
                      reportAmount('Kul gayi raqam', worker.outgoing, color: colors.error),
                      reportAmount(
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
                  reportSection(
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
                reportPrintActions(report),
              ],
            ),
          ),
        );
  }
}
