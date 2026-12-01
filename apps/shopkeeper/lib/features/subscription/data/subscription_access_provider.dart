import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/device/device_identity_provider.dart';
import '../../../core/security/license_verifier_provider.dart';
import '../../../core/security/secure_storage_provider.dart';
import 'license_storage.dart';
import 'subscription_access_controller.dart';

final subscriptionAccessProvider = Provider<SubscriptionAccessController>((
  ref,
) {
  return SubscriptionAccessController(
    LicenseStorage(ref.watch(secureStorageProvider)),
    ref.watch(licenseVerifierProvider),
    ref.watch(deviceIdentityProvider),
  );
});
