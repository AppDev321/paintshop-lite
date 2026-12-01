import 'package:material_ui/material_ui.dart';

class AppDestination {
  const AppDestination(this.path, this.label, this.icon);

  final String path;
  final String label;
  final IconData icon;
}

const appDestinations = <AppDestination>[
  AppDestination('/', 'Dashboard', Icons.dashboard_outlined),
  AppDestination('/shops', 'Shops', Icons.store_outlined),
  AppDestination(
    '/subscriptions',
    'Subscriptions',
    Icons.event_available_outlined,
  ),
  AppDestination('/payments', 'Payments', Icons.payments_outlined),
  AppDestination('/devices', 'Devices', Icons.devices_outlined),
  AppDestination('/settings', 'Settings', Icons.settings_outlined),
];
