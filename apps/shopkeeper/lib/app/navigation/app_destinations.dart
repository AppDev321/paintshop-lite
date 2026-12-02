import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class AppDestination {
  const AppDestination(this.path, this.label, this.icon);

  final String path;
  final String label;
  final IconData icon;
}

const appDestinations = <AppDestination>[
  AppDestination('/', 'Home', LucideIcons.house),
  AppDestination('/bills', 'Bills', LucideIcons.receiptText),
  AppDestination('/khata', 'Khata', LucideIcons.wallet),
  AppDestination('/products', 'Maal Aur Rate', LucideIcons.package),
  AppDestination('/returns', 'Maal Wapsi', LucideIcons.undo2),
  AppDestination('/expenses', 'Kharchay', LucideIcons.wallet),
  AppDestination('/daily', 'Aaj Ka Hisaab', LucideIcons.calendarDays),
  AppDestination('/accounts', 'Accounts', LucideIcons.landmark),
  AppDestination('/workers', 'Workers', LucideIcons.users),
  AppDestination('/settings', 'Settings', LucideIcons.settings),
];
