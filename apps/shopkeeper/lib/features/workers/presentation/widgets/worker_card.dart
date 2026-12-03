import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../models/worker_summary.dart';

enum WorkerAction { select, edit, toggleStatus }

class WorkerCard extends StatelessWidget {
  const WorkerCard({
    super.key,
    required this.worker,
    required this.canManage,
    required this.busy,
    required this.onAction,
  });

  final WorkerSummary worker;
  final bool canManage;
  final bool busy;
  final ValueChanged<WorkerAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canSelect = worker.active && !worker.selected;
    final canEdit = canManage && !worker.isOwner;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: colors.primaryContainer,
                    foregroundColor: colors.primary,
                    child: Icon(
                      worker.isOwner
                          ? Icons.person_outline
                          : Icons.badge_outlined,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          worker.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          children: [
                            Text(
                              worker.isOwner ? 'Malik' : 'Worker',
                              style: theme.textTheme.bodySmall,
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm,
                                vertical: AppSpacing.xs,
                              ),
                              decoration: BoxDecoration(
                                color: worker.active
                                    ? colors.primaryContainer
                                    : colors.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                worker.selected
                                    ? 'Selected'
                                    : worker.active
                                    ? 'Active'
                                    : 'Band',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: worker.active
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (worker.phone != null &&
                            worker.phone!.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(worker.phone!, style: theme.textTheme.bodySmall),
                        ],
                      ],
                    ),
                  ),
                  if (canSelect || canEdit)
                    PopupMenuButton<WorkerAction>(
                      enabled: !busy,
                      tooltip: 'Worker options',
                      onSelected: onAction,
                      itemBuilder: (_) => [
                        if (canSelect)
                          const PopupMenuItem(
                            value: WorkerAction.select,
                            child: Text('Worker select karein'),
                          ),
                        if (canEdit) ...[
                          const PopupMenuItem(
                            value: WorkerAction.edit,
                            child: Text('Edit karein'),
                          ),
                          PopupMenuItem(
                            value: WorkerAction.toggleStatus,
                            child: Text(
                              worker.active ? 'Band karein' : 'Active karein',
                            ),
                          ),
                        ],
                      ],
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              ReportMetrics(
                items: [
                  ReportMetric(
                    'Cash balance',
                    worker.balance,
                    color: worker.balance < 0 ? colors.error : colors.primary,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
