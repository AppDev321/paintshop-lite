import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_spacing.dart';
import '../utils/shop_date_time.dart';

class HistoryDates {
  const HistoryDates(this.label, this.start, this.end);
  final String label, start, end;
  static DateTime today() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    return DateTime(now.year, now.month, now.day);
  }

  static String date(DateTime value) =>
      value.toIso8601String().substring(0, 10);
  factory HistoryDates.period(String label) {
    final now = today();
    final end = label == 'Kal' ? now.subtract(const Duration(days: 1)) : now;
    final start = switch (label) {
      'Hafta' => now.subtract(Duration(days: now.weekday - 1)),
      'Mahina' => DateTime(now.year, now.month),
      'Saal' => DateTime(now.year),
      _ => end,
    };
    return label == 'Sab'
        ? const HistoryDates('Sab', '', '')
        : HistoryDates(label, date(start), date(end));
  }
}

class AppHistoryDates extends StatelessWidget {
  const AppHistoryDates({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final HistoryDates value;
  final ValueChanged<HistoryDates> onChanged;
  Future<void> _select(BuildContext context, String label) async {
    if (label != 'Custom') {
      onChanged(HistoryDates.period(label));
      return;
    }
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: HistoryDates.today(),
    );
    if (range != null && context.mounted) {
      onChanged(HistoryDates('Custom', HistoryDates.date(range.start), HistoryDates.date(range.end)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final other = !['Aaj', 'Kal'].contains(value.label);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final label in ['Aaj', 'Kal'])
              ChoiceChip(
                label: Text(label),
                selected: value.label == label,
                onSelected: (_) => onChanged(HistoryDates.period(label)),
              ),
            PopupMenuButton<String>(
              tooltip: 'Tareekh select karein',
              onSelected: (label) => _select(context, label),
              itemBuilder: (_) => [
                for (final label in ['Hafta', 'Mahina', 'Saal', 'Sab', 'Custom'])
                  PopupMenuItem(value: label, child: Text(label)),
              ],
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(LucideIcons.calendarDays, size: 18),
                  const SizedBox(width: AppSpacing.xs),
                  Text(other ? value.label : 'Aur tareekhein'),
                  const Icon(Icons.arrow_drop_down),
                ]),
              ),
            ),
          ],
        ),
        if (value.label != 'Sab')
          Text(
            value.start == value.end
                ? shopDateTime(value.start)
                : '${shopDateTime(value.start)} se ${shopDateTime(value.end)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}
