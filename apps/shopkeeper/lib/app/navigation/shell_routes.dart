import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'app_destinations.dart';
import 'app_shell.dart';
import 'module_placeholder.dart';

ShellRoute buildAppShellRoute(
  Widget Function(BuildContext, GoRouterState) homeBuilder,
) {
  return ShellRoute(
    builder: (context, state, child) =>
        AppShell(location: state.uri.path, child: child),
    routes: [
      GoRoute(path: '/', builder: homeBuilder),
      for (final destination in appDestinations.skip(1))
        GoRoute(
          path: destination.path,
          builder: (context, state) {
            if (destination.path == '/settings') {
              return Center(
                child: FilledButton.icon(
                  onPressed: () => context.go('/license-renewal'),
                  icon: const Icon(Icons.verified_user_outlined),
                  label: const Text('License Renew Karein'),
                ),
              );
            }

            return ModulePlaceholder(title: destination.label);
          },
        ),
    ],
  );
}
