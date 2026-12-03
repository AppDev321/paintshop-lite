import 'package:material_ui/material_ui.dart';

import '../../../subscriptions/presentation/subscription_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const SubscriptionScreen(dashboard: true);
}
