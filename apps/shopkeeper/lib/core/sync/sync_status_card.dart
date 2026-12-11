import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_spacing.dart';
import '../utils/shop_date_time.dart';
import '../widgets/app_widgets.dart';
import 'sync_status_provider.dart';
import 'bill_sync_service.dart';
import 'offline_sync_recovery.dart';
import 'sync_issues_screen.dart';
import 'sync_countdown.dart';
import '../../features/subscription/data/license_lifecycle_state.dart';

class SyncStatusCard extends ConsumerWidget {
  const SyncStatusCard({super.key, this.onSynced});
  final VoidCallback? onSynced;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(syncActivityProvider);
    if (!activity.connected || ref.watch(licenseLifecycleProvider)?.canWrite == false) {
      return const SizedBox.shrink();
    }

    final status = ref.watch(syncStatusProvider);
    final value = status.asData?.value;
    final remaining = (value?.pending ?? 0) + (value?.attention ?? 0) + (value?.deferred ?? 0);
    final attention = (value?.attention ?? 0) > 0 || value?.attemptFailed == true;
    final label = activity.running
        ? 'Sync ho rahi hai'
        : status.hasError
        ? 'Sync status check karein'
        : value?.attemptFailed == true
        ? 'Sync dobara karein'
        : attention
        ? 'Sync record check karein'
        : status.isLoading
        ? 'Sync status check ho raha hai'
        : (value?.deferred ?? 0) > 0
        ? 'Cloud records hold par hain'
        : remaining > 0
        ? remaining == 1
            ? '1 record sync hona baqi hai'
            : '$remaining records sync hona baqi hain'
        : value?.lastSyncedAt == null
        ? 'Cloud sync'
        : 'Sab local records sync hain';
    final theme = Theme.of(context);
    final color = attention || status.hasError
        ? AppColors.errorText
        : remaining > 0
        ? AppColors.warningText
        : theme.colorScheme.primary;

    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Material(
          color: color.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => showAppBottomSheet<void>(
              context,
              title: 'Cloud sync',
              builder: (_) => _SyncDetails(onSynced: onSynced),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (activity.running)
                    SizedBox(width: 14, height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: color))
                  else
                    Icon(attention || status.hasError ? LucideIcons.triangleAlert : LucideIcons.cloud,
                      size: 16, color: color),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label,
                          style: theme.textTheme.bodySmall?.copyWith(color: color)),
                        if (!activity.running)
                          const SyncCountdown(),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(LucideIcons.chevronRight, size: 16, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SyncDetails extends ConsumerStatefulWidget {
  const _SyncDetails({this.onSynced});
  final VoidCallback? onSynced;

  @override
  ConsumerState<_SyncDetails> createState() => _SyncDetailsState();
}

class _SyncDetailsState extends ConsumerState<_SyncDetails> {
  bool _busy = false;

  Future<void> _syncNow() async {
    final activity = ref.read(syncActivityProvider);
    if (_busy || activity.running || !activity.connected ||
        ref.read(licenseLifecycleProvider)?.canWrite == false) return;
    setState(() => _busy = true);
    try {
      await ref.read(billSyncServiceProvider).syncPendingBills(manual: true);
      if (mounted) widget.onSynced?.call();
    } on OfflineMigrationFailure catch (error) {
      if (mounted) {
        showAppMessage(context, error.message, isError: true);
      }
    } on SyncAccessFailure {
      if (mounted) {
        showAppMessage(context, SyncAccessFailure.message, isError: true);
      }
    } catch (_) {
      if (mounted) {
        showAppMessage(context, 'Sync nahi ho saki. Internet check karein.', isError: true);
      }
    } finally {
      if (mounted) {
        ref.invalidate(syncStatusProvider);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activity = ref.watch(syncActivityProvider);
    final status = ref.watch(syncStatusProvider);
    if (ref.watch(licenseLifecycleProvider)?.canWrite == false) {
      return const Text('Admin ne access rok di hai. Local records mehfooz hain.');
    }
    return status.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => AppErrorState(
        message: 'Sync status load nahi hua.',
        onRetry: () => ref.invalidate(syncStatusProvider),
      ),
      data: (value) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SyncOverview(
            value: value,
            connected: activity.connected,
            running: _busy || activity.running,
          ),
          if (activity.connected && !_busy && !activity.running)
            const SyncCountdown(detailed: true),
          const SizedBox(height: AppSpacing.lg),
          if (value.attention > 0)
            AppButton(
              label: 'Sync masail dekhein',
              style: AppButtonStyle.secondary,
              fullWidth: true,
              onPressed: () async {
                await Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(builder: (_) => const SyncIssuesScreen()),
                );
                if (mounted) {
                  ref.invalidate(syncStatusProvider);
                  widget.onSynced?.call();
                }
              },
            ),
          if (activity.connected) ...[
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: _busy || activity.running
                  ? 'Sync ho rahi hai...'
                  : 'Ab sync karein',
              icon: LucideIcons.refreshCw,
              loading: _busy || activity.running,
              style: !value.attemptFailed && value.attention == 0 && value.pending == 0
                  ? AppButtonStyle.secondary
                  : AppButtonStyle.primary,
              fullWidth: true,
              onPressed: _busy || activity.running ? null : _syncNow,
            ),
          ],
        ],
      ),
    );
  }
}

class _SyncOverview extends StatelessWidget {
  const _SyncOverview({
    required this.value,
    required this.connected,
    required this.running,
  });

  final SyncStatus value;
  final bool connected, running;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasIssues = value.attention > 0 || value.attemptFailed;
    final complete = !running &&
        !hasIssues &&
        value.pending == 0 &&
        value.deferred == 0 &&
        value.lastSyncedAt != null;
    final (label, description, icon, color, background) = !connected
        ? (
            'Internet band hai',
            'Local records mehfooz hain.',
            LucideIcons.cloud,
            AppColors.textSecondary,
            AppColors.background,
          )
        : running
        ? (
            'Sync ho rahi hai',
            'Records cloud par bheje ja rahe hain.',
            LucideIcons.refreshCw,
            AppColors.primary,
            AppColors.primaryLight,
          )
        : value.attemptFailed
        ? (
            'Sync mukammal nahi hui',
            'Local records mehfooz hain. Dobara sync karein.',
            LucideIcons.triangleAlert,
            AppColors.errorText,
            AppColors.errorSurface,
          )
        : hasIssues
        ? (
            'Sync record check karein',
            'Local records mehfooz hain. Baqi independent records sync ho sakte hain.',
            LucideIcons.triangleAlert,
            AppColors.errorText,
            AppColors.errorSurface,
          )
        : complete
        ? (
            'Sab local records sync hain',
            'Naye records internet par khud sync honge.',
            LucideIcons.check,
            AppColors.successText,
            AppColors.successSurface,
          )
        : (
            value.deferred > 0 ? 'Cloud records hold par hain' : value.pending > 0 ? 'Sync hona baqi hai' : 'Cloud sync',
            'Internet par records khud sync hote hain.',
            LucideIcons.cloud,
            AppColors.warningText,
            AppColors.warningSurface,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppDimensions.radius),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: AppDimensions.iconSize),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(color: color),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(description, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (running) ...[
          const SizedBox(height: AppSpacing.sm),
          const LinearProgressIndicator(),
        ],
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: _SyncMetric(
                label: 'Sync ho chuke',
                count: value.synced,
                color: AppColors.successText,
                background: AppColors.successSurface,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _SyncMetric(
                label: 'Sync hona baqi',
                count: value.pending,
                color: value.pending > 0
                    ? AppColors.warningText
                    : AppColors.textSecondary,
                background: value.pending > 0
                    ? AppColors.warningSurface
                    : AppColors.background,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: _SyncMetric(
                label: 'Dobara koshish',
                count: value.failed,
                color: value.failed > 0
                    ? AppColors.warningText
                    : AppColors.textSecondary,
                background: value.failed > 0
                    ? AppColors.warningSurface
                    : AppColors.background,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _SyncMetric(
                label: 'Record masail',
                count: value.conflicts,
                color: value.conflicts > 0
                    ? AppColors.errorText
                    : AppColors.textSecondary,
                background: value.conflicts > 0
                    ? AppColors.errorSurface
                    : AppColors.background,
              ),
            ),
          ],
        ),
        if (value.deferred > 0) ...[
          const SizedBox(height: AppSpacing.sm),
          Text('Cloud se hold par: ${value.deferred} transaction groups',
            style: theme.textTheme.bodySmall),
        ],
        if (value.lastSyncedAt != null) ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              const Icon(
                LucideIcons.clock,
                size: AppDimensions.smallIconSize,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Aakhri cloud check: ${shopDateTime(value.lastSyncedAt)}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _SyncMetric extends StatelessWidget {
  const _SyncMetric({
    required this.label,
    required this.count,
    required this.color,
    required this.background,
  });

  final String label;
  final int count;
  final Color color, background;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '$count',
            style: theme.textTheme.titleLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
