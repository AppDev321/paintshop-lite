import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_widgets.dart';
import '../controllers/reports_controller.dart';
import 'widgets/worker_settlement_form.dart';
import 'widgets/worker_history.dart';
import '../models/daily_report.dart';

class WorkerSettlementScreen extends ConsumerStatefulWidget {
  const WorkerSettlementScreen({
    super.key,
    required this.startDate,
    required this.endDate,
  });

  final String startDate, endDate;

  @override
  ConsumerState<WorkerSettlementScreen> createState() =>
      _WorkerSettlementScreenState();
}

class _WorkerSettlementScreenState
    extends ConsumerState<WorkerSettlementScreen> {
  late Future<DailyReport> _future = _load();
  bool _busy = false;

  Future<DailyReport> _load() => ref
      .read(reportsControllerProvider)
      .load(widget.startDate, widget.endDate);

  void _refresh() => setState(() => _future = _load());

  Future<void> _settle(
    WorkerFundsReport worker, {
    required bool payWorker,
  }) async {
    if (_busy) return;
    final report = await _future;
    if (!mounted) return;
    if (report.accounts.isEmpty) {
      showAppMessage(
        context,
        'Shop ka payment account available nahi.',
        isError: true,
      );
      return;
    }
    final input = await showAppBottomSheet<WorkerSettlementInput>(
      context,
      title: payWorker
          ? 'Worker Ko Paise Dein'
          : 'Worker Se Paise Receive Karein',
      heightFactor: .85,
      builder: (_) => WorkerSettlementForm(
        accounts: report.accounts,
        worker: worker,
        payWorker: payWorker,
      ),
    );
    if (input == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(reportsControllerProvider)
          .settleWorker(
            workerId: worker.id,
            shopAccountId: input.accountId,
            amount: input.amount,
            payWorker: payWorker,
            allowAdvance: input.allowAdvance,
          );
      if (mounted) {
        _refresh();
        showAppMessage(context, 'Worker ka hisaab update ho gaya.');
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(
          context,
          error is StateError
              ? error.message.toString()
              : error is FormatException
              ? error.message
              : 'Settlement save nahi hui.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _history(WorkerFundsReport worker) async {
    final corrected = await showAppBottomSheet<bool>(
      context,
      title: '${worker.name} · Hisaab History',
      heightFactor: .75,
      builder: (_) => WorkerHistory(worker: worker),
    );
    if (corrected == true && mounted) {
      _refresh();
      showAppMessage(context, 'Worker ka updated hisaab load ho gaya.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Worker Ka Hisaab')),
      body: FutureBuilder<DailyReport>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const AppLoading();
          }
          if (snapshot.hasError) {
            return AppErrorState(
              message: 'Worker ka hisaab load nahi hua.',
              onRetry: _refresh,
            );
          }
          final workers = snapshot.data!.workers;
          if (workers.isEmpty) {
            return const AppEmptyState(message: 'Koi worker mojood nahi.');
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.lg),
            itemCount: workers.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
            itemBuilder: (context, index) {
              final worker = workers[index];
              final positive = worker.balance > 0;
              final negative = worker.balance < 0;
              return Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              worker.name,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          if (!worker.active)
                            const Chip(label: Text('Inactive')),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        positive
                            ? 'Worker ke paas shop ki raqam'
                            : negative
                            ? 'Shop ne worker ko dene hain'
                            : 'Hisaab clear',
                        style: theme.textTheme.bodySmall,
                      ),
                      Text(
                        'Rs. ${Money.format(worker.balance.abs())}',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: negative
                              ? colors.error
                              : positive
                              ? colors.primary
                              : null,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          Expanded(
                            child: AppButton(
                              label: 'Paise Receive',
                              icon: LucideIcons.arrowDownLeft,
                              style: AppButtonStyle.secondary,
                              onPressed: _busy || !positive
                                  ? null
                                  : () => _settle(worker, payWorker: false),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: AppButton(
                              label: 'Worker Ko Dein',
                              icon: LucideIcons.arrowUpRight,
                              onPressed: _busy
                                  ? null
                                  : () => _settle(worker, payWorker: true),
                            ),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _busy ? null : () => _history(worker),
                          icon: const Icon(LucideIcons.history, size: 18),
                          label: const Text('Hisaab History'),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
