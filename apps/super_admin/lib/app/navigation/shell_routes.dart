import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'app_destinations.dart';
import 'app_shell.dart';
import 'module_placeholder.dart';
import '../../features/settings/presentation/admin_settings_screen.dart';
import '../../features/devices/presentation/device_screen.dart';
import '../../features/subscriptions/presentation/subscription_screen.dart';
import '../../features/payments/presentation/payment_history_screen.dart';
import '../../features/shops/presentation/shop_screen.dart';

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
          builder: (context, state) => switch (destination.path) {
            '/shops' => const ShopScreen(),
            '/subscriptions' => const SubscriptionScreen(),
            '/payments' => const PaymentHistoryScreen(),
            '/devices' => const DeviceScreen(),
            '/settings' => const AdminSettingsScreen(),
            _ => ModulePlaceholder(title: destination.label),
          },
        ),
    ],
  );
}
