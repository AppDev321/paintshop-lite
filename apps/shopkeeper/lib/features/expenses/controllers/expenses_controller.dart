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
    int offset = 0, int limit = 40, String startDate = '', String endDate = '',
  }) => _repo.list(search: search, offset: offset, limit: limit, startDate: startDate, endDate: endDate);

  Future<List<String>> recentDescriptions() async {
    try {
      final rows = await _repo.list();
      final seen = <String>{};
      return rows.where((row) => !row.cancelled)
          .map((row) => row.description.trim())
          .where((value) => value.isNotEmpty && seen.add(value.toLowerCase()))
          .take(8)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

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
