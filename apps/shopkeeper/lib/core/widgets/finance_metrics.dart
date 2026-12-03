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
            : items.length >= 3 && constraints.maxWidth >= 318 * scale
            ? 3
            : constraints.maxWidth >= 220 * scale
            ? 2
            : 1;
        return Column(
          children: [
            for (var start = 0; start < items.length; start += columns) ...[
              if (start > 0) const SizedBox(height: AppSpacing.sm),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var index = 0; index < columns; index++) ...[
                      if (index > 0) const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: start + index < items.length
                            ? _MetricTile(item: items[start + index])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ],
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
          const Spacer(),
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

