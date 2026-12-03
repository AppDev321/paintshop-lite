import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/bill.dart';

class SaleLineCard extends StatelessWidget {
  const SaleLineCard({
    super.key,
    required this.line,
    this.onEdit,
    this.onRemove,
  });
  final BillLine line;
  final VoidCallback? onEdit, onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.package, color: colors.primary),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      line.product.name,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (onEdit != null)
                    IconButton(
                      tooltip: 'Maal badlein',
                      onPressed: onEdit,
                      icon: const Icon(LucideIcons.pencil, size: 18),
                    ),
                  if (onRemove != null)
                    IconButton(
                      tooltip: 'Maal hatayein',
                      onPressed: onRemove,
                      icon: Icon(
                        LucideIcons.trash2,
                        size: 18,
                        color: colors.error,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '${line.quantityText} ${line.product.unit} × Rs. ${Money.format(line.rate)}',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.sm),
              ReportMetrics(
                items: [
                  ReportMetric('Kul raqam', line.total, color: colors.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SaleCartFooter extends StatelessWidget {
  const SaleCartFooter({
    super.key,
    required this.count,
    required this.total,
    this.onHold,
    this.onPay,
  });
  final int count, total;
  final VoidCallback? onHold, onPay;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ReportMetrics(
              items: [
                ReportMetric('Maal ki tadaad', count, isCount: true),
                ReportMetric(
                  'Kul raqam',
                  total,
                  color: theme.colorScheme.primary,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                if (count > 0) ...[
                  AppButton(
                    label: 'Hold',
                    icon: LucideIcons.pause,
                    style: AppButtonStyle.secondary,
                    onPressed: onHold,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                Expanded(
                  child: AppButton(
                    label: 'Payment',
                    icon: LucideIcons.wallet,
                    fullWidth: true,
                    onPressed: onPay,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
