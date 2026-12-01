import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'app_destinations.dart';
import 'app_shell.dart';
import 'module_placeholder.dart';
import '../../features/subscription/presentation/screens/subscription_screen.dart';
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
              return const SubscriptionScreen();
            }

            return ModulePlaceholder(
              title: destination.label,
            );
          },
        ),
    ],
  );
}
