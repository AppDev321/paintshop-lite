import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, kIsWeb;
import 'package:flutter/services.dart';

import '../../core/widgets/app_feedback.dart';

import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_theme.dart';
import 'app_destinations.dart';
import 'more_menu.dart';
import '../../features/subscription/presentation/widgets/license_notice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/backup/data/local_backup_service.dart';
import '../../features/subscription/data/license_lifecycle_state.dart';
import '../../features/subscription/domain/shop_license.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.child, required this.location});

  final Widget child;
  final String location;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  bool _exitDialogOpen = false;
  String get location => widget.location;

  Future<void> _back() async {
    if (location != '/') {
      context.go('/');
      return;
    }
    if (_exitDialogOpen ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _exitDialogOpen = true;
    try {
      final confirmed = await showAppConfirmation(
        context,
        title: 'App band karein?',
        message: 'Kya aap Paint Shop band karna chahte hain?',
        confirmLabel: 'App band karein',
        cancelLabel: 'Nahi',
      );
      if (confirmed && mounted) await SystemNavigator.pop();
    } finally {
      _exitDialogOpen = false;
    }
  }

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
            'Paint Shop',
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
      ],
    );
  }

  Future<void> _showMore(BuildContext context) async {
    final path = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const MoreMenu(),
    );
    if (path != null && context.mounted && path != location) {
      context.go(path);
    }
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
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AppBar(
                                primary: false,
                                automaticallyImplyLeading: false,
                                title: Text(appDestinations[selected].label),
                              ),
                              const LicenseNotice(),
                              if (location == '/') const _DailyBackupNotice(),
                              Expanded(child: widget.child),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : PopScope(
                  canPop: false,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) _back();
                  },
                  child: Scaffold(
                    appBar: AppBar(
                      automaticallyImplyLeading: false,
                      leading: selected == 0
                          ? null
                          : BackButton(onPressed: _back),
                      title: Text(appDestinations[selected].label),
                    ),
                    body: SafeArea(
                      child: Column(
                        children: [
                          const LicenseNotice(),
                              if (location == '/') const _DailyBackupNotice(),
                          Expanded(child: widget.child),
                        ],
                      ),
                    ),
                    bottomNavigationBar: NavigationBar(
                      selectedIndex: selected < 3
                          ? selected
                          : 3,
                      onDestinationSelected: (index) {
                        if (index == 3) {
                          _showMore(context);
                        } else {
                          _go(context, index);
                        }
                      },
                      destinations: [
                        for (final item in appDestinations.take(3))
                          NavigationDestination(
                            icon: Icon(item.icon),
                            selectedIcon: Icon(
                              item.icon,
                              color: AppTheme.light.colorScheme.primary,
                            ),
                            label: item.label,
                          ),
                        const NavigationDestination(
                          icon: Icon(LucideIcons.ellipsis),
                          selectedIcon: Icon(LucideIcons.ellipsis),
                          label: 'More',
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _DailyBackupNotice extends ConsumerWidget {
  const _DailyBackupNotice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final license = ref.watch(licenseLifecycleProvider);
    if (license?.license?.connectivityMode != ConnectivityMode.offlineOnly) return const SizedBox.shrink();
    final info = ref.watch(dailyBackupInfoProvider).asData?.value;
    if (info == null || (info.configured && info.error == null)) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: ListTile(
        dense: true,
        leading: const Icon(LucideIcons.database),
        title: Text(info.configured ? 'Daily backup check karein' : 'Daily backup folder set karein'),
        trailing: const Icon(LucideIcons.chevronRight),
        onTap: () => context.go('/backup'),
      ),
    );
  }
}
