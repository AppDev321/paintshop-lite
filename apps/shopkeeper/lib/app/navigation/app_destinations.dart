import 'package:material_ui/material_ui.dart';

class AppDestination {
  const AppDestination(this.path, this.label, this.icon);

  final String path;
  final String label;
  final IconData icon;
}

const appDestinations = <AppDestination>[
  AppDestination('/', 'Home', Icons.home_outlined),
  AppDestination('/bills', 'Bills', Icons.receipt_long_outlined),
  AppDestination('/khata', 'Khata', Icons.account_balance_wallet_outlined),
  AppDestination('/products', 'Maal Aur Rate', Icons.inventory_2_outlined),
  AppDestination('/returns', 'Maal Wapsi', Icons.assignment_return_outlined),
  AppDestination('/expenses', 'Kharchay', Icons.payments_outlined),
  AppDestination('/daily', 'Aaj Ka Hisaab', Icons.calendar_today_outlined),
  AppDestination('/accounts', 'Accounts', Icons.account_balance_outlined),
  AppDestination('/workers', 'Workers', Icons.people_outline),
  AppDestination('/settings', 'Settings', Icons.settings_outlined),
];
