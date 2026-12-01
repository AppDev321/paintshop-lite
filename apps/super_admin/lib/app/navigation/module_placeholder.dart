import 'package:material_ui/material_ui.dart';

class ModulePlaceholder extends StatelessWidget {
  const ModulePlaceholder({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text('This module is not implemented yet.'),
        ],
      ),
    );
  }
}
