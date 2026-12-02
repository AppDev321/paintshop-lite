import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';

String historyDay(String value) {
  final date = DateTime.tryParse(value);
  if (date == null) return value;
  final local = value.length == 10
      ? date
      : date.toUtc().add(const Duration(hours: 5));
  return local.toIso8601String().substring(0, 10);
}

class AppDateGroup extends StatelessWidget {
  const AppDateGroup({
    super.key,
    required this.date,
    required this.child,
    this.previous,
  });
  final String date;
  final String? previous;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final day = historyDay(date);
    if (previous != null && historyDay(previous!) == day) return child;
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    final today = now.toIso8601String().substring(0, 10);
    final yesterday = now
        .subtract(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);
    final parsed = DateTime.tryParse(day);
    final label = day == today
        ? 'Aaj'
        : day == yesterday
        ? 'Kal'
        : parsed == null
        ? day
        : MaterialLocalizations.of(context).formatFullDate(parsed);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: AppSpacing.sm,
            bottom: AppSpacing.sm,
          ),
          child: Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        child,
      ],
    );
  }
}
