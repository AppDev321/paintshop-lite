import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppButton(
          label: 'Naya Bill',
          icon: LucideIcons.receiptText,
          fullWidth: true,
          onPressed: () => context.go('/bills'),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Aaj Ka Hisaab',
          icon: LucideIcons.calendarDays,
          style: AppButtonStyle.secondary,
          fullWidth: true,
          onPressed: () => context.go('/daily'),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Maal Aur Rate',
          icon: LucideIcons.package,
          style: AppButtonStyle.secondary,
          fullWidth: true,
          onPressed: () => context.go('/products'),
        ),
      ],
    ),
  );
}
