import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../models/daily_report.dart';
import 'widgets/report_summary.dart';
import 'widgets/report_metrics.dart';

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
              report.startDate == report.endDate ? report.startDate : '${report.startDate} se ${report.endDate}',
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
                reportAmount(
                  'Ada kiya',
                  report.expensesPaid,
                  color: colors.error,
                ),
                reportAmount(
                  'Kul baqi kharcha',
                  report.expensesPending,
                  color: report.expensesPending > 0
                      ? colors.error
                      : colors.primary,
                  strong: true,
                ),
                for (final category in report.expenseCategories) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(category.name, style: theme.textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.sm),
                  ReportMetrics(items: [
                    ReportMetric('Naya kharcha', category.amount),
                    ReportMetric('Ada kiya', category.paid, color: colors.error),
                    ReportMetric('Baqi', category.pending, color: category.pending > 0 ? colors.error : null),
                  ]),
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
                reportAmount(
                  'Painter ko ada kiya',
                  report.painterPaid,
                  color: colors.error,
                ),
                reportAmount(
                  'Painter se wasool',
                  report.painterRecovery,
                  color: colors.primary,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            reportSection(
              context,
              title: 'Owner aur Doosri Payments',
              icon: LucideIcons.walletCards,
              rows: [
                reportAmount(
                  'Malik ne raqam dali',
                  report.ownerContribution,
                ),
                reportAmount(
                  'Malik ne raqam nikali',
                  report.ownerWithdrawal,
                  color: colors.error,
                ),
                reportAmount(
                  'Doosri Payment',
                  report.otherPayments,
                  color: colors.error,
                ),
                reportAmount(
                  'Accounts mein transfer',
                  report.transfers,
                ),
                reportAmount(
                  'Worker len den',
                  report.workerSettlements,
                ),
                Text('Worker len den transfer mein shamil hai.', style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            reportAccountSection(context, report),
            const SizedBox(height: AppSpacing.md),
            reportWorkerSection(context, report),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Sale, wasooli, advance aur actual payment alag hisaab hain. Transfers income ya expense nahi hain. Yeh report profit ya inventory report nahi hai.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),

           /* if (report.corrections.isNotEmpty)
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
              ),*/
            const SizedBox(height: AppSpacing.md),
            reportPrintActions(report),
          ],
        ),
      ),
    );
  }
}
