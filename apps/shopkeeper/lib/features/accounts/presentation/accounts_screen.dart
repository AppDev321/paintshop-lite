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

  Future<void> _history(BuildContext context, Account account) async {
    final action = await showAppBottomSheet<HistoryAction>(
      context,
      title: account.name,
      builder: (_) => AccountHistory(
        initialDates: _dates,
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

  @override
  Widget build(BuildContext context) => ListView.builder(
    padding: const EdgeInsets.all(AppSpacing.lg),
    itemCount: state.activeAccounts.length + 1,
    itemBuilder: (context, index) {
      if (index == 0) {
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                onChanged: (value) => setState(() => _dates = value),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        );
      }
      final account = state.activeAccounts[index - 1];
      return FutureBuilder<AccountPeriod>(
        key: ValueKey(
          '${account.id}:${_dates.start}:${_dates.end}:${account.balance}',
        ),
        future: controller.period(account.id, _dates.start, _dates.end),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const AppErrorState(
              message: 'Account ka hisaab load nahi hua.',
            );
          }
          if (!snapshot.hasData) return const AppLoading();
          final p = snapshot.data!;
          return AccountCard(
            account: Account(
              id: account.id,
              name: account.name,
              category: account.category,
              active: account.active,
              balance: p.closing,
            ),
            onTap: state.busy ? null : () => _history(context, account),
          );
        },
      );
    },
  );
}
