import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../utils/shop_date_time.dart';

class HistorySelectedDay extends StatelessWidget {
  const HistorySelectedDay({
    super.key,
    required this.date,
    required this.onBack,
  });

  final String date;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      TextButton.icon(
        onPressed: onBack,
        icon: const Icon(LucideIcons.arrowLeft, size: 18),
        label: const Text('Sab din'),
      ),
      const SizedBox(width: AppSpacing.xs),
      Expanded(
        child: Text(shopDateTime(date),
          textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.titleSmall),
      ),
    ],
  );
}
