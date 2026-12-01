import 'package:material_ui/material_ui.dart';

class StartupScreen extends StatelessWidget {
  const StartupScreen({super.key, this.hasError = false, this.onRetry});

  final bool hasError;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.format_paint_outlined,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 20),
            Text('Paint Shop', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 32),
            if (hasError) ...[
              const Text('App start nahi ho saki.'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onRetry,
                child: const Text('Dobara Koshish Karein'),
              ),
            ] else
              const SizedBox(
                height: 24,
                width: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
          ],
        ),
      ),
    );
  }
}
