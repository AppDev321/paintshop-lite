import 'package:flutter_test/flutter_test.dart';
import 'package:paintshop/features/billing/models/lite_payment.dart';
import 'package:paintshop/features/billing/use_cases/allocate_payment.dart';

void main() {
  test('full cash payment without customer', () {
    final result = allocatePayment(total: 100000, previousDue: 0,
      registeredCustomer: false,
      receipts: const [LitePayment(PaymentMethod.cash, 100000)]);
    expect(result.salePaid, 100000);
    expect(result.customerDue, 0);
  });
  test('partial online payment creates udhar', () {
    final result = allocatePayment(total: 100000, previousDue: 20000,
      registeredCustomer: true,
      receipts: const [LitePayment(PaymentMethod.online, 40000)]);
    expect(result.newDue, 60000);
    expect(result.customerDue, 80000);
  });
  test('split receipt preserves payment methods and old recovery', () {
    final result = allocatePayment(total: 100000, previousDue: 50000,
      registeredCustomer: true, receipts: const [
        LitePayment(PaymentMethod.cash, 70000),
        LitePayment(PaymentMethod.online, 50000),
      ]);
    expect(result.salePaid, 100000);
    expect(result.recovered, 20000);
    expect(result.recovery.single.method, PaymentMethod.online);
    expect(result.customerDue, 30000);
    expect(result.totalReceived, 120000);
  });
  test('zero payment is valid for registered customer', () {
    final result = allocatePayment(total: 100000, previousDue: 0,
      registeredCustomer: true, receipts: const []);
    expect(result.newDue, 100000);
  });
  test('anonymous udhar is rejected', () {
    expect(() => allocatePayment(total: 100000, previousDue: 0,
      registeredCustomer: false, receipts: const []), throwsFormatException);
  });
  test('overpayment is rejected rather than silently discarded', () {
    expect(() => allocatePayment(total: 100000, previousDue: 10000,
      registeredCustomer: true,
      receipts: const [LitePayment(PaymentMethod.cash, 120000)]),
      throwsFormatException);
  });
  test('invalid receipt amount is rejected', () {
    expect(() => allocatePayment(total: 100000, previousDue: 0,
      registeredCustomer: true,
      receipts: const [LitePayment(PaymentMethod.cash, -1)]),
      throwsFormatException);
  });
}
