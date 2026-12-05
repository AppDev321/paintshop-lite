import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../features/workers/presentation/screens/workers_screen.dart';
import '../../features/products/presentation/screens/products_screen.dart';
import '../../features/billing/presentation/screens/billing_screen.dart';
import '../../features/khata/presentation/khata_screen.dart';
import '../../features/expenses/presentation/expenses_screen.dart';
import '../../features/returns/presentation/returns_screen.dart';
import '../../features/reports/presentation/daily_report_screen.dart';
import '../../features/printing/presentation/printer_settings_screen.dart';
import 'app_destinations.dart';
import 'app_shell.dart';
import 'module_placeholder.dart';
import '../../features/backup/presentation/backup_screen.dart';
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
          builder: (context, state) => destination.path == '/settings'
              ? const SubscriptionScreen()
              : destination.path == '/printer'
              ? const PrinterSettingsScreen()
              : destination.path == '/backup'
              ? const BackupScreen()
              : destination.path == '/workers'
              ? const WorkersScreen()
              : destination.path == '/products'
              ? const ProductsScreen()
              : destination.path == '/bills'
              ? const BillingScreen()
              : destination.path == '/khata'
              ? const KhataScreen()
              : destination.path == '/expenses'
              ? const ExpensesScreen()
              : destination.path == '/returns'
              ? const ReturnsScreen()
              : destination.path == '/daily'
              ? const DailyReportScreen()
              : const ModulePlaceholder(),
        ),
    ],
  );
}
