import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

Future<bool> showAppConfirmation(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Tasdeeq karein',
  String cancelLabel = 'Wapas',
  bool destructive = false,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(cancelLabel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                style: destructive
                    ? FilledButton.styleFrom(
                        backgroundColor: Theme.of(dialogContext)
                            .colorScheme
                            .error,
                        foregroundColor: Theme.of(dialogContext)
                            .colorScheme
                            .onError,
                      )
                    : null,
                child: Text(confirmLabel),
              ),
            ],
          );
        },
      ) ??
      false;
}

enum AppMessageType { info, success, warning, error }

void showAppMessage(
  BuildContext context,
  String message, {
  bool isError = false,
  AppMessageType type = AppMessageType.info,
}) {
  final effective = isError ? AppMessageType.error : type;
  if (effective == AppMessageType.error &&
      ModalRoute.of(context) is PopupRoute) {
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(LucideIcons.circleAlert, color: AppColors.error),
        title: const Text('Raqam ya maloomat check karein'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Theek Hai'),
          ),
        ],
      ),
    );
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  final color = switch (effective) {
    AppMessageType.success => AppColors.success,
    AppMessageType.warning => AppColors.warning,
    AppMessageType.error => AppColors.error,
    AppMessageType.info => AppColors.primary,
  };
  final icon = switch (effective) {
    AppMessageType.success => LucideIcons.circleCheck,
    AppMessageType.warning => LucideIcons.triangleAlert,
    AppMessageType.error => LucideIcons.circleAlert,
    AppMessageType.info => LucideIcons.info,
  };
  final foreground = effective == AppMessageType.warning
      ? AppColors.textPrimary
      : Colors.white;
  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: color,
      content: Row(
        children: [
          Icon(icon, color: foreground),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(message, style: TextStyle(color: foreground)),
          ),
        ],
      ),
    ),
  );
}

/// The dialog owns the operation and closes after either success or failure.
Future<T> runAppProgress<T>(
  BuildContext context, {
  required String message,
  required Future<T> Function() action,
}) async {
  final future = Future<T>.sync(action);
  // Attach an error handler immediately, even before the dialog is built.
  final result = future.then<(T?, Object?, StackTrace?)>(
    (value) => (value, null, null),
    onError: (Object error, StackTrace stack) => (null, error, stack),
  );
  final outcome = await showDialog<(T?, Object?, StackTrace?)>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AppProgressDialog<T>(message: message, result: result),
  );
  if (outcome == null) {
    throw StateError('Operation ka natija check karein.');
  }
  if (outcome.$2 != null) {
    Error.throwWithStackTrace(outcome.$2!, outcome.$3!);
  }
  return outcome.$1 as T;
}

class _AppProgressDialog<T> extends StatefulWidget {
  const _AppProgressDialog({required this.message, required this.result});
  final String message;
  final Future<(T?, Object?, StackTrace?)> result;

  @override
  State<_AppProgressDialog<T>> createState() => _AppProgressDialogState<T>();
}

class _AppProgressDialogState<T> extends State<_AppProgressDialog<T>> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final result = await widget.result;
      if (mounted) {
        Navigator.of(context).pop(result);
      }
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.xl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.xl,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(width: AppSpacing.md),
              Flexible(
                child: Text(
                  widget.message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
