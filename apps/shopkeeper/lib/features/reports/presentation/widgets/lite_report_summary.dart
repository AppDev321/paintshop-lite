import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/lite_report.dart';

class LiteReportSummary extends StatelessWidget {
  const LiteReportSummary({
    super.key,
    required this.report,
    this.showBreakdown = true,
    this.heading = 'Hisaab ek nazar mein',
  });
  final LiteReport report;
  final bool showBreakdown;
  final String heading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final r = report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(heading, style: theme.textTheme.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                ReportMetrics(items: [
                  ReportMetric('Kul sale', r.sales),
                  ReportMetric('Kul bills', r.billCount, isCount: true),
                  ReportMetric('Wapsi ke baad sale', r.netSales),
                  ReportMetric('Naya udhar', r.newDue, color: colors.error),
                  ReportMetric('Kul wasool', r.received, color: colors.primary),
                  ReportMetric('Kul adaigi', r.paid, color: colors.error),
                ]),
              ],
            ),
          ),
        ),
        if (showBreakdown) ...[
        _section('Sales ki tafseel', [
          if (r.correctionAdjustment != 0) ...[
            AppAmountRow(
              label: 'Naye bills ki sale',
              amount: r.originalSales,
            ),
            AppAmountRow(
              label: r.correctionAdjustment > 0
                  ? 'Bills mein izafa'
                  : 'Bills mein kami',
              amount: r.correctionAdjustment,
            ),
          ],
          AppAmountRow(label: 'Kul sale', amount: r.sales, strong: true),
          if (r.correctionAdjustment != 0)
            Text(
              'Bill ki tabdeeli ka farq kul sale mein shamil hai.',
              style: theme.textTheme.bodySmall,
            ),
          AppAmountRow(label: 'Maal wapsi', amount: r.returns),
          if (r.returnDeduction > 0)
            AppAmountRow(label: 'Refund mein katoti', amount: r.returnDeduction),
          AppAmountRow(label: 'Wapsi ke baad sale', amount: r.netSales, strong: true),
          AppAmountRow(label: 'Naya udhar', amount: r.newDue),
          AppAmountRow(label: 'Purana udhar darj', amount: r.previousDueAdded),
          AppAmountRow(label: 'Udhar mein wapsi adjust', amount: r.returnCredit),
        ]),
        _section('Raqam aayi', [
          AppAmountRow(label: 'Bill payments', amount: r.billReceived),
          AppAmountRow(label: 'Udhar ki wasooli', amount: r.recovery),
          AppAmountRow(label: 'Cash', amount: r.cashReceived),
          AppAmountRow(label: 'Online', amount: r.onlineReceived),
          AppAmountRow(label: 'Kul wasool', amount: r.received, strong: true, color: colors.primary),
        ]),
        _section('Raqam gayi', [
          AppAmountRow(label: 'Kharchay', amount: r.expenses),
          AppAmountRow(label: 'Painter payment', amount: r.commissionPaid),
          AppAmountRow(label: 'Refunds', amount: r.refunds),
          AppAmountRow(label: 'Cash', amount: r.cashPaid),
          AppAmountRow(label: 'Online', amount: r.onlinePaid),
          AppAmountRow(label: 'Kul adaigi', amount: r.paid, strong: true, color: colors.error),
        ]),
        _section('Painter commission', [
          AppAmountRow(label: 'Commission bani', amount: r.commissionEarned),
          AppAmountRow(label: 'Commission ada ki', amount: r.commissionPaid),
        ]),
        ],
      ],
    );
  }

  Widget _section(String title, List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: ExpansionTile(
      title: Text(title),
      childrenPadding: const EdgeInsets.fromLTRB(
        AppSpacing.md, 0, AppSpacing.md, AppSpacing.md,
      ),
      children: children,
    ),
  );
}
