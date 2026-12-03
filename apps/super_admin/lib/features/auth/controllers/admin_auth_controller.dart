import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/admin_auth_repository.dart';

final adminAuthChangesProvider = StreamProvider(
  (ref) => ref.watch(adminAuthRepositoryProvider).changes,
);

final adminAccessProvider = FutureProvider.autoDispose<Map<String, dynamic>>((
  ref,
) {
  ref.watch(adminAuthChangesProvider);
  return ref.watch(adminAuthRepositoryProvider).access();
});
