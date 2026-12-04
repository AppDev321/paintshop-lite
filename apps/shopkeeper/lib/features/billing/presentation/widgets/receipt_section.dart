import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';

Widget receiptCard(List<Widget> children) => Card(
  margin: EdgeInsets.zero,
  child: Padding(
    padding: const EdgeInsets.all(AppSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);

Widget receiptChip(BuildContext context, String label, {Color? color}) {
  final theme = Theme.of(context);
  final tone = color ?? theme.colorScheme.primary;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
    decoration: BoxDecoration(
      color: tone.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(label, style: theme.textTheme.labelSmall?.copyWith(color: tone)),
  );
}

Widget receiptAmountTable(BuildContext context, List<(String, int)> entries) {
  final theme = Theme.of(context);
  return Table(
    columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(2)},
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    children: [
      for (final entry in entries)
        TableRow(children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Text(entry.$1, style: theme.textTheme.bodySmall),
          ),
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.sm, top: AppSpacing.xs, bottom: AppSpacing.xs),
            child: Text('Rs. ${Money.format(entry.$2)}',
              textAlign: TextAlign.end, style: theme.textTheme.titleSmall),
          ),
        ]),
    ],
  );
}

class ReceiptHistorySection extends StatefulWidget {
  const ReceiptHistorySection({
    super.key,
    required this.title,
    required this.children,
    this.icon,
    this.summary,
    this.status,
    this.color,
  });

  final String title;
  final List<Widget> Function() children;
  final IconData? icon;
  final String? summary, status;
  final Color? color;

  @override
  State<ReceiptHistorySection> createState() => _ReceiptHistorySectionState();
}

class _ReceiptHistorySectionState extends State<ReceiptHistorySection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      leading: widget.icon == null ? null : Icon(
        widget.icon, size: 20,
        color: widget.color ?? Theme.of(context).colorScheme.primary,
      ),
      title: Text(widget.title, style: Theme.of(context).textTheme.titleSmall),
      subtitle: widget.summary == null && widget.status == null ? null : Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (widget.summary != null)
              Text(widget.summary!, style: Theme.of(context).textTheme.bodySmall),
            if (widget.status != null)
              receiptChip(context, widget.status!, color: widget.color),
          ],
        ),
      ),
      shape: const Border(),
      collapsedShape: const Border(),
      onExpansionChanged: (value) => setState(() => _expanded = value),
      childrenPadding: const EdgeInsets.fromLTRB(
        AppSpacing.md, 0, AppSpacing.md, AppSpacing.md,
      ),
      children: _expanded ? widget.children() : const [],
    ),
  );
}

Widget receiptHistoryPanel(BuildContext context, List<Widget> children) =>
    Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest
            .withValues(alpha: .4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
