import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';

class ReportExportMenu extends StatelessWidget {
  const ReportExportMenu({
    super.key,
    required this.exporting,
    required this.onSelected,
  });

  final bool exporting;
  final ValueChanged<String> onSelected;

  Future<void> _open(BuildContext context) async {
    final action = await showAppBottomSheet<String>(
      context,
      title: 'Report export karein',
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ExportOption(
            icon: LucideIcons.download,
            title: 'PDF save karein',
            subtitle: 'Report file device mein save karein',
            onTap: () => Navigator.pop(sheetContext, 'save'),
          ),
          const SizedBox(height: AppSpacing.sm),
          _ExportOption(
            icon: LucideIcons.printer,
            title: 'Print karein',
            subtitle: 'Printer par report nikalein',
            onTap: () => Navigator.pop(sheetContext, 'print'),
          ),
          const SizedBox(height: AppSpacing.sm),
          _ExportOption(
            icon: LucideIcons.share2,
            title: 'PDF share karein',
            subtitle: 'Report kisi doosri app mein bhejein',
            onTap: () => Navigator.pop(sheetContext, 'share'),
          ),
        ],
      ),
    );
    if (context.mounted && action != null) onSelected(action);
  }

  @override
  Widget build(BuildContext context) => AppButton(
    label: exporting ? 'Report tayyar ho rahi hai...' : 'PDF / Print / Share',
    icon: LucideIcons.download,
    style: AppButtonStyle.secondary,
    fullWidth: true,
    loading: exporting,
    onPressed: exporting ? null : () => _open(context),
  );
}

class _ExportOption extends StatelessWidget {
  const _ExportOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      leading: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.primaryLight,
          borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
        ),
        child: Icon(icon, color: AppColors.primary),
      ),
      title: Text(title, style: Theme.of(context).textTheme.titleSmall),
      subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      trailing: const Icon(LucideIcons.chevronRight),
    ),
  );
}
