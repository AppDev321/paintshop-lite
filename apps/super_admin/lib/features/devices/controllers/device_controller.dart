import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/controllers/admin_auth_controller.dart';
import '../../shops/controllers/shop_controller.dart';
import '../data/device_repository.dart';

final devicesProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, shopId) async {
      final access = await ref.watch(adminAccessProvider.future);
      if (access['status'] != 'authorized') throw StateError('Access denied');
      return ref.watch(deviceRepositoryProvider).list(shopId);
    });

final deviceControllerProvider = Provider<DeviceController>(
  (ref) => DeviceController(ref),
);

class DeviceController {
  DeviceController(this.ref);
  final Ref ref;
  Future<void> configure(
    String shopId,
    String status,
    bool online,
    int limit,
  ) async {
    await ref
        .read(deviceRepositoryProvider)
        .configure(shopId, status, online, limit);
    ref.invalidate(shopsProvider);
    ref.invalidate(devicesProvider(shopId));
  }

  Future<void> convertOffline(
    String shopId,
    String status,
    String? keepDevice,
    List<String> expectedDevices,
    bool syncConfirmed,
  ) async {
    await ref.read(deviceRepositoryProvider).convertOffline(
      shopId, status, keepDevice, expectedDevices, syncConfirmed,
    );
    ref.invalidate(shopsProvider);
    ref.invalidate(devicesProvider(shopId));
  }

  Future<String> activationCode(String shopId) =>
      ref.read(deviceRepositoryProvider).activationCode(shopId);
  Future<Object?> issueLicense(String deviceId) =>
      ref.read(deviceRepositoryProvider).issueLicense(deviceId);
  Future<void> reactivate(String shopId, String deviceId) async {
    await ref.read(deviceRepositoryProvider).reactivate(deviceId);
    ref.invalidate(devicesProvider(shopId));
  }

  Future<void> revoke(String shopId, String deviceId) async {
    await ref.read(deviceRepositoryProvider).revoke(deviceId);
    ref.invalidate(devicesProvider(shopId));
  }
}
