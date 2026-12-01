import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../security/secure_storage_provider.dart';
import 'device_identity.dart';

final deviceIdentityProvider = Provider<DeviceIdentity>((ref) {
  return DeviceIdentity(ref.watch(secureStorageProvider));
});

final installationIdProvider = FutureProvider<String>((ref) {
  return ref.watch(deviceIdentityProvider).getInstallationId();
});
