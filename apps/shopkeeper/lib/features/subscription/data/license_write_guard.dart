import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../activation/data/activation_provider.dart';
import '../../activation/data/activation_storage.dart';
import 'subscription_access_controller.dart';
import 'subscription_access_provider.dart';
import 'online_renewal_service.dart';
import 'license_lifecycle_state.dart';
import '../domain/shop_license.dart';

final licenseWriteGuardProvider = Provider<LicenseWriteGuard>((ref) {
  return LicenseWriteGuard(
    ref.watch(activationStorageProvider),
    ref.watch(subscriptionAccessProvider),
    renewal: ref.watch(onlineRenewalProvider),
    publish: (result) => ref.read(licenseLifecycleProvider.notifier).update(result),
  );
});

class LicenseWriteDenied implements Exception {
  const LicenseWriteDenied(this.message);
  final String message;
  @override
  String toString() => message;
}

class LicenseWriteGuard {
  LicenseWriteGuard(this._activation, this._access, {OnlineRenewalService? renewal, void Function(LicenseVerification)? publish}) : _renewal = renewal, _publish = publish;
  final void Function(LicenseVerification)? _publish;
  final OnlineRenewalService? _renewal;
  final ActivationStorage _activation;
  final SubscriptionAccessController _access;

  Future<void> requireWrite({required String shopId}) async {
    final details = await _activation.read();
    if (details == null || details.shopId != shopId) {
      throw const LicenseWriteDenied('Shop ya device verify nahi hui.');
    }
    try {
      await _renewal?.refresh(automatic: true);
    } catch (_) {
      // Network failure is allowed; explicit server denial is persisted by renewal.
    }
    final result = await _access.check(
      shopId: details.shopId,
      deviceId: details.deviceId,
    );
    _publish?.call(result);
    if (!result.canWrite) {
      throw LicenseWriteDenied(
        result.reason ?? 'Naya record save karne ke liye license renew karein.',
      );
    }
  }
}
