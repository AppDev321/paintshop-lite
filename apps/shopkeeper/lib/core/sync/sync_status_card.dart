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
            final title = hasAttention
                ? 'Sync par attention zaroori hai'
                : value.pending > 0
                ? 'Records sync ka intezar kar rahe hain'
                : 'Sync status';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      hasAttention
                          ? LucideIcons.triangleAlert
                          : LucideIcons.cloud,
                      color: hasAttention ? colors.error : colors.primary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _syncing ? null : _syncNow,
                      icon: _syncing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(LucideIcons.refreshCw, size: 16),
                      label: const Text('Ab sync karein'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.lg,
                  runSpacing: AppSpacing.sm,
                  children: [
                    _Count(label: 'Baqi', count: value.pending),
                    _Count(label: 'Synced', count: value.synced),
                    _Count(label: 'Retry', count: value.failed),
                    _Count(label: 'Conflicts', count: value.conflicts),
                  ],
                ),
                if (value.lastSyncedAt != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Last sync: ${_formatDate(value.lastSyncedAt!)}',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
                if (hasAttention) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Failed ya conflict records ko check karein. Local data delete nahi kiya gaya.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.error),
                  ),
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
                    child: const Text('Sync masail dekhein'),
                  ),
                ],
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

class _Count extends StatelessWidget {
  const _Count({required this.label, required this.count});
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('$count', style: Theme.of(context).textTheme.titleMedium),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
