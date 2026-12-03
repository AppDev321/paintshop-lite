import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';

class DashboardActions extends StatelessWidget {
  const DashboardActions({super.key, required this.onNavigate});
  final ValueChanged<String> onNavigate;

  static const _actions = [
    ('Khata', 'Customer aur painter', LucideIcons.users, '/khata'),
    ('Kharchay', 'Kharcha aur payment', LucideIcons.wallet, '/expenses'),
    ('Maal Wapsi', 'Refund aur exchange', LucideIcons.undo2, '/returns'),
    ('Accounts', 'Raqam aur transfer', LucideIcons.landmark, '/accounts'),
    ('Maal Aur Rate', 'Maal talash karein', LucideIcons.package, '/products'),
    (
      'Aaj Ka Hisaab',
      'Opening aur closing',
      LucideIcons.calendarDays,
      '/daily',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Rozana ke kaam', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns =
                constraints.maxWidth >=
                    300 * MediaQuery.textScalerOf(context).scale(14) / 14
                ? 2
                : 1;
            final width =
                (constraints.maxWidth - AppSpacing.sm * (columns - 1)) /
                columns;
            return Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final action in _actions)
                  SizedBox(
                    width: width,
                    child: Card(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onNavigate(action.$4),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(action.$3, color: theme.colorScheme.primary),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                action.$1,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(action.$2, style: theme.textTheme.bodySmall),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
