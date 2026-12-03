import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/controllers/admin_auth_controller.dart';
import '../data/shop_repository.dart';

final shopsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((
  ref,
) async {
  final access = await ref.watch(adminAccessProvider.future);
  if (access['status'] != 'authorized') throw StateError('Access denied');
  return ref.watch(shopRepositoryProvider).list();
});
final subscriptionsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final access = await ref.watch(adminAccessProvider.future);
      if (access['status'] != 'authorized') throw StateError('Access denied');
      return ref.watch(shopRepositoryProvider).subscriptions();
    });
