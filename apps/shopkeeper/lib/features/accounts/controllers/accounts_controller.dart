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
    await service.ensureCashAccounts();
    final accounts = await service.list();
    return AccountsState(accounts: accounts, isOwner: owner);
  }

  Future<void> reload() async {
    if (state.asData?.value.busy == true) {
      return;
    }
    state = const AsyncLoading();
    final refreshed = await AsyncValue.guard(_load);
    if (ref.mounted) {
      state = refreshed;
    }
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

  Future<void> add(Map<String, String> values) => _run(
    () => _service.add(
      values['name']!,
      values['category']!,
      Money.parse(values['amount']!),
    ),
  );

  TransfersRepository get _transfers => ref.read(transfersRepositoryProvider);

  Future<List<TransferRecord>> transfers({
    int offset = 0,
    String startDate = '',
    String endDate = '',
  }) => _transfers.list(offset: offset, startDate: startDate, endDate: endDate);

  Future<void> transfer(Map<String, String> values) => _run(
    () => _service.transfer(
      values['from']!,
      values['to']!,
      Money.parse(values['amount']!),
      values['notes']!,
      allowNegative: values['negative'] == 'yes',
    ),
  );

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

  Future<void> deactivate(String id) => _run(() => _service.removeUnused(id));

  Future<({Map<String, AccountPeriod> periods, int total})> periodSummary(
    String start,
    String end,
    List<Account> accounts,
  ) async {
    final periods = await _service.periods(start, end);
    final total = accounts.fold<int>(
      0,
      (sum, account) => sum + (periods[account.id]?.closing ?? 0),
    );
    return (periods: periods, total: total);
  }

  Future<Map<String, AccountPeriod>> periods(String start, String end) =>
      _service.periods(start, end);

  Future<List<String>> historyDays(
    String start,
    String end, {
    String before = '',
  }) => _service.historyDays(start, end, before: before);

  Future<AccountPeriod> period(String id, String start, String end) =>
      _service.period(id, start, end);

  Future<List<AccountMovementGroup>> movementGroups(
    String id,
    String start,
    String end,
  ) => _service.movementGroups(id, start, end);

  Future<List<AccountTransaction>> history(
    String id, {
    int offset = 0,
    String startDate = '',
    String endDate = '',
    String group = '',
  }) => _service.history(
    id,
    offset: offset,
    startDate: startDate,
    endDate: endDate,
    group: group,
  );

  static String errorMessage(Object error) => switch (error) {
    LicenseWriteDenied e => e.message,
    FormatException e => e.message,
    StateError e => e.message.toString(),
    _ => 'Record save nahi ho saka. Dobara koshish karein.',
  };
}
