import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../navigation/shell_routes.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import 'startup_guard.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final guard = StartupGuard(ref);

  final router = GoRouter(
    initialLocation: StartupGuard.startupPath,
    redirect: guard.redirect,
    routes: [
      ...guard.routes,
      buildAppShellRoute(
            (context, state) => const DashboardScreen(),
      ),
    ],
  );

  ref.onDispose(router.dispose);

  return router;
});