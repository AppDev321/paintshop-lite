import '../../../core/utils/money.dart';
import '../models/bill.dart';

class PaymentCalculator {
  static int? money(String text) {
    try {
      return Money.parse(text.trim().isEmpty ? '0' : text);
    } on FormatException {
      return null;
    }
  }

  static int? received(String primary, Iterable<String> extras) {
    final first = money(primary);
    if (first == null) return null;
    var total = first;
    for (final text in extras) {
      final amount = money(text);
      if (amount == null) return null;
      total += amount;
    }
    return total;
  }

  static int advance(bool enabled, int available, int total) =>
      !enabled || total <= 0 ? 0 : (available < total ? available : total);

  static int salePaid(int received, int total, int advance) =>
      received.clamp(0, (total - advance).clamp(0, 99999999999)).toInt();

  static int recovered(int received, int salePaid, int oldDue) =>
      (received - salePaid).clamp(0, oldDue).toInt();

  static int newDue(int total, int advance, int salePaid) =>
      (total - advance - salePaid).clamp(0, 99999999999).toInt();

  static bool duplicatePainter(
    List<PainterCommissionInput> existing,
    PainterCommissionInput result,
  ) => existing.any(
    (p) =>
        (result.painterId != null && p.painterId == result.painterId) ||
        (p.phone.trim().isNotEmpty && p.phone.trim() == result.phone.trim()) ||
        (p.phone.trim().isEmpty &&
            result.phone.trim().isEmpty &&
            p.name.trim().toLowerCase() == result.name.trim().toLowerCase()),
  );

  static int? commission(String text, bool percent, int total) {
    try {
      final value = Money.parse(text);
      if (percent) {
        if (value > 10000) return null;
        return (total * value + 5000) ~/ 10000;
      }
      return value;
    } on FormatException {
      return null;
    }
  }
}
