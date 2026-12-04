import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/lite_repository_providers.dart';
import '../../billing/models/lite_payment.dart';
import '../data/lite_expenses_repository.dart';
import '../models/lite_expense.dart';

final expensesControllerProvider = Provider<ExpensesController>(
  (ref) => ExpensesController(ref.watch(liteExpensesRepositoryProvider)),
);

class ExpensesController {
  ExpensesController(this._repo);
  final LiteExpensesRepository _repo;

  Future<List<LiteExpense>> list(String search, {
    int offset = 0, String startDate = '', String endDate = '',
  }) => _repo.list(search: search, offset: offset, startDate: startDate, endDate: endDate);

  Future<LiteExpensePeriod> period(String start, String end) =>
      _repo.period(start.isEmpty ? '2000-01-01' : start,
        end.isEmpty ? '9999-12-31' : end);

  Future<void> submit(String description, int amount, String date,
      PaymentMethod method, {LiteExpense? existing}) async {
    if (existing != null) {
      await _repo.editDescription(existing.id, existing.version, description);
    } else {
      await _repo.save(description: description, amount: amount, date: date, method: method);
    }
  }
}
