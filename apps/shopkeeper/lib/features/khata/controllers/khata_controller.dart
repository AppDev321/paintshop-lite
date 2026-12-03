import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../billing/data/billing_repository.dart';
import '../../billing/models/bill.dart';
import '../data/khata_repository.dart';
import '../models/khata.dart';

final khataControllerProvider = Provider<KhataController>(
  (ref) => KhataController(
    ref.watch(khataRepositoryProvider),
    ref.watch(billingRepositoryProvider),
  ),
);

class KhataController {
  KhataController(this._repo, this._billing);
  final KhataRepository _repo;
  final BillingRepository _billing;

  Future<List<KhataPerson>> people(
    bool painter,
    String search, {
    int offset = 0,
    String? id,
  }) => _repo.people(painter, search, offset: offset, id: id);

  Future<KhataPerson> person(bool painter, String id) async =>
      (await _repo.people(painter, '', id: id)).single;

  Future<List<KhataEntry>> history(
    bool painter,
    String id, {
    int offset = 0,
    String startDate = '',
    String endDate = '',
  }) => _repo.history(
    painter,
    id,
    offset: offset,
    startDate: startDate,
    endDate: endDate,
  );

  Future<void> savePerson(
    bool painter,
    String name,
    String phone, {
    String? id,
  }) => _repo.savePerson(painter, name, phone, id: id);

  Future<void> nonCash(
    bool painter,
    String id,
    int amount, {
    required bool opening,
    required bool advance,
  }) async {
    if (opening) {
      await _repo.opening(painter, id, amount, advance: advance);
    } else {
      await _repo.offset(painter, id, amount);
    }
  }

  Future<void> move(bool painter, String id, KhataMovement input) =>
      _repo.move(painter, id, input);

  Future<BillPaymentOptions> paymentOptions() => _billing.options();

  Future<void> saveOpening(Map<String, int> amounts, String reason) =>
      _billing.openDay(amounts, reason: reason);
}
