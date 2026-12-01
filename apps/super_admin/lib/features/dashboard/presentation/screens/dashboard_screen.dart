import 'package:material_ui/material_ui.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Paint Shop Super Admin')),
      body: const Center(child: Text('The admin dashboard will appear here.')),
    );
  }
}
