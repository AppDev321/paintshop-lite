import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../models/bill.dart';
import '../../../../core/theme/app_colors.dart';
import 'receipt_section.dart';

class ReceiptCorrectionHistory extends StatelessWidget {
  const ReceiptCorrectionHistory({super.key, required this.corrections});

  final List<ReceiptCorrection> corrections;

  @override
  Widget build(BuildContext context) => ReceiptHistorySection(
    title: 'Sale correction',
    icon: LucideIcons.history,
    status: '${corrections.length} corrections',
    children: () => [
      for (final correction in corrections.reversed)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: _CorrectionCard(correction: correction),
        ),
    ],
  );
}

class _CorrectionCard extends StatelessWidget {
  const _CorrectionCard({required this.correction});

  final ReceiptCorrection correction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final before = correction.beforeTotal;
    final after = correction.afterTotal;
    final delta = before != null && after != null ? after - before : null;
    final label = delta == null
        ? 'Correction'
        : delta > 0
        ? 'Bill barha'
        : delta < 0
        ? 'Bill kam hua'
        : correction.additional > 0 || correction.refund > 0
        ? 'Payment update'
        : 'Bill ki raqam wahi hai';
    final color = delta == null || delta == 0
        ? theme.colorScheme.primary
        : delta > 0
        ? theme.colorScheme.primary
        : AppColors.warningText;
    final hasItems =
        correction.beforeItems.isNotEmpty || correction.afterItems.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              receiptChip(context, label, color: color),
              if (delta != null && delta != 0)
                Text(
                  '${delta > 0 ? '+' : '−'} Rs. ${Money.format(delta.abs())}',
                  style: theme.textTheme.titleSmall?.copyWith(color: color),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(correction.date, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.sm),
          if (before != null && after != null && before == after)
            receiptAmountTable(context, [('Bill ki raqam', after)])
          else
            receiptAmountTable(context, [
              if (before != null) ('Pehle bill', before),
              if (after != null) ('Naya bill', after),
            ]),
          if (correction.additional > 0 || correction.refund > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            receiptAmountTable(context, [
              if (correction.additional > 0)
                ('Mazeed wasool', correction.additional),
              if (correction.refund > 0) ('Refund diya', correction.refund),
            ]),
          ],
          if (hasItems)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: AppSpacing.xs),
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text(
                'Maal ki tabdeeli',
                style: theme.textTheme.bodyMedium,
              ),
              children: [
                if (correction.beforeItems.isNotEmpty)
                  _ItemSnapshot(
                    label: 'Pehle ka maal',
                    items: correction.beforeItems,
                  ),
                if (correction.afterItems.isNotEmpty)
                  _ItemSnapshot(
                    label: 'Updated maal',
                    items: correction.afterItems,
                  ),
              ],
            ),
          if (correction.reason.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Wajah: ${correction.reason}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _ItemSnapshot extends StatelessWidget {
  const _ItemSnapshot({required this.label, required this.items});

  final String label;
  final List<ReceiptCorrectionItem> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          const SizedBox(height: AppSpacing.xs),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(item.name, style: theme.textTheme.bodySmall),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      '${receiptQuantity(item.quantity)} ${item.unit} × Rs. ${Money.format(item.rate)}',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
