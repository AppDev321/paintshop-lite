import '../models/lite_payment.dart';

/// Allocate only money actually received. No ledger, account or synthetic cash.
/// Payment order determines which method funds the current sale first.
LitePaymentAllocation allocatePayment({
  required int total,
  required int previousDue,
  required bool registeredCustomer,
  required List<LitePayment> receipts,
}) {
  // Keep values within the supported monetary range and integer precision.
  const maxAmount = 99999999999;
  if (total < 0 || total > maxAmount ||
      previousDue < 0 || previousDue > maxAmount) {
    throw const FormatException('Raqam sahi likhein.');
  }
  if (!registeredCustomer && previousDue != 0) {
    throw const FormatException('Customer select karein.');
  }
  var newDue = total;
  var oldDue = previousDue;
  final sale = <PaymentMethod, int>{};
  final recovery = <PaymentMethod, int>{};
  for (final receipt in receipts) {
    if (receipt.amount <= 0 || receipt.amount > maxAmount) {
      throw const FormatException('Payment ki raqam sahi likhein.');
    }
    final salePart = receipt.amount <= newDue ? receipt.amount : newDue;
    final oldPart = receipt.amount - salePart;
    if (oldPart > oldDue) {
      throw const FormatException('Wasooli kul baqaya se zyada nahi ho sakti.');
    }
    newDue -= salePart;
    oldDue -= oldPart;
    if (salePart > 0) {
      sale.update(receipt.method, (amount) => amount + salePart,
          ifAbsent: () => salePart);
    }
    if (oldPart > 0) {
      recovery.update(receipt.method, (amount) => amount + oldPart,
          ifAbsent: () => oldPart);
    }
  }
  if (!registeredCustomer && newDue > 0) {
    throw const FormatException('Udhar ke liye customer select karein.');
  }
  return LitePaymentAllocation(
    sale: List.unmodifiable(sale.entries.map(
      (entry) => LitePayment(entry.key, entry.value),
    )),
    recovery: List.unmodifiable(recovery.entries.map(
      (entry) => LitePayment(entry.key, entry.value),
    )),
    newDue: newDue,
    remainingPreviousDue: oldDue,
  );
}
