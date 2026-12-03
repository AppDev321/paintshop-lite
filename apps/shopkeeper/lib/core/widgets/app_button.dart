import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../theme/app_dimensions.dart';

enum AppButtonStyle { primary, secondary, text }

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.fullWidth = false,
    this.style = AppButtonStyle.primary,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool fullWidth;
  final AppButtonStyle style;

  @override
  Widget build(BuildContext context) {
    final callback = loading ? null : onPressed;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (loading) ...[
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: AppSpacing.sm),
        ] else if (icon != null) ...[
          Icon(icon, size: AppDimensions.smallIconSize),
          const SizedBox(width: AppSpacing.sm),
        ],
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            softWrap: true,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
    final Widget button = switch (style) {
      AppButtonStyle.primary => FilledButton(onPressed: callback, child: child),
      AppButtonStyle.secondary => OutlinedButton(
        style: callback == null
            ? OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).disabledColor,
                disabledForegroundColor: Theme.of(context).disabledColor,
                side: BorderSide(color: Theme.of(context).disabledColor),
              )
            : null,
        onPressed: callback,
        child: child,
      ),
      AppButtonStyle.text => TextButton(onPressed: callback, child: child),
    };
    return fullWidth ? SizedBox(width: double.infinity, child: button) : button;
  }
}
