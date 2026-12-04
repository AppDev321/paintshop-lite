import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';

class ReportExportMenu extends StatelessWidget {
  const ReportExportMenu({
    super.key,
    required this.exporting,
    required this.onSelected,
  });

  final bool exporting;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: PopupMenuButton<String>(
      enabled: !exporting,
      tooltip: 'Report PDF, print aur share',
      onSelected: onSelected,
      itemBuilder: (context) => const [
        PopupMenuItem(value: 'save', child: Text('PDF save karein')),
        PopupMenuItem(value: 'print', child: Text('Print karein')),
        PopupMenuItem(value: 'share', child: Text('PDF share karein')),
      ],
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.download,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              exporting
                  ? 'Report tayyar ho rahi hai...'
                  : 'PDF / Print / Share',
            ),
          ],
        ),
      ),
    ),
  );
}
