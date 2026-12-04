import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../utils/shop_date_time.dart';
import '../widgets/app_widgets.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_bottom_sheet.dart';
import 'sync_status_provider.dart';
import 'bill_sync_service.dart';
import 'sync_issues_screen.dart';

class SyncStatusCard extends ConsumerWidget {
  const SyncStatusCard({super.key, this.onSynced});
  final VoidCallback? onSynced;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(syncActivityProvider);
    if (!activity.connected) return const SizedBox.shrink();

    final status = ref.watch(syncStatusProvider);
    final value = status.asData?.value;
    final remaining = (value?.pending ?? 0) + (value?.attention ?? 0);
    final conflict = (value?.conflicts ?? 0) > 0;
    final label = activity.running
        ? 'Sync ho rahi hai'
        : status.hasError
        ? 'Sync status check karein'
        : conflict
        ? 'Sync record check karein'
        : remaining > 0
        ? '$remaining records sync hona baqi hain'
        : value?.lastSyncedAt == null
        ? 'Cloud sync'
        : 'Sab local records sync hain';
    final theme = Theme.of(context);
    final color = conflict || status.hasError
        ? theme.colorScheme.error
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
                    Icon(conflict ? LucideIcons.triangleAlert : LucideIcons.cloud,
                      size: 16, color: color),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(child: Text(label,
                    style: theme.textTheme.bodySmall?.copyWith(color: color))),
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
    if (_busy || activity.running || !activity.connected) return;
    setState(() => _busy = true);
    try {
      await ref.read(billSyncServiceProvider).syncPendingBills(manual: true);
      if (mounted) widget.onSynced?.call();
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
    return status.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => AppErrorState(
        message: 'Sync status load nahi hua.',
        onRetry: () => ref.invalidate(syncStatusProvider),
      ),
      data: (value) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(activity.connected
              ? 'Records internet par khud sync hote hain.'
              : 'Network nahi hai. Local records mehfooz hain.'),
          const SizedBox(height: AppSpacing.md),
          Table(
            columnWidths: const {0: FlexColumnWidth(), 1: IntrinsicColumnWidth()},
            children: [
              for (final entry in [
                ('Sync ho chuke', value.synced),
                ('Baqi', value.pending),
                ('Dobara koshish', value.failed),
                ('Record check karein', value.conflicts),
              ])
                TableRow(children: [
                  Padding(padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    child: Text(entry.$1)),
                  Padding(padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    child: Text('${entry.$2}', textAlign: TextAlign.end)),
                ]),
            ],
          ),
          if (value.lastSyncedAt != null)
            Text('Aakhri sync: ${shopDateTime(value.lastSyncedAt)}',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: AppSpacing.md),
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
              label: _busy || activity.running ? 'Sync ho rahi hai...' : 'Ab sync karein',
              fullWidth: true,
              onPressed: _busy || activity.running ? null : _syncNow,
            ),
          ],
        ],
      ),
    );
  }
}
