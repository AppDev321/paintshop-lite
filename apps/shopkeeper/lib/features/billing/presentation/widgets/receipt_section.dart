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

Widget receiptChip(BuildContext context, String label) {
  final theme = Theme.of(context);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
    decoration: BoxDecoration(
      color: theme.colorScheme.primary.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.primary)),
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
  });

  final String title;
  final List<Widget> Function() children;

  @override
  State<ReceiptHistorySection> createState() => _ReceiptHistorySectionState();
}

class _ReceiptHistorySectionState extends State<ReceiptHistorySection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: ExpansionTile(
      title: Text(widget.title),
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
