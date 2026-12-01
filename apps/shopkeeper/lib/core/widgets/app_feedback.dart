import 'package:material_ui/material_ui.dart';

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

void showAppMessage(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final colors = Theme.of(context).colorScheme;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        message,
        style: isError ? TextStyle(color: colors.onError) : null,
      ),
      backgroundColor: isError ? colors.error : null,
    ),
  );
}
