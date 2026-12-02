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
          icon: Icons.receipt_long_outlined,
          fullWidth: true,
          onPressed: () => context.go('/bills'),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Maal Aur Rate',
          icon: Icons.inventory_2_outlined,
          style: AppButtonStyle.secondary,
          fullWidth: true,
          onPressed: () => context.go('/products'),
        ),
      ],
    ),
  );
}
