import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../theme/app_dimensions.dart';
import '../utils/money.dart';

class ReportMetric {
  const ReportMetric(
    this.label,
    this.amount, {
    this.color,
    this.isCount = false,
  });
  final String label;
  final int amount;
  final Color? color;
  final bool isCount;
}

class ReportMetrics extends StatelessWidget {
  const ReportMetrics({super.key, required this.items});
  final List<ReportMetric> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (items.isEmpty) return const SizedBox.shrink();
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final columns = items.length == 1
            ? 1
            : items.length >= 3 && constraints.maxWidth >= 376 * scale
            ? 3
            : constraints.maxWidth >= 220 * scale
            ? 2
            : 1;
        final width = (constraints.maxWidth - AppSpacing.sm * (columns - 1)) / columns;
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final item in items)
              SizedBox(width: width, child: _MetricTile(item: item)),
          ],
        );
      },
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.item});
  final ReportMetric item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = item.amount == 0
        ? theme.colorScheme.onSurfaceVariant
        : item.color ?? theme.colorScheme.onSurface;
    return Container(
      constraints: BoxConstraints(minHeight: 64 * MediaQuery.textScalerOf(context).scale(14) / 14),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color:
            (item.amount == 0
                    ? theme.colorScheme.onSurfaceVariant
                    : item.color ?? theme.colorScheme.onSurfaceVariant)
                .withValues(alpha: .07),
        borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.label, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            item.isCount
                ? '${item.amount}'
                : 'Rs. ${Money.format(item.amount)}',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
