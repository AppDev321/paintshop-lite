import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/finance_chip.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/daily_report.dart';
import '../../controllers/reports_controller.dart';

class WorkerHistory extends ConsumerStatefulWidget {
  const WorkerHistory({super.key, required this.worker});
  final WorkerFundsReport worker;

  @override
  ConsumerState<WorkerHistory> createState() => _WorkerHistoryState();
}

class _WorkerHistoryState extends ConsumerState<WorkerHistory> {
  late final Future<List<WorkerLedgerEntry>> _future = _load();

  Future<List<WorkerLedgerEntry>> _load() =>
      ref.read(reportsControllerProvider).workerHistory(widget.worker.id);

  Future<void> _cancel(WorkerLedgerEntry entry) async {
    final confirmed = await showAppConfirmation(
      context,
      title: 'Ghalat entry correct karein?',
      message: 'Sirf tab cancel karein jab asal mein paisay transfer nahi huay thay. Agar paisay move huay thay to is entry ko cancel na karein.',
      destructive: true,
    );
    if (!confirmed || entry.sourceId == null || !mounted) return;
    try {
      await ref
          .read(reportsControllerProvider)
          .correctWorkerSettlement(entry.sourceId!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        showAppMessage(
          context,
          error is StateError
              ? error.message.toString()
              : 'Correction nahi hui.',
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<WorkerLedgerEntry>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const AppLoading();
      }
      if (snapshot.hasError) {
        return const AppErrorState(message: 'History load nahi hui.');
      }
      final entries = snapshot.data ?? [];
      if (entries.isEmpty) {
        return const AppEmptyState(message: 'Abhi koi entry nahi.');
      }
      final theme = Theme.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Mojooda hisaab'),
                  Text(
                    'Rs. ${Money.format(widget.worker.balance)}',
                    style: theme.textTheme.headlineSmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          for (final entry in entries)
            Padding(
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
                          Icon(
                            entry.incoming > 0
                                ? LucideIcons.arrowDownLeft
                                : LucideIcons.arrowUpRight,
                            color: entry.incoming > 0
                                ? theme.colorScheme.primary
                                : theme.colorScheme.error,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              entry.description,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(entry.date, style: theme.textTheme.bodySmall),
                      const SizedBox(height: AppSpacing.sm),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FinanceChip(
                          entry.incoming > 0 ? '↓ Raqam aayi' : '↑ Raqam gayi',
                          amount: entry.incoming > 0
                              ? entry.incoming
                              : entry.outgoing,
                          color: entry.incoming > 0
                              ? theme.colorScheme.primary
                              : theme.colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (entry.counterpart.isNotEmpty)
                        Text('Doosra account: ${entry.counterpart}'),
                      if (entry.worker.isNotEmpty)
                        Text('Darj kiya: ${entry.worker}'),
                      const SizedBox(height: AppSpacing.sm),
                      FinanceChip(
                        'Entry ke baad balance',
                        amount: entry.runningBalance,
                        color: entry.runningBalance < 0
                            ? theme.colorScheme.error
                            : null,
                      ),
                      if (entry.canCorrect && entry.sourceId != null)
                        TextButton.icon(
                          onPressed: () => _cancel(entry),
                          icon: const Icon(LucideIcons.undo2),
                          label: const Text('Ghalat entry correct karein'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
