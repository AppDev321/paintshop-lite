import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/money.dart';
import '../../subscription/data/license_write_guard.dart';
import '../data/accounts_service.dart';
import '../data/transfers_repository.dart';
import '../models/transfer_record.dart';
import '../models/account.dart';

enum AccountAction { adjust, ownerFunds }

class AccountsState {
  const AccountsState({
    required this.accounts,
    required this.isOwner,
    this.busy = false,
  });

  final List<Account> accounts;
  final bool isOwner;
  final bool busy;

  List<Account> get businessAccounts => accounts
      .where((account) => account.active && !account.isPersonal)
      .toList();

  List<Account> get activeAccounts =>
      accounts.where((account) => account.active).toList();

  bool get cashReady =>
      accounts.any((account) => account.category == 'cash') &&
      accounts.any((account) => account.isPersonal);

  AccountsState withBusy(bool value) =>
      AccountsState(accounts: accounts, isOwner: isOwner, busy: value);
}

final accountsControllerProvider =
    AsyncNotifierProvider.autoDispose<AccountsController, AccountsState>(
      AccountsController.new,
    );

class AccountsController extends AsyncNotifier<AccountsState> {
  AccountsService get _service => ref.read(accountsServiceProvider);

  @override
  Future<AccountsState> build() => _load();

  Future<AccountsState> _load() async {
    final service = _service;
    final owner = await service.isOwner();
    final accounts = await service.list();
    return AccountsState(accounts: accounts, isOwner: owner);
  }

  Future<void> reload() async {
    if (state.asData?.value.busy == true) {
      return;
    }
    state = const AsyncLoading();
    state = await AsyncValue.guard(_load);
  }

  Future<void> _run(Future<void> Function() action) async {
    final current = state.asData?.value;
    if (current == null || current.busy) {
      throw StateError('Pehle chal raha kaam mukammal hone dein.');
    }
    state = AsyncData(current.withBusy(true));
    try {
      await action();
    } catch (_) {
      if (ref.mounted) {
        state = AsyncData(current);
      }
      rethrow;
    }
    // A refresh failure must not report an already committed write as failed.
    if (ref.mounted) {
      final refreshed = await AsyncValue.guard(_load);
      if (ref.mounted) {
        state = refreshed;
      }
    }
  }

  Future<void> initialize() => _run(_service.initializeCashAccounts);

  Future<void> add(Map<String, String> values) => _run(
    () => _service.add(
      values['name']!,
      values['category']!,
      Money.parse(values['amount']!),
    ),
  );

  TransfersRepository get _transfers => ref.read(transfersRepositoryProvider);

  Future<List<TransferRecord>> transfers({int offset = 0}) =>
      _transfers.list(offset: offset);

  Future<void> transfer(
    Map<String, String> values, {
    TransferRecord? previous,
  }) => _run(
    () => _transfers.save(
      TransferInput(
        from: values['from']!,
        to: values['to']!,
        amount: Money.parse(values['amount']!),
        fee: Money.parse(values['fee'] ?? '0'),
        notes: values['notes']!,
        allowNegative: values['negative'] == 'yes',
      ),
      previous: previous,
    ),
  );

  Future<void> cancelTransfer(TransferRecord previous, bool allowNegative) =>
      _run(() => _transfers.cancel(previous, allowNegative: allowNegative));

  Future<void> applyAction(AccountAction action, Map<String, String> values) =>
      _run(() async {
        final amount = Money.parse(values['amount']!);
        final increase = values['increase'] == 'yes';
        final account = values['account']!;
        final reason = values['reason']!;
        final allowNegative = values['negative'] == 'yes';
        if (action == AccountAction.adjust) {
          await _service.adjust(
            account,
            increase ? amount : -amount,
            reason,
            allowNegative: allowNegative,
          );
        } else {
          await _service.ownerFunds(
            account,
            increase ? 'contribution' : 'withdrawal',
            amount,
            reason,
            allowNegative: allowNegative,
          );
        }
      });

  Future<void> rename(String id, String name) =>
      _run(() => _service.rename(id, name));

  Future<void> deactivate(String id) => _run(() => _service.deactivate(id));

  Future<List<AccountTransaction>> history(String id) => _service.history(id);

  static String errorMessage(Object error) => switch (error) {
    LicenseWriteDenied e => e.message,
    FormatException e => e.message,
    StateError e => e.message.toString(),
    _ => 'Record save nahi ho saka. Dobara koshish karein.',
  };
}
