import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/supabase_provider.dart';
import '../../../core/device/device_identity_provider.dart';
import '../../../core/security/secure_storage_provider.dart';
import '../../subscription/data/subscription_access_provider.dart';
import 'activation_service.dart';
import 'activation_storage.dart';

final activationStorageProvider = Provider<ActivationStorage>((ref) {
  return ActivationStorage(ref.watch(secureStorageProvider));
});

final activationServiceProvider = Provider<ActivationService>((ref) {
  return ActivationService(
    ref.watch(supabaseProvider),
    ref.watch(deviceIdentityProvider),
    ref.watch(activationStorageProvider),
    ref.watch(subscriptionAccessProvider),
  );
});
