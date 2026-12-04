import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../products/data/products_repository.dart';
import '../../../core/database/lite_repository_providers.dart';
import '../models/lite_payment.dart';
import '../../khata/models/khata.dart';
import '../../products/models/product_item.dart';
import '../../subscription/data/license_write_guard.dart';
import '../data/billing_repository.dart';
import '../models/bill.dart';

final billingControllerProvider =
    NotifierProvider.autoDispose<BillingController, List<BillLine>>(
      BillingController.new,
    );

final recentBillsProvider = FutureProvider.autoDispose<List<BillSummary>>(
  (ref) => ref.watch(billingRepositoryProvider).recent(),
);

class BillingController extends Notifier<List<BillLine>> {
  String? heldId;

  @override
  List<BillLine> build() => [];

  Future<void> hold() async {
    await ref.read(liteBillingRepositoryProvider).hold(state, heldId: heldId);
    if (ref.mounted) {
      heldId = null;
      state = [];
    }
  }

  Future<void> resume(String id) async {
    final bill = await ref.read(liteBillingRepositoryProvider).loadHeld(id);
    if (ref.mounted) {
      heldId = id;
      state = bill.lines;
    }
  }

  Future<List<HeldBillSummary>> heldBills() =>
      ref.read(liteBillingRepositoryProvider).heldBills();

  Future<void> deleteHeld(String id) =>
      ref.read(liteBillingRepositoryProvider).deleteHeld(id);

  void add(BillLine line) => state = [...state, line];

  void edit(int index, BillLine line) {
    state = [...state]..[index] = line;
  }

  void remove(int index) {
    state = [...state]..removeAt(index);
  }

  Future<List<ProductItem>> search(String query) =>
      ref.read(productsRepositoryProvider).search(query, activeOnly: true);

  Future<List<BillPainter>> painters(String query) async =>
      (await ref.read(liteKhataRepositoryProvider).painters(query))
        .map((p)=>BillPainter(p.id,p.name,p.phone)).toList();

  Future<String> createPainter(String name,String phone) =>
      ref.read(liteKhataRepositoryProvider).savePainter(name,phone);

  Future<KhataPerson> createCustomer(String name,String phone) async {
    final repo=ref.read(liteKhataRepositoryProvider);
    return repo.customer(await repo.saveCustomer(name,phone));
  }

  Future<void> createProduct(ProductInput input) =>
      ref.read(productsRepositoryProvider).save(input);

  Future<List<KhataPerson>> customers(String query) =>
      ref.read(liteKhataRepositoryProvider).customers(query);

  int subtotal(List<BillLine> lines) =>
      lines.fold<int>(0, (sum, line) => sum + line.total);

  Future<BillSummary> save(LiteBillPaymentInput input) async {
    final result=await ref.read(liteBillingRepositoryProvider).save(
      lines:state,receipts:input.receipts,discount:input.discount,
      customerId:input.customerId,heldId:heldId,commissions:input.commissions);
    if (ref.mounted) {
      heldId = null;
      state = [];
      ref.invalidate(recentBillsProvider);
    }
    return result;
  }

  static String errorMessage(Object error) => switch (error) {
    LicenseWriteDenied e => e.message,
    FormatException e => e.message,
    StateError e => e.message.toString(),
    _ => 'Record save nahi ho saka.',
  };
}

final billSubtotalProvider = Provider.autoDispose<int>((ref) {
  final lines = ref.watch(billingControllerProvider);
  return ref.read(billingControllerProvider.notifier).subtotal(lines);
});

final billRecordsControllerProvider = Provider<BillRecordsController>(
  (ref) => BillRecordsController(ref.watch(billingRepositoryProvider)),
);

class BillRecordsController {
  BillRecordsController(this._repo);
  final BillingRepository _repo;

  Future<List<BillSummary>> recent({
    String search = '',
    int offset = 0,
    String startDate = '',
    String endDate = '',
    String status = 'all',
  }) => _repo.recent(
    search: search,
    offset: offset,
    startDate: startDate,
    endDate: endDate,
    status: status,
  );

  Future<BillReceipt> receipt(String id) => _repo.receipt(id);
  Future<void> correctBill(String id, BillCorrection input) =>
      _repo.correctBill(id, input);

  Future<({List<BillAccount> accounts, int workerBalance})>
  missingOpening() async {
    final accounts = await _repo.openingAccounts();
    final workerBalance = accounts.isEmpty
        ? 0
        : await _repo.workerOpeningBalance();
    return (accounts: accounts, workerBalance: workerBalance);
  }

  Future<void> openDay(Map<String, int> amounts, {String reason = ''}) =>
      _repo.openDay(amounts, reason: reason);
}
