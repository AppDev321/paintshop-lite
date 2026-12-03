import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/sync/sync_status_card.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/dashboard_controller.dart';
import '../widgets/dashboard_summary.dart';
import '../widgets/dashboard_actions.dart';
import '../../../reports/controllers/reports_controller.dart';
import '../../../billing/controllers/billing_controller.dart';
import '../../../billing/presentation/widgets/bill_payment_form.dart';
import '../../../subscription/data/license_lifecycle_state.dart';
import '../../../subscription/data/subscription_access_provider.dart';
import '../../../activation/data/activation_provider.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen>
    with WidgetsBindingObserver {
  bool _checking = false;
  bool _prompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkOpening());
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
    }
  }

  Future<void> _refresh() async {
    try {
      // ignore: unused_result
      await ref.refresh(dashboardProvider.future);
    } catch (_) {
      // The provider exposes the error and retry state.
    }
  }

  Future<void> _checkOpening() async {
    if (!mounted || _checking || _prompted) {
      return;
    }
    _checking = true;
    try {
      final details = await ref.read(activationStorageProvider).read();
      if (!mounted || details == null) {
        return;
      }
      final access = await ref
          .read(subscriptionAccessProvider)
          .check(shopId: details.shopId, deviceId: details.deviceId);
      if (!mounted || !access.canWrite) {
        return;
      }
      final controller = ref.read(billRecordsControllerProvider);
      final (:accounts, :workerBalance) = await controller.missingOpening();
      if (!mounted || ref.read(licenseLifecycleProvider)?.canWrite == false) {
        return;
      }
      if (accounts.isEmpty) {
        _prompted = true;
        return;
      }
      _prompted = true;
      final input = await showAppBottomSheet<DailyOpeningInput>(
        context,
        title: 'Shop Opening',
        heightFactor: .85,
        builder: (_) => DailyOpeningForm(
          accounts: accounts,
          workerBalance: workerBalance,
          onSave: (input) async {
            await ref
                .read(reportsControllerProvider)
                .saveOpening(input.amounts, input.reason, input.versions);
            final remaining = await controller.missingOpening();
            if (remaining.accounts.isNotEmpty) {
              throw StateError(
                'Tamam accounts ki opening save nahi hui. Dobara koshish karein.',
              );
            }
          },
        ),
      );
      if (input == null || !mounted) {
        _prompted = false;
        return;
      }
      if (mounted) ref.invalidate(dashboardProvider);
      if (mounted) showAppMessage(context, 'Aaj ki opening save ho gayi.');
    } catch (error) {
      _prompted = false;
      if (mounted) {
        final message = error is StateError
            ? error.message.toString()
            : error is FormatException
            ? error.message
            : 'Opening save nahi ho saki. Dobara koshish karein.';
        showAppMessage(context, message, isError: true);
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dashboardProvider);
    final blocked = ref.watch(licenseLifecycleProvider)?.canWrite == false;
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
              AppButton(
                label: 'Nayi Sale',
                icon: LucideIcons.receiptText,
                fullWidth: true,
                onPressed: blocked ? null : () => context.go('/bills'),
              ),
              const SizedBox(height: AppSpacing.md),
              const SyncStatusCard(),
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
