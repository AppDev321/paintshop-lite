import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/shop_date_time.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/lite_report.dart';

class TransactionDays extends StatefulWidget {
  const TransactionDays({
    super.key,
    required this.initial,
    required this.load,
    required this.onOpen,
  });

  final List<LiteTransactionDay> initial;
  final Future<List<LiteTransactionDay>> Function(String) load;
  final ValueChanged<LiteTransactionDay> onOpen;

  @override
  State<TransactionDays> createState() => _TransactionDaysState();
}

class _TransactionDaysState extends State<TransactionDays> {
  late final _days = [...widget.initial];
  late bool _more = _days.length == 30;
  bool _busy = false;

  Future<void> _next() async {
    if (_busy || !_more) return;
    setState(() => _busy = true);
    try {
      final next = await widget.load(_days.last.date);
      if (!mounted) return;
      setState(() {
        _days.addAll(next);
        _more = next.length == 30;
      });
    } catch (_) {
      if (mounted) showAppMessage(context, 'Mazeed din load nahi huay.', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_days.isEmpty) return const AppEmptyState(message: 'Koi len den nahi.');
    return ListView.separated(
      itemCount: 1 + _days.length + (_more ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Text('Din ka len den dekhne ke liye us par tap karein.',
            style: Theme.of(context).textTheme.bodySmall);
        }
        if (index > _days.length) {
          return TextButton(
            onPressed: _busy ? null : _next,
            child: Text(_busy ? 'Load ho raha hai...' : 'Purane din dekhein'),
          );
        }
        final day = _days[index - 1];
        return _DayCard(day: day, onOpen: () => widget.onOpen(day));
      },
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.day, required this.onOpen});

  final LiteTransactionDay day;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.calendarDays, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(shopDateTime(day.date), style: theme.textTheme.titleSmall),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm, vertical: AppSpacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary.withValues(alpha: .08),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text('${day.count} entries',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.primary,
                            )),
                        ),
                      ],
                    ),
                  ),
                  Icon(LucideIcons.chevronRight, size: 20, color: theme.colorScheme.primary),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              _DayAmount(label: 'Raqam aayi', amount: day.received, color: AppColors.successText),
              const SizedBox(height: AppSpacing.xs),
              _DayAmount(label: 'Raqam gayi', amount: day.paid, color: AppColors.errorText),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayAmount extends StatelessWidget {
  const _DayAmount({required this.label, required this.amount, required this.color});

  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text('Rs. ${Money.format(amount)}',
            textAlign: TextAlign.end,
            style: theme.textTheme.titleSmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
