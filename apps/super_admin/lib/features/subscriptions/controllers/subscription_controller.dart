import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/supabase_provider.dart';
import '../../shops/controllers/shop_controller.dart';
import '../domain/subscription_summary.dart';

final summaryProvider = FutureProvider.autoDispose<List<SubscriptionSummary>>((
  ref,
) async {
  final shops = ref.watch(shopsProvider.future);
  final subscriptions = ref.watch(subscriptionsProvider.future);
  final rows = await Future.wait([shops, subscriptions]);
  return summarize(rows[0], rows[1], DateTime.now());
});

String paymentOperationId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final h = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

final paymentControllerProvider = Provider((ref) => PaymentController(ref));

class PaymentController {
  PaymentController(this.ref);
  final Ref ref;
  Future<void> record({
    required String shop,
    required String operation,
    required DateTime date,
    required int amount,
    required int months,
    required String plan,
    required String method,
    required String reference,
  }) async {
    final iso =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    await ref
        .read(supabaseProvider)
        .rpc(
          'admin_record_plan_payment',
          params: {
            'p_shop': shop,
            'p_operation': operation,
            'p_paid_date': iso,
            'p_amount': amount,
            'p_months': plan == 'lifetime' ? 0 : months,
            'p_plan': plan,
            'p_method': method,
            'p_reference': reference,
          },
        );
    ref.invalidate(subscriptionsProvider);
  }
}
