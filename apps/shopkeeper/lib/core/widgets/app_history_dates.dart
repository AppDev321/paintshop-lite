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
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final label in [
              'Aaj',
              'Kal',
              'Hafta',
              'Mahina',
              'Saal',
              'Sab',
            ]) ...[
              ChoiceChip(
                label: Text(label),
                selected: value.label == label,
                onSelected: (_) => onChanged(HistoryDates.period(label)),
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
            ChoiceChip(
              avatar: const Icon(LucideIcons.calendarDays, size: 16),
              label: const Text('Custom'),
              selected: value.label == 'Custom',
              onSelected: (_) async {
                final range = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: HistoryDates.today(),
                );
                if (range != null && context.mounted) {
                  onChanged(
                    HistoryDates(
                      'Custom',
                      HistoryDates.date(range.start),
                      HistoryDates.date(range.end),
                    ),
                  );
                }
              },
            ),
          ],
        ),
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
