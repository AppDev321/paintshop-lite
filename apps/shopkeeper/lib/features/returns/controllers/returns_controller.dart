import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../billing/data/billing_repository.dart';
import '../../billing/models/bill.dart';
import '../data/returns_repository.dart';
import '../models/return_record.dart';
import '../use_cases/return_receipt.dart';

final returnsControllerProvider = Provider<ReturnsController>(
  (ref) => ReturnsController(
    ref.watch(returnsRepositoryProvider),
    ref.watch(billingRepositoryProvider),
  ),
);

class ReturnsController {
  ReturnsController(this._repo, this._billing);
  final ReturnsRepository _repo;
  final BillingRepository _billing;

  Future<List<ReturnRecord>> list(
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

  Future<List<BillSummary>> searchBills(String search) =>
      _billing.recent(search: search);

  Future<List<BillSummary>> exchangeBills(
    String search,
    ReturnRecord record,
  ) async =>
      (await searchBills(search))
          .where((b) => b.due > 0 && b.id != record.billId)
          .toList();

  Future<List<BillAccount>> accounts() async =>
      (await _billing.options()).accounts;

  Future<
    ({
      List<ReturnableItem> items,
      List<ReturnCommission> commissions,
      List<BillAccount> accounts,
    })
  >
  formData(BillSummary? bill) async {
    final items = bill == null
        ? <ReturnableItem>[]
        : await _repo.items(bill.id);
    final commissions = bill == null
        ? <ReturnCommission>[]
        : await _repo.commissions(bill.id);
    return (items: items, commissions: commissions, accounts: await accounts());
  }

  int exchangeAmount(BillSummary bill, ReturnRecord record) =>
      bill.due < record.pending ? bill.due : record.pending;

  Future<void> save(ReturnInput input) => _repo.save(input);
  Future<void> refund(String id, String account, int amount) =>
      _repo.refund(id, account, amount);
  Future<void> exchange(String id, String bill, int amount) =>
      _repo.exchange(id, bill, amount);
  Future<void> printReceipt(ReturnRecord record) =>
      ReturnReceipt(_repo).printReceipt(record);
}
