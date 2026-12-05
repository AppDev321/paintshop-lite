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
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            vertical: AppSpacing.xl,
            horizontal: AppSpacing.sm,
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.shopping_bag_outlined,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Shop POS',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                      ),
                    ),
                    Text(
                      'Super Admin',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(),
        const SizedBox(height: AppSpacing.lg),
        for (var i = 0; i < appDestinations.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: ListTile(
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
          ),
        const SizedBox(height: AppSpacing.xl),
        const Divider(),
        const SizedBox(height: AppSpacing.sm),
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
