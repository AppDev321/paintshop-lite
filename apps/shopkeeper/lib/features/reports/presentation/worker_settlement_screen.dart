import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/reports_repository.dart';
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
      .read(reportsRepositoryProvider)
      .summary(widget.startDate, widget.endDate);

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
    final input = await showAppBottomSheet<_WorkerSettlementInput>(
      context,
      title: payWorker
          ? 'Worker Ko Paise Dein'
          : 'Worker Se Paise Receive Karein',
      heightFactor: .85,
      builder: (_) => _WorkerSettlementForm(
        accounts: report.accounts,
        worker: worker,
        payWorker: payWorker,
      ),
    );
    if (input == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(reportsRepositoryProvider)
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
      builder: (_) => _WorkerHistory(worker: worker),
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

class _WorkerSettlementInput {
  const _WorkerSettlementInput(this.accountId, this.amount, this.allowAdvance);
  final String accountId;
  final int amount;
  final bool allowAdvance;
}

class _WorkerSettlementForm extends StatefulWidget {
  const _WorkerSettlementForm({
    required this.accounts,
    required this.worker,
    required this.payWorker,
  });

  final List<AccountDailyReport> accounts;
  final WorkerFundsReport worker;
  final bool payWorker;

  @override
  State<_WorkerSettlementForm> createState() => _WorkerSettlementFormState();
}

class _WorkerSettlementFormState extends State<_WorkerSettlementForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  late String? _account =
      widget.accounts.where((a) => a.category == 'cash').firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  bool _advance = false;

  int _parsed() {
    try {
      return Money.parse(_amount.text);
    } on FormatException {
      return 0;
    }
  }

  int get _amountOwed => widget.worker.balance < 0 ? -widget.worker.balance : 0;
  bool get _needsAdvance => widget.payWorker && _parsed() > _amountOwed;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.payWorker
              ? 'Shop se worker ko payment'
              : 'Worker se shop ko payment',
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSelectionField(
          label: 'Shop ka account',
          value: _account,
          options: [
            for (final account in widget.accounts)
              AppSelectionOption(account.id, account.name),
          ],
          onChanged: (value) => setState(() => _account = value),
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: _amount,
          label: 'Raqam',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() => _advance = false),
          validator: (value) {
            try {
              if (Money.parse(value ?? '') > 0) return null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
            return 'Raqam zero se zyada honi chahiye.';
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            for (final amount in [100000, 200000, 500000])
              ActionChip(
                label: Text('Rs. ${Money.format(amount)}'),
                onPressed: () =>
                    setState(() => _amount.text = Money.format(amount)),
              ),
            if (widget.worker.balance > 0 && !widget.payWorker)
              ActionChip(
                label: const Text('Poora Khata'),
                onPressed: () => setState(
                  () => _amount.text = Money.format(widget.worker.balance),
                ),
              ),
            if (_amountOwed > 0 && widget.payWorker)
              ActionChip(
                label: const Text('Poora Khata'),
                onPressed: () =>
                    setState(() => _amount.text = Money.format(_amountOwed)),
              ),
          ],
        ),
        if (_needsAdvance)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _advance,
            onChanged: (value) => setState(() => _advance = value ?? false),
            title: const Text(
              'Baqi se zyada raqam worker advance ke taur par dein',
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Hisaab Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _account == null || (_needsAdvance && !_advance)
              ? null
              : () {
                  if (!_form.currentState!.validate()) return;
                  Navigator.pop(
                    context,
                    _WorkerSettlementInput(
                      _account!,
                      Money.parse(_amount.text),
                      _advance,
                    ),
                  );
                },
        ),
      ],
    ),
  );
}

class _WorkerHistory extends ConsumerStatefulWidget {
  const _WorkerHistory({required this.worker});
  final WorkerFundsReport worker;

  @override
  ConsumerState<_WorkerHistory> createState() => _WorkerHistoryState();
}

class _WorkerHistoryState extends ConsumerState<_WorkerHistory> {
  late final Future<List<WorkerLedgerEntry>> _future = _load();

  Future<List<WorkerLedgerEntry>> _load() =>
      ref.read(reportsRepositoryProvider).workerHistory(widget.worker.id);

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
          .read(reportsRepositoryProvider)
          .cancelWorkerSettlement(
            entry.sourceId!,
            'Worker settlement history se correction',
          );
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
                      const Divider(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              entry.incoming > 0 ? 'Raqam aayi' : 'Raqam gayi',
                            ),
                          ),
                          Text(
                            'Rs. ${Money.format(entry.incoming > 0 ? entry.incoming : entry.outgoing)}',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: entry.incoming > 0
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.error,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (entry.counterpart.isNotEmpty)
                        Text('Doosra account: ${entry.counterpart}'),
                      if (entry.worker.isNotEmpty)
                        Text('Darj kiya: ${entry.worker}'),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Entry ke baad balance: Rs. ${Money.format(entry.runningBalance)}',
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
