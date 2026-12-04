import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/dashboard_controller.dart';
import '../widgets/dashboard_summary.dart';
import '../widgets/dashboard_actions.dart';
import '../../../billing/presentation/screens/bill_history_screen.dart';
import '../../../subscription/data/license_lifecycle_state.dart';
import '../../../subscription/domain/shop_license.dart';
import '../../../../core/sync/sync_status_card.dart';
import '../../../../core/sync/sync_status_provider.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.invalidate(dashboardProvider);
      ref.invalidate(syncStatusProvider);
    }
  }

  Future<void> _refresh() async {
    try {
      ref.invalidate(dashboardProvider);
      ref.invalidate(syncStatusProvider);
      await ref.read(dashboardProvider.future);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dashboardProvider);
    final license = ref.watch(licenseLifecycleProvider);
    final blocked = license?.canWrite == false;
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          final actions = DashboardActions(
            onNavigate: (path) => context.go(path),
          );
          final summary = state.when(
            loading: () =>
                const AppLoading(message: 'Aaj ka hisaab load ho raha hai...'),
            error: (_, _) => AppErrorState(
              message: 'Aaj ka hisaab load nahi hua.',
              onRetry: () => ref.invalidate(dashboardProvider),
            ),
            data: (data) => DashboardSummary(
              data: data,
              onDetails: () => context.go('/daily'),
            ),
          );
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Aaj ka kaam',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Hisaab dobara load karein',
                    onPressed: state.isLoading
                        ? null
                        : () => unawaited(_refresh()),
                    icon: const Icon(LucideIcons.refreshCw),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              LayoutBuilder(
                builder: (context, size) {
                  final buttons = [
                    AppButton(
                      label: 'Nayi Sale',
                      icon: LucideIcons.receiptText,
                      fullWidth: true,
                      onPressed: blocked ? null : () => context.go('/bills'),
                    ),
                    AppButton(
                      label: 'Sales History',
                      icon: LucideIcons.history,
                      style: AppButtonStyle.secondary,
                      fullWidth: true,
                      onPressed: () => Navigator.of(context, rootNavigator: true)
                          .push<void>(MaterialPageRoute(
                            builder: (_) => const BillHistoryScreen(),
                          )),
                    ),
                  ];
                  final sideBySide = size.maxWidth >=
                      340 * MediaQuery.textScalerOf(context).scale(14) / 14;
                  return sideBySide
                      ? Row(children: [
                          Expanded(child: buttons.first),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(child: buttons.last),
                        ])
                      : Column(children: [
                          buttons.first,
                          const SizedBox(height: AppSpacing.sm),
                          buttons.last,
                        ]);
                },
              ),
              if (license?.license?.connectivityMode ==
                  ConnectivityMode.onlineOffline) ...[
                const SizedBox(height: AppSpacing.sm),
                SyncStatusCard(
                  onSynced: () => ref.invalidate(dashboardProvider),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: summary),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(flex: 2, child: actions),
                  ],
                )
              else ...[
                summary,
                const SizedBox(height: AppSpacing.md),
                actions,
              ],
            ],
          );
        },
      ),
    );
  }
}
