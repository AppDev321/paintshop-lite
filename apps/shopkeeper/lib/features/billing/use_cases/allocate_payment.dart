import '../models/lite_payment.dart';

LitePaymentAllocation allocatePayment({
  required int total,
  required int previousDue,
  required bool registeredCustomer,
  required List<LitePayment> receipts,
}) {
  const maxAmount = 99999999999;
  if (total < 0 || total > maxAmount || previousDue < 0) {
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
      sale.update(
        receipt.method,
        (amount) => amount + salePart,
        ifAbsent: () => salePart,
      );
    }
    if (oldPart > 0) {
      final recovered = (recovery[receipt.method] ?? 0) + oldPart;
      if (recovered > maxAmount) {
        throw const FormatException('Wasooli ki raqam zyada hai.');
      }
      recovery[receipt.method] = recovered;
    }
  }
  if (!registeredCustomer && newDue > 0) {
    throw const FormatException('Udhar ke liye customer select karein.');
  }
  return LitePaymentAllocation(
    sale: List.unmodifiable(
      sale.entries.map((entry) => LitePayment(entry.key, entry.value)),
    ),
    recovery: List.unmodifiable(
      recovery.entries.map((entry) => LitePayment(entry.key, entry.value)),
    ),
    newDue: newDue,
    remainingPreviousDue: oldDue,
  );
}
