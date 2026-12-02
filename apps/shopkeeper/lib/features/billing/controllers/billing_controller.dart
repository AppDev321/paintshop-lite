import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../products/data/products_repository.dart';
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
    await ref.read(billingRepositoryProvider).hold(state, heldId: heldId);
    if (ref.mounted) {
      heldId = null;
      state = [];
    }
  }

  Future<void> resume(String id) async {
    final bill = await ref.read(billingRepositoryProvider).loadHeld(id);
    if (ref.mounted) {
      heldId = id;
      state = bill.lines;
    }
  }

  Future<List<HeldBillSummary>> heldBills() =>
      ref.read(billingRepositoryProvider).heldBills();

  Future<void> deleteHeld(String id) =>
      ref.read(billingRepositoryProvider).deleteHeld(id);

  void add(BillLine line) => state = [...state, line];

  void edit(int index, BillLine line) {
    state = [...state]..[index] = line;
  }

  void remove(int index) {
    state = [...state]..removeAt(index);
  }

  Future<List<ProductItem>> search(String query) =>
      ref.read(productsRepositoryProvider).search(query, activeOnly: true);

  Future<List<BillPainter>> painters(String query) =>
      ref.read(billingRepositoryProvider).painters(query);

  Future<BillPaymentOptions> options() =>
      ref.read(billingRepositoryProvider).options();

  Future<void> openDay(Map<String, int> amounts) =>
      ref.read(billingRepositoryProvider).openDay(amounts);

  Future<BillSummary> save(BillPaymentInput input) async {
    final result = await ref
        .read(billingRepositoryProvider)
        .save(state, input, heldId: heldId);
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
