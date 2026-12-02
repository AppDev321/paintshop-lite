import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../activation/data/activation_provider.dart';
import '../../activation/data/activation_storage.dart';
import 'subscription_access_controller.dart';
import 'subscription_access_provider.dart';

final licenseWriteGuardProvider = Provider<LicenseWriteGuard>((ref) {
  return LicenseWriteGuard(
    ref.watch(activationStorageProvider),
    ref.watch(subscriptionAccessProvider),
  );
});

class LicenseWriteDenied implements Exception {
  const LicenseWriteDenied(this.message);
  final String message;
  @override
  String toString() => message;
}

class LicenseWriteGuard {
  LicenseWriteGuard(this._activation, this._access);
  final ActivationStorage _activation;
  final SubscriptionAccessController _access;

  Future<void> requireWrite({required String shopId}) async {
    final details = await _activation.read();
    if (details == null || details.shopId != shopId) {
      throw const LicenseWriteDenied('Shop ya device verify nahi hui.');
    }
    final result = await _access.check(
      shopId: details.shopId,
      deviceId: details.deviceId,
    );
    if (!result.canWrite) {
      throw const LicenseWriteDenied(
        'Naya record save karne ke liye license renew karein.',
      );
    }
  }
}
