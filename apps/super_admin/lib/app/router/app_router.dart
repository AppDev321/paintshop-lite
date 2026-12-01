import 'package:go_router/go_router.dart';

import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../navigation/shell_routes.dart';

final appRouter = GoRouter(
  initialLocation: '/',
  routes: [buildAppShellRoute((context, state) => const DashboardScreen())],
);
