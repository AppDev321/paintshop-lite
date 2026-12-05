import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/khata.dart';
import 'khata_totals.dart';

class KhataPersonHeader extends StatelessWidget {
  const KhataPersonHeader({
    super.key,
    required this.person,
    required this.painter,
    required this.busy,
    required this.onPayment,
    required this.onPreviousDue,
  });

  final KhataPerson person;
  final bool painter, busy;
  final VoidCallback? onPayment;
  final VoidCallback onPreviousDue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                KhataStatusChip(
                  label: painter ? 'Painter' : 'Customer',
                  color: theme.colorScheme.primary,
                ),
                if (person.phone.isNotEmpty)
                  Text(person.phone, style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            KhataTotals(person: person, painter: painter, expanded: true),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: painter ? 'Payment Karein' : 'Wasooli Karein',
              icon: LucideIcons.wallet,
              fullWidth: true,
              onPressed: busy || person.balance <= 0 ? null : onPayment,
            ),
            if (!painter)
              TextButton(
                onPressed: busy ? null : onPreviousDue,
                child: const Text('Purana udhar darj karein'),
              ),
          ],
        ),
      ),
    );
  }
}
