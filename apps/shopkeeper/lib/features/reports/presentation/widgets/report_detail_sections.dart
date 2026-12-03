import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../models/daily_report.dart';
import 'report_metrics.dart';
import 'report_summary.dart';

class ReportDetailSections extends StatelessWidget {
  const ReportDetailSections({super.key, required this.report});
  final DailyReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        reportSection(
          context,
          title: 'Sale ka Hisaab',
          icon: LucideIcons.receiptText,
          rows: [
            ReportMetrics(
              items: [
                ReportMetric('Kul bills', report.billCount, isCount: true),
                ReportMetric('Kul sale', report.sales),
                ReportMetric(
                  'Bills se wasool',
                  report.billReceived,
                  color: colors.primary,
                ),
                ReportMetric(
                  'Naya udhaar',
                  report.newCredit,
                  color: colors.error,
                ),
                ReportMetric('Advance istemal', report.advanceApplied),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        reportSection(
          context,
          title: 'Customer Hisaab',
          icon: LucideIcons.users,
          rows: [
            ReportMetrics(
              items: [
                ReportMetric(
                  'Naya udhaar',
                  report.newCredit,
                  color: colors.error,
                ),
                ReportMetric(
                  'Purana udhaar wasool',
                  report.customerRecovery,
                  color: colors.primary,
                ),
                ReportMetric(
                  'Advance wasool',
                  report.customerAdvance,
                  color: colors.primary,
                ),
                ReportMetric(
                  'Raqam wapas',
                  report.customerRefund,
                  color: colors.error,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        reportSection(
          context,
          title: 'Maal Wapsi',
          icon: LucideIcons.undo2,
          rows: [
            ReportMetrics(
              items: [
                ReportMetric('Kul wapsi', report.returnTotal),
                ReportMetric('Udhaar adjust', report.returnOffset),
                ReportMetric(
                  'Raqam wapas',
                  report.refundPaid,
                  color: colors.error,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        reportSection(
          context,
          title: 'Kharchay',
          icon: LucideIcons.wallet,
          rows: [
            ReportMetrics(
              items: [
                ReportMetric('Naya kharcha', report.expenses),
                ReportMetric(
                  'Ada kiya',
                  report.expensesPaid,
                  color: colors.error,
                ),
                ReportMetric(
                  'Kul baqi',
                  report.expensesPending,
                  color: colors.error,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        reportSection(
          context,
          title: 'Painter Hisaab',
          icon: LucideIcons.paintbrush,
          rows: [
            ReportMetrics(
              items: [
                ReportMetric('Commission bana', report.painterCommission),
                ReportMetric(
                  'Ada kiya',
                  report.painterPaid,
                  color: colors.error,
                ),
                ReportMetric(
                  'Wasool kiya',
                  report.painterRecovery,
                  color: colors.primary,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        reportSection(
          context,
          title: 'Malik aur Doosri Payments',
          icon: LucideIcons.walletCards,
          rows: [
            ReportMetrics(
              items: [
                ReportMetric(
                  'Malik ne dala',
                  report.ownerContribution,
                  color: colors.primary,
                ),
                ReportMetric(
                  'Malik ne nikala',
                  report.ownerWithdrawal,
                  color: colors.error,
                ),
                ReportMetric(
                  'Doosri payment',
                  report.otherPayments,
                  color: colors.error,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Accounts ke darmiyan transfer',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            ReportMetrics(
              items: [
                ReportMetric('Kul transfer', report.transfers),
                ReportMetric('Worker len den', report.workerSettlements),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Worker len den kul transfer mein shamil hai.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ],
    );
  }
}
