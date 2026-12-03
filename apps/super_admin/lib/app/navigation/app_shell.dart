import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_theme.dart';
import 'app_destinations.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.child, required this.location});

  final Widget child;
  final String location;

  int get _selected {
    final index = appDestinations.indexWhere(
      (item) =>
          location == item.path ||
          (item.path != '/' && location.startsWith('${item.path}/')),
    );
    return index < 0 ? 0 : index;
  }

  void _go(BuildContext context, int index) {
    final path = appDestinations[index].path;
    if (path != location) context.go(path);
  }

  Widget _menu(BuildContext context, int selected, {bool drawer = false}) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.sm),
      children: [
        const Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            'Super Admin',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
        ),
        for (var i = 0; i < appDestinations.length; i++)
          ListTile(
            selected: selected == i,
            selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppDimensions.radius),
            ),
            leading: Icon(appDestinations[i].icon),
            title: Text(appDestinations[i].label),
            onTap: () {
              if (drawer) Navigator.of(context).pop();
              _go(context, i);
            },
          ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Sign out'),
          onTap: () async {
            await Supabase.instance.client.auth.signOut();
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= AppDimensions.desktopBreakpoint;
        return Theme(
          data: desktop ? AppTheme.desktop : AppTheme.light,
          child: desktop
              ? Scaffold(
                  body: SafeArea(
                    child: Row(
                      children: [
                        SizedBox(
                          width: AppDimensions.sidebarWidth,
                          child: Material(
                            color: Theme.of(context).colorScheme.surface,
                            child: _menu(context, selected),
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: child),
                      ],
                    ),
                  ),
                )
              : Scaffold(
                  appBar: AppBar(title: Text(appDestinations[selected].label)),
                  body: SafeArea(child: child),
                  drawer: Drawer(
                    child: SafeArea(
                      child: _menu(context, selected, drawer: true),
                    ),
                  ),
                ),
        );
      },
    );
  }
}
