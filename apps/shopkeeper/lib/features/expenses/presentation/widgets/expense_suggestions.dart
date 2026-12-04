import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';

class ExpenseSuggestions extends StatelessWidget {
  const ExpenseSuggestions({
    super.key,
    required this.recent,
    required this.query,
    required this.onSelected,
  });

  final Future<List<String>>? recent;
  final String query;
  final ValueChanged<String> onSelected;

  static const defaults = [
    'Khana', 'Chai', 'Rent', 'Bijli bill', 'Internet bill', 'Transport',
  ];

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>>(
    future: recent,
    builder: (context, snapshot) {
      final term = query.trim().toLowerCase();
      final standard = defaults.map((value) => value.toLowerCase()).toSet();
      final seen = <String>{};
      final previous = [
        for (final item in snapshot.data ?? const <String>[])
          if (!standard.contains(item.toLowerCase()) &&
              seen.add(item.toLowerCase())) item,
      ];
      List<String> matching(List<String> values) => values
          .where((value) => term.isEmpty || value.toLowerCase().contains(term))
          .toList();
      final common = matching(defaults);
      final history = matching(previous);
      if (common.isEmpty && history.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (history.isNotEmpty) ...[
              _group(context, 'Haal hi ke kharchay', history, LucideIcons.history),
              if (common.isNotEmpty) const SizedBox(height: AppSpacing.sm),
            ],
            if (common.isNotEmpty)
              _group(context, 'Aam kharchay', common, LucideIcons.plus),
          ],
        ),
      );
    },
  );

  Widget _group(BuildContext context, String label, List<String> items,
      IconData icon) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final value in items)
            ActionChip(
              avatar: Icon(icon, size: 14),
              label: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
              onPressed: () => onSelected(value),
            ),
        ],
      ),
    ],
  );
}
