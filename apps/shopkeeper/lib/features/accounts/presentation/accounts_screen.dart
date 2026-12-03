import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_widgets.dart';
import '../controllers/accounts_controller.dart';
import '../models/account.dart';
import 'widgets/transfer_history.dart';
import 'account_action_form.dart';
import 'widgets/account_actions.dart';
import 'widgets/account_card.dart';
import 'widgets/account_forms.dart';
import 'widgets/account_history.dart';
import 'widgets/account_daily_history.dart';

class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accountsControllerProvider);
    final controller = ref.read(accountsControllerProvider.notifier);

    return state.when(
      loading: () => const AppLoading(),
      error: (_, _) => AppErrorState(
        message: 'Accounts load nahi huay.',
        onRetry: controller.reload,
      ),
      data: (data) => _AccountsContent(state: data, controller: controller),
    );
  }
}

class _AccountsContent extends StatefulWidget {
  const _AccountsContent({required this.state, required this.controller});

  final AccountsState state;
  final AccountsController controller;

  @override
  State<_AccountsContent> createState() => _AccountsContentState();
}

class _AccountsContentState extends State<_AccountsContent> {
  AccountsState get state => widget.state;
  AccountsController get controller => widget.controller;
  HistoryDates _dates = HistoryDates.period('Aaj');
  late Future<({Map<String, AccountPeriod> periods, int total})> _summary =
      _loadSummary();

  Future<({Map<String, AccountPeriod> periods, int total})> _loadSummary() =>
      controller.periodSummary(
        _dates.start,
        _dates.end,
        state.businessAccounts,
      );

  @override
  void didUpdateWidget(covariant _AccountsContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.state.accounts, state.accounts)) {
      _summary = _loadSummary();
    }
  }

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await runAppProgress<bool>(
        context,
        message: 'Save ho raha hai...',
        action: () async {
          await action();
          return true;
        },
      );
      if (context.mounted) {
        showAppMessage(
          context,
          'Record save ho gaya.',
          type: AppMessageType.success,
        );
      }
    } catch (error) {
      if (context.mounted) {
        showAppMessage(
          context,
          AccountsController.errorMessage(error),
          type: AppMessageType.error,
        );
      }
    }
  }

  Future<void> _add(BuildContext context) async {
    final values = await showAppBottomSheet<Map<String, String>>(
      context,
      title: 'Naya Account',
      builder: (_) => const AccountForm(),
    );
    if (values != null && context.mounted) {
      await _run(context, () => controller.add(values));
    }
  }

  Future<void> _transfer(BuildContext context) async {
    final accounts = state.businessAccounts;
    if (accounts.length < 2) {
      showAppMessage(
        context,
        'Transfer ke liye kam az kam do accounts chahiye.',
        type: AppMessageType.warning,
      );
      return;
    }
    final values = await showAppBottomSheet<Map<String, String>>(
      context,
      title: 'Raqam Transfer',
      builder: (_) => TransferForm(rows: accounts),
    );
    if (values != null && context.mounted) {
      await _run(context, () => controller.transfer(values));
    }
  }

  Future<void> _transferHistory(BuildContext context) async {
    await showAppBottomSheet<void>(
      context,
      title: 'Transfer History',
      builder: (_) => TransferHistory(
        initialDates: _dates,
        load: (offset, start, end) => controller.transfers(
          offset: offset,
          startDate: start,
          endDate: end,
        ),
      ),
    );
  }

  Future<void> _action(BuildContext context, AccountAction action) async {
    final accounts = action == AccountAction.adjust
        ? state.activeAccounts
        : state.businessAccounts;
    if (accounts.isEmpty) {
      showAppMessage(
        context,
        'Pehle account tayyar karein.',
        type: AppMessageType.warning,
      );
      return;
    }
    final options = accounts
        .map(
          (account) => AppSelectionOption(
            account.id,
            account.name,
            subtitle: 'Rs. ${Money.format(account.balance)}',
          ),
        )
        .toList();
    final values = await showAppBottomSheet<Map<String, String>>(
      context,
      title: action == AccountAction.adjust
          ? 'Balance Adjustment'
          : 'Owner Funds',
      builder: (_) => AccountActionForm(action: action, accounts: options),
    );
    if (values != null && context.mounted) {
      await _run(context, () => controller.applyAction(action, values));
    }
  }

  Future<void> _rename(BuildContext context, Account account) async {
    final name = await showAppBottomSheet<String>(
      context,
      title: 'Account Edit Karein',
      builder: (_) => AccountRenameForm(name: account.name),
    );
    if (name != null && context.mounted) {
      await _run(context, () => controller.rename(account.id, name));
    }
  }

  Future<void> _deactivate(BuildContext context, Account account) async {
    final confirmed = await showAppConfirmation(
      context,
      title: 'Account delete karein?',
      message:
          'Account active list se hat jayega. Purana hisaab mehfooz rahega.',
      destructive: true,
    );
    if (confirmed && context.mounted) {
      await _run(context, () => controller.deactivate(account.id));
    }
  }

  Future<void> _history(
    BuildContext context,
    Account account, {
    HistoryDates? dates,
  }) async {
    final action = await showAppBottomSheet<HistoryAction>(
      context,
      title: account.name,
      builder: (_) => AccountHistory(
        initialDates: dates ?? _dates,
        account: account,
        loadGroups: (start, end) =>
            controller.movementGroups(account.id, start, end),
        load: (offset, start, end, group) => controller.history(
          account.id,
          offset: offset,
          startDate: start,
          endDate: end,
          group: group,
        ),
        loadPeriod: (start, end) => controller.period(account.id, start, end),
        canManage: state.isOwner && (account.canManage || account.canRemove),
      ),
    );
    if (!context.mounted) {
      return;
    }
    if (action == HistoryAction.edit) {
      await _rename(context, account);
    } else if (action == HistoryAction.deactivate) {
      await _deactivate(context, account);
    }
  }

  List<Widget> _accountCards(
    Map<String, AccountPeriod> periods,
    HistoryDates dates,
  ) => [
    for (final account in state.businessAccounts)
      _accountCard(account, periods, dates),
    if (state.activeAccounts.any((account) => account.isPersonal)) ...[
      const SizedBox(height: AppSpacing.md),
      Text(
        'Malik ki personal raqam',
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(height: AppSpacing.sm),
      for (final account in state.activeAccounts.where(
        (account) => account.isPersonal,
      ))
        _accountCard(account, periods, dates),
    ],
  ];

  Widget _accountCard(
    Account account,
    Map<String, AccountPeriod> periods,
    HistoryDates dates,
  ) => AccountCard(
    account: Account(
      id: account.id,
      name: account.name,
      category: account.category,
      active: account.active,
      balance: periods[account.id]?.closing ?? 0,
    ),
    onTap: state.busy ? null : () => _history(context, account, dates: dates),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(AppSpacing.lg),
    children: [
      AccountActions(
        state: state,
        onAdd: () => _add(context),
        onTransfer: () => _transfer(context),
        onTransferHistory: () => _transferHistory(context),
        onAdjust: () => _action(context, AccountAction.adjust),
        onOwnerFunds: () => _action(context, AccountAction.ownerFunds),
      ),
      const SizedBox(height: AppSpacing.md),
      AppHistoryDates(
        value: _dates,
        onChanged: (value) => setState(() {
          _dates = value;
          _summary = _loadSummary();
        }),
      ),
      const SizedBox(height: AppSpacing.md),
      FutureBuilder<({Map<String, AccountPeriod> periods, int total})>(
        future: _summary,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const AppLoading();
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return const AppErrorState(
              message: 'Accounts ka hisaab load nahi hua.',
            );
          }
          final (:periods, :total) = snapshot.data!;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                margin: EdgeInsets.zero,
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _dates.start.isNotEmpty && _dates.start == _dates.end
                            ? 'Shop ki kul mojood raqam'
                            : 'Period ke akhir mein mojood raqam',
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Rs. ${Money.format(total)}',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: total < 0
                                  ? Theme.of(context).colorScheme.error
                                  : Theme.of(context).colorScheme.primary,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_dates.start.isNotEmpty && _dates.start == _dates.end)
                ..._accountCards(periods, _dates)
              else
                AccountDailyHistory(
                  key: ValueKey('${_dates.start}:${_dates.end}'),
                  dates: _dates,
                  accounts: state.accounts,
                  loadDays: controller.historyDays,
                  loadPeriods: controller.periods,
                  onAccount: (account, day) => _history(
                    context,
                    account,
                    dates: HistoryDates('Custom', day, day),
                  ),
                  busy: state.busy,
                ),
            ],
          );
        },
      ),
    ],
  );
}
