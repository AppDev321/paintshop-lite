import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../activation/data/activation_provider.dart';
import '../../activation/data/activation_storage.dart';
import 'subscription_access_controller.dart';
import 'subscription_access_provider.dart';
import 'license_lifecycle_state.dart';
import '../domain/shop_license.dart';

final licenseWriteGuardProvider = Provider<LicenseWriteGuard>((ref) {
  return LicenseWriteGuard(
    ref.watch(activationStorageProvider),
    ref.watch(subscriptionAccessProvider),
    database: ref.watch(databaseProvider),
    publish: (result) {
      if (ref.mounted) {
        ref.read(licenseLifecycleProvider.notifier).update(result);
      }
    },
  );
});

class LicenseWriteDenied implements Exception {
  const LicenseWriteDenied(this.message);
  final String message;
  @override
  String toString() => message;
}

class LicenseWriteGuard {
  LicenseWriteGuard(this._activation, this._access, {this._publish, AppDatabase? database})
      : _database = database;
  final AppDatabase? _database;
  final void Function(LicenseVerification)? _publish;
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
    _publish?.call(result);
    if (!result.canWrite) {
      throw LicenseWriteDenied(
        result.reason ?? 'Naya record save karne ke liye license renew karein.',
      );
    }
    final license = result.license;
    if (license != null) {
      await _database?.applyVerifiedShopMode(
        shopId: details.shopId,
        deviceId: details.deviceId,
        authUserId: details.authUserId,
        mode: license.connectivityMode == ConnectivityMode.offlineOnly
            ? 'offline_only' : 'online_offline',
      );
    }
  }
}
