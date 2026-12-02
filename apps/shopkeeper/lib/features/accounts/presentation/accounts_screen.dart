import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_widgets.dart';
import '../controllers/accounts_controller.dart';
import '../models/account.dart';
import '../models/transfer_record.dart';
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

class _AccountsContent extends StatelessWidget {
  const _AccountsContent({required this.state, required this.controller});

  final AccountsState state;
  final AccountsController controller;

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

  Future<void> _transfer(
    BuildContext context, {
    TransferRecord? previous,
  }) async {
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
      title: previous == null ? 'Raqam Transfer' : 'Transfer Edit Karein',
      builder: (_) => TransferForm(rows: accounts, previous: previous),
    );
    if (values != null && context.mounted) {
      await _run(
        context,
        () => controller.transfer(values, previous: previous),
      );
    }
  }

  Future<void> _transferHistory(BuildContext context) async {
    final record = await showAppBottomSheet<TransferRecord>(
      context,
      title: 'Transfer History',
      builder: (_) => TransferHistory(
        load: (offset) => controller.transfers(offset: offset),
      ),
    );
    if (record == null || !context.mounted) {
      return;
    }
    final action = await showAppBottomSheet<String>(
      context,
      title: 'Transfer Options',
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Transfer edit karein'),
            onTap: () => Navigator.pop(sheetContext, 'edit'),
          ),
          ListTile(
            leading: const Icon(Icons.cancel_outlined),
            title: const Text('Transfer cancel karein'),
            onTap: () => Navigator.pop(sheetContext, 'cancel'),
          ),
        ],
      ),
    );
    if (!context.mounted) {
      return;
    }
    if (action == 'edit') {
      await _transfer(context, previous: record);
    } else if (action == 'cancel') {
      final confirmed = await showAppConfirmation(
        context,
        title: 'Transfer cancel karein?',
        message: 'Purani raqam aur fee reverse hogi. Hisaab mehfooz rahega.',
        destructive: true,
      );
      if (confirmed && context.mounted) {
        final negative = await showAppConfirmation(
          context,
          title: 'Negative balance ki ijazat?',
          message: 'Agar balance kam ho to bhi cancellation karni hai?',
          confirmLabel: 'Ijazat dein',
          cancelLabel: 'Sirf kafi balance par',
        );
        if (context.mounted) {
          await _run(
            context,
            () => controller.cancelTransfer(record, negative),
          );
        }
      }
    }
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
      title: 'Account band karein?',
      message: 'Sirf zero balance wala account band ho sakta hai.',
      destructive: true,
    );
    if (confirmed && context.mounted) {
      await _run(context, () => controller.deactivate(account.id));
    }
  }

  Future<void> _history(BuildContext context, Account account) async {
    final history = controller.history(account.id);
    final action = await showAppBottomSheet<HistoryAction>(
      context,
      title: account.name,
      builder: (_) => AccountHistory(
        account: account,
        history: history,
        canManage: state.isOwner && account.canManage,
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
    itemCount: state.accounts.length + 1,
    itemBuilder: (context, index) {
      if (index == 0) {
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: AccountActions(
            state: state,
            onInitialize: () => _run(context, controller.initialize),
            onAdd: () => _add(context),
            onTransfer: () => _transfer(context),
            onTransferHistory: () => _transferHistory(context),
            onAdjust: () => _action(context, AccountAction.adjust),
            onOwnerFunds: () => _action(context, AccountAction.ownerFunds),
          ),
        );
      }
      final account = state.accounts[index - 1];
      return AccountCard(
        account: account,
        onTap: state.busy ? null : () => _history(context, account),
        onEdit: state.busy || !state.isOwner || !account.canManage
            ? null
            : () => _rename(context, account),
      );
    },
  );
}
