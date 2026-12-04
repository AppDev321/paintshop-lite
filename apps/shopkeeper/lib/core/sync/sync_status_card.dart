import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../widgets/app_feedback.dart';
import 'sync_status_provider.dart';
import 'bill_sync_service.dart';
import 'sync_issues_screen.dart';

class SyncStatusCard extends ConsumerStatefulWidget {
  const SyncStatusCard({super.key, this.onSynced});
  final VoidCallback? onSynced;

  @override
  ConsumerState<SyncStatusCard> createState() => _SyncStatusCardState();
}

class _SyncStatusCardState extends ConsumerState<SyncStatusCard> {
  bool _syncing = false;

  Future<void> _syncNow() async {
    if (_syncing) {
      return;
    }
    setState(() => _syncing = true);
    try {
      await ref.read(billSyncServiceProvider).syncPendingBills(manual: true);
      if (!mounted) return;
      ref.invalidate(syncStatusProvider);
      widget.onSynced?.call();
      if (mounted) {
        showAppMessage(context, 'Sync check mukammal. Baqi records ka status neeche dekhein.');
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(
          context,
          'Sync abhi nahi ho saka. Internet aur activation check karein.',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        ref.invalidate(syncStatusProvider);
        setState(() => _syncing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(syncStatusProvider);
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: status.when(
          loading: () => const Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: AppSpacing.sm),
              Text('Sync status load ho raha hai...'),
            ],
          ),
          error: (_, _) => Row(
            children: [
              const Icon(LucideIcons.cloudOff),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(child: Text('Sync status available nahi.')),
              TextButton(
                onPressed: () => ref.invalidate(syncStatusProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
          data: (value) {
            final hasAttention = value.attention > 0;
            final outstanding = value.pending + value.attention;
            final title = _syncing
                ? 'Sync ho rahi hai...'
                : hasAttention
                ? 'Sync mein masla hai'
                : outstanding > 0
                ? '$outstanding records baqi hain'
                : value.lastSyncedAt == null
                ? 'Abhi sync nahi hui'
                : 'Sab records sync hain';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      hasAttention ? LucideIcons.triangleAlert : LucideIcons.cloud,
                      color: hasAttention ? colors.error : colors.primary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
                    ),
                    IconButton(
                      tooltip: 'Ab sync karein',
                      onPressed: _syncing ? null : _syncNow,
                      icon: _syncing
                          ? const SizedBox(width: 18, height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(LucideIcons.refreshCw),
                    ),
                  ],
                ),
                if (outstanding > 0)
                  LinearProgressIndicator(
                    value: value.synced / (value.synced + outstanding),
                  ),
                if (value.lastSyncedAt != null)
                  Text(
                    'Aakhri sync: ${_formatDate(value.lastSyncedAt!)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (outstanding > 0) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text('Baqi: ${value.pending} · Sync: ${value.synced} · Retry: ${value.failed} · Conflict: ${value.conflicts}',
                    style: Theme.of(context).textTheme.bodySmall),
                  const Text('Local records mehfooz hain.'),
                ],
                if (hasAttention)
                  TextButton(
                    onPressed: () async {
                      await Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => const SyncIssuesScreen(),
                      ));
                      if (mounted) {
                        ref.invalidate(syncStatusProvider);
                        widget.onSynced?.call();
                      }
                    },
                    child: const Text('Masla dekhein / retry karein'),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _formatDate(String value) {
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return value;
    return '${date.day.toString().padLeft(2, '0')}-${date.month.toString().padLeft(2, '0')}-${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}
