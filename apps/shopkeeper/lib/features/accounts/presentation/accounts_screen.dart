import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../subscription/data/license_write_guard.dart';
import '../../../core/theme/app_colors.dart';

import '../../../core/widgets/app_widgets.dart';
import '../../../core/theme/app_spacing.dart';
import '../data/accounts_service.dart';
import 'account_action_form.dart';

class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});
  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  late Future<List<QueryRow>> _rows;
  bool _busy = false;
  bool _owner = false;
  AccountsService get service => ref.read(accountsServiceProvider);

  @override
  void initState() {
    super.initState();
    _rows = _load();
  }

  Future<List<QueryRow>> _load() async {
    _owner = await service.isOwner();
    return service.list();
  }

  void _refresh() {
    final future = _load();
    setState(() {
      _rows = future;
    });
  }

  Future<void> _run(
    Future<void> Function() action, {
    String success = 'Record save ho gaya.',
  }) async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
    });
    try {
      await runAppProgress<bool>(
        context,
        message: 'Save ho raha hai...',
        action: () async {
          await action();
          return true;
        },
      );
      if (!mounted) {
        return;
      }
      _refresh();
      showAppMessage(context, success, type: AppMessageType.success);
    } catch (error) {
      if (!mounted) return;
      final message = switch (error) {
        LicenseWriteDenied e => e.message,
        FormatException e => e.message,
        StateError e => e.message.toString(),
        _ => 'Record save nahi ho saka. Dobara koshish karein.',
      };
      showAppMessage(context, message, type: AppMessageType.error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _add() async {
    final result = await showAppBottomSheet<Map<String, String>>(
      context,
      title: 'Naya Account',
      builder: (_) => const _AccountForm(),
    );
    if (result == null || !mounted) {
      return;
    }
    await _run(
      () => service.add(
        result['name']!,
        result['category']!,
        AccountsService.parseMoney(result['amount']!),
      ),
    );
  }

  Future<void> _transfer(List<QueryRow> rows) async {
    final choices = rows
        .where(
          (r) =>
              r.read<int>('is_active') == 1 &&
              r.read<String>('account_category') != 'personal',
        )
        .toList();
    if (choices.length < 2) {
      showAppMessage(
        context,
        'Transfer ke liye kam az kam do accounts chahiye.',
        type: AppMessageType.warning,
      );
      return;
    }
    final result = await showAppBottomSheet<Map<String, String>>(
      context,
      title: 'Raqam Transfer',
      builder: (_) => _TransferForm(rows: choices),
    );
    if (result == null || !mounted) {
      return;
    }
    await _run(
      () => service.transfer(
        result['from']!,
        result['to']!,
        AccountsService.parseMoney(result['amount']!),
        result['notes']!,
        allowNegative: result['negative'] == 'yes',
      ),
    );
  }

  Future<void> _accountAction(
    List<QueryRow> rows,
    AccountAction action,
  ) async {
    final options = rows
        .where((row) => row.read<int>('is_active') == 1 &&
            (action == AccountAction.adjust ||
                row.read<String>('account_category') != 'personal'))
        .map((row) => AppSelectionOption(
              row.read<String>('id'),
              row.read<String>('name'),
              subtitle: 'Rs. ${AccountsService.money(row.read<int>('balance'))}',
            ))
        .toList();
    if (options.isEmpty) {
      showAppMessage(
        context,
        'Pehle account tayyar karein.',
        type: AppMessageType.warning,
      );
      return;
    }
    final result = await showAppBottomSheet<Map<String, String>>(
      context,
      title: action == AccountAction.adjust
          ? 'Balance Adjustment'
          : 'Malik Ki Raqam',
      builder: (_) => AccountActionForm(action: action, accounts: options),
    );
    if (result == null || !mounted) {
      return;
    }
    await _run(() async {
      final amount = AccountsService.parseMoney(result['amount']!);
      final increase = result['increase'] == 'yes';
      final account = result['account']!;
      final reason = result['reason']!;
      final allowNegative = result['negative'] == 'yes';
      if (action == AccountAction.adjust) {
        await service.adjust(
          account,
          increase ? amount : -amount,
          reason,
          allowNegative: allowNegative,
        );
      } else {
        await service.ownerFunds(
          account,
          increase ? 'contribution' : 'withdrawal',
          amount,
          reason,
          allowNegative: allowNegative,
        );
      }
    });
  }

  Future<void> _rename(QueryRow row) async {
    final name = await showAppBottomSheet<String>(
      context,
      title: 'Account Edit Karein',
      builder: (_) => AccountRenameForm(name: row.read<String>('name')),
    );
    if (name == null || !mounted) {
      return;
    }
    await _run(() => service.rename(row.read<String>('id'), name));
  }

  Future<void> _deactivate(QueryRow row) async {
    final confirmed = await showAppConfirmation(
      context,
      title: 'Account band karein?',
      message: 'Sirf zero balance wala account band ho sakta hai.',
      destructive: true,
    );
    if (confirmed && mounted) {
      await _run(() => service.deactivate(row.read<String>('id')));
    }
  }

  Future<void> _history(QueryRow account) async {
    final future = service.history(account.read<String>('id'));
    await showAppBottomSheet<void>(
      context,
      title: account.read<String>('name'),
      builder: (context) => FutureBuilder<List<QueryRow>>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const AppErrorState(message: 'Hisaab load nahi hua.');
          }
          if (!snapshot.hasData) {
            return const AppLoading();
          }
          final rows = snapshot.data!;
          final balance = account.read<int>('balance');
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Mojooda balance'),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Rs. ${AccountsService.money(balance)}',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: balance < 0
                                  ? AppColors.error
                                  : AppColors.primary,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_owner &&
                  account.read<int>('is_active') == 1 &&
                  ['bank', 'wallet'].contains(
                    account.read<String>('account_category'),
                  )) ...[
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        label: 'Edit Karein',
                        icon: Icons.edit_outlined,
                        style: AppButtonStyle.secondary,
                        onPressed: () async {
                          Navigator.pop(context);
                          await _rename(account);
                        },
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AppButton(
                        label: 'Band Karein',
                        icon: Icons.block,
                        style: AppButtonStyle.text,
                        onPressed: () async {
                          Navigator.pop(context);
                          await _deactivate(account);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              if (rows.isEmpty)
                const AppEmptyState(
                  message: 'Abhi koi entry nahi hai.',
                  icon: Icons.receipt_long_outlined,
                )
              else
                for (final row in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(row.read<String>('description')),
                    subtitle: Text(row.read<String>('business_date')),
                    trailing: Text(
                      'Rs. ${AccountsService.money(row.read<int>('debit_amount') - row.read<int>('credit_amount'))}',
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<QueryRow>>(
    future: _rows,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return AppErrorState(
          message: 'Accounts load nahi huay.',
          onRetry: _refresh,
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final rows = snapshot.data!;
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          if (!rows.any(
                (row) => row.read<String>('account_category') == 'cash',
              ) ||
              !rows.any(
                (row) => row.read<String>('account_category') == 'personal',
              )) ...[
            AppButton(
              label: 'Cash accounts tayyar karein',
              icon: Icons.account_balance_wallet_outlined,
              fullWidth: true,
              style: AppButtonStyle.secondary,
              onPressed: _busy
                  ? null
                  : () => _run(service.initializeCashAccounts),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Naya Account',
                  icon: Icons.add,
                  fullWidth: true,
                  onPressed: _busy || !_owner ? null : _add,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: AppButton(
                  label: 'Raqam Transfer',
                  icon: Icons.swap_horiz,
                  style: AppButtonStyle.secondary,
                  fullWidth: true,
                  onPressed: _busy ? null : () => _transfer(rows),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Balance Adjustment',
                  icon: Icons.tune,
                  style: AppButtonStyle.secondary,
                  fullWidth: true,
                  onPressed: _busy
                      ? null
                      : () => _accountAction(rows, AccountAction.adjust),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: AppButton(
                  label: 'Malik Ki Raqam',
                  icon: Icons.account_balance_wallet_outlined,
                  style: AppButtonStyle.secondary,
                  fullWidth: true,
                  onPressed: _busy
                      ? null
                      : () => _accountAction(rows, AccountAction.ownerFunds),
                ),
              ),
            ],
          ),
          if (rows.any(
                (row) => row.read<String>('account_category') == 'cash',
              ) &&
              rows.any(
                (row) => row.read<String>('account_category') == 'personal',
              ))
            Align(
              alignment: Alignment.centerRight,
              child: AppButton(
                label: 'Cash accounts check karein',
                icon: Icons.refresh,
                style: AppButtonStyle.text,
                onPressed: _busy
                    ? null
                    : () => _run(service.initializeCashAccounts),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Card(
                child: ListTile(
                  leading: Icon(switch (row.read<String>('account_category')) {
                    'bank' => Icons.account_balance_outlined,
                    'wallet' => Icons.phone_android,
                    'personal' => Icons.savings_outlined,
                    _ => Icons.account_balance_wallet_outlined,
                  }, color: AppColors.primary),
                  title: Text(row.read<String>('name')),
                  subtitle: Text(
                    row.read<int>('is_active') == 1 ? 'Active' : 'Band',
                    style: TextStyle(
                      color: row.read<int>('is_active') == 1
                          ? AppColors.success
                          : AppColors.textSecondary,
                    ),
                  ),
                  trailing: Text(
                    'Rs. ${AccountsService.money(row.read<int>('balance'))}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: row.read<int>('balance') < 0
                          ? AppColors.error
                          : AppColors.textPrimary,
                    ),
                  ),
                  onTap: _busy ? null : () => _history(row),
                  // Account management is available from the history sheet.

                  onLongPress: _busy || !_owner ||
                          row.read<int>('is_active') != 1 ||
                          !['bank', 'wallet'].contains(
                            row.read<String>('account_category'),
                          )
                      ? null
                      : () => _rename(row),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _AccountForm extends StatefulWidget {
  const _AccountForm();
  @override
  State<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<_AccountForm> {
  final name = TextEditingController();
  final amount = TextEditingController(text: '0');
  String category = 'bank';
  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppTextField(controller: name, label: 'Account ka naam'),
      const SizedBox(height: AppSpacing.md),
      AppSelectionField(
        label: 'Account ki qisam',
        value: category,
        options: const [
          AppSelectionOption('bank', 'Bank'),
          AppSelectionOption('wallet', 'JazzCash / Easypaisa'),
        ],
        onChanged: (value) => setState(() => category = value),
      ),
      const SizedBox(height: AppSpacing.md),
      AppTextField(
        controller: amount,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        label: 'Shuru ki raqam',
      ),
      const SizedBox(height: AppSpacing.lg),
      AppButton(
        label: 'Save Karein',
        icon: Icons.check,
        fullWidth: true,
        onPressed: () => Navigator.pop(context, {
          'name': name.text,
          'category': category,
          'amount': amount.text,
        }),
      ),
    ],
  );
}

class _TransferForm extends StatefulWidget {
  const _TransferForm({required this.rows});
  final List<QueryRow> rows;
  @override
  State<_TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends State<_TransferForm> {
  String? from;
  String? to;
  final amount = TextEditingController();
  final notes = TextEditingController();
  bool negative = false;
  @override
  void dispose() {
    amount.dispose();
    notes.dispose();
    super.dispose();
  }

  List<AppSelectionOption> get items => widget.rows
      .map(
        (r) => AppSelectionOption(
          r.read<String>('id'),
          r.read<String>('name'),
          subtitle: 'Rs. ${AccountsService.money(r.read<int>('balance'))}',
        ),
      )
      .toList();
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppSelectionField(
        label: 'Kis account se',
        value: from,
        options: items.where((item) => item.value != to).toList(),
        onChanged: (value) => setState(() => from = value),
      ),
      const SizedBox(height: AppSpacing.md),
      AppSelectionField(
        label: 'Kis account mein',
        value: to,
        options: items.where((item) => item.value != from).toList(),
        onChanged: (value) => setState(() => to = value),
      ),
      const SizedBox(height: AppSpacing.md),
      AppTextField(
        controller: amount,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        label: 'Raqam',
      ),
      const SizedBox(height: AppSpacing.md),
      AppTextField(controller: notes, label: 'Note (optional)'),
      const SizedBox(height: AppSpacing.sm),
      CheckboxListTile(
        value: negative,
        onChanged: (v) => setState(() => negative = v ?? false),
        title: const Text('Kam balance ho to bhi transfer karein'),
      ),
      const SizedBox(height: AppSpacing.md),
      AppButton(
        label: 'Transfer Karein',
        icon: Icons.swap_horiz,
        fullWidth: true,
        onPressed: from == null || to == null || from == to
            ? null
            : () => Navigator.pop(context, {
                'from': from!,
                'to': to!,
                'amount': amount.text,
                'notes': notes.text,
                'negative': negative ? 'yes' : 'no',
              }),
      ),
    ],
  );
}
