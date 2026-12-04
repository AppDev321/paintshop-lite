import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/lite_repository_providers.dart';
import '../../billing/data/lite_billing_repository.dart';
import '../../billing/models/bill.dart';
import '../data/lite_returns_repository.dart';
import '../models/return_record.dart';
import '../use_cases/return_receipt.dart';

final returnsControllerProvider=Provider<ReturnsController>((ref)=>ReturnsController(
  ref.watch(liteReturnsRepositoryProvider),ref.watch(liteBillingRepositoryProvider)));

class ReturnsController {
  ReturnsController(this._repo,this._billing);
  final LiteReturnsRepository _repo;
  final LiteBillingRepository _billing;

  Future<List<ReturnRecord>> list(String search,{int offset=0,int limit=40,String startDate='',String endDate=''})=>
      _repo.list(search:search,offset:offset,limit:limit,startDate:startDate,endDate:endDate);

  Future<List<BillSummary>> searchBills(String search) async =>
      (await _billing.recent(search:search)).where((b)=>!b.cancelled).toList();

  Future<({List<ReturnableItem> items,int maximumCredit,int maximumRefund})> formData(String billId)=>
      _repo.formData(billId);

  Future<void> save(LiteReturnInput input) async {
    await _repo.save(billId:input.billId,quantities:input.quantities,creditOffset:input.creditOffset,
      refunds:input.refunds,reason:input.reason);
  }

  Future<void> printReceipt(ReturnRecord record)=>ReturnReceipt(_repo).printReceipt(record);
}
