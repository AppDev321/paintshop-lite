import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../billing/data/billing_repository.dart';
import '../../billing/models/bill.dart';
import '../data/expenses_repository.dart';
import '../models/expense.dart';

final expensesControllerProvider = Provider<ExpensesController>(
  (ref) => ExpensesController(
    ref.watch(expensesRepositoryProvider),
    ref.watch(billingRepositoryProvider),
  ),
);

class ExpensesController {
  ExpensesController(this._repo, this._billing);
  final ExpensesRepository _repo;
  final BillingRepository _billing;

  Future<List<Expense>> list(
    String search, {
    int offset = 0,
    String startDate = '',
    String endDate = '',
  }) => _repo.list(
    search,
    offset: offset,
    startDate: startDate,
    endDate: endDate,
  );

  Future<ExpensePeriod> period(String start, String end) =>
      _repo.period(start, end);

  Future<({List<BillAccount> accounts, List<Expense> recent})> formData(
    bool isNew,
  ) async {
    final accounts = (await _billing.options()).accounts;
    final recent = isNew ? await _repo.recentNames() : <Expense>[];
    return (accounts: accounts, recent: recent);
  }

  Future<void> submit(
    ExpenseInput input,
    Expense? expense,
    bool editing,
  ) async {
    if (editing) {
      await _repo.edit(expense!.id, input);
    } else if (expense == null) {
      await _repo.save(input);
    } else {
      await _repo.pay(expense.id, input.account!, input.paid);
    }
  }

  Future<void> cancel(String id) => _repo.cancel(id);
}
