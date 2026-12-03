import 'dart:async';
import 'dart:convert';

import '../../../core/device/device_identity.dart';
import '../../../core/security/license_verifier.dart';
import '../domain/shop_license.dart';
import 'license_storage.dart';

class SubscriptionAccessController {
  SubscriptionAccessController(this._storage, this._verifier, this._identity);

  final LicenseStorage _storage;
  final LicenseVerifier _verifier;
  final DeviceIdentity _identity;
  Future<void> _pending = Future<void>.value();

  Future<LicenseVerification> check({
    required String shopId,
    required String deviceId,
  }) => _serialize(() => _evaluate(shopId: shopId, deviceId: deviceId));

  // IDs must come from trusted activation state, not the imported license.
  Future<LicenseVerification> accept({
    required String signedLicense,
    required String shopId,
    required String deviceId,
  }) => _serialize(
    () =>
        _evaluate(shopId: shopId, deviceId: deviceId, candidate: signedLicense),
  );

  // Only called after an authenticated server response explicitly denies access.
  Future<LicenseVerification> blockFromServer({
    required String shopId,
    required String deviceId,
    String reason = 'Admin ne access rok di hai. Admin se rabta karein.',
  }) => _serialize(() async {
    final stored = await _storage.read();
    if (stored == null) {
      return const LicenseVerification(LicenseStatus.invalid);
    }
    final result = await _evaluate(shopId: shopId, deviceId: deviceId);
    if (result.license == null) return result;
    await _storage.save(
      StoredLicense(
        envelope: stored.envelope,
        revision: stored.revision,
        payload: stored.payload,
        lastObservedAt: DateTime.now().toUtc().isAfter(stored.lastObservedAt)
            ? DateTime.now().toUtc()
            : stored.lastObservedAt,
        serverBlocked: true,
        blockReason: reason,
      ),
    );
    return LicenseVerification(
      LicenseStatus.expired,
      license: result.license,
      reason: reason,
    );
  });

  Future<LicenseVerification> _serialize(
    Future<LicenseVerification> Function() action,
  ) async {
    final previous = _pending;
    final finished = Completer<void>();
    _pending = finished.future;
    await previous;
    try {
      return await action();
    } finally {
      finished.complete();
    }
  }

  Future<LicenseVerification> _evaluate({
    required String shopId,
    required String deviceId,
    String? candidate,
  }) async {
    try {
      final stored = await _storage.read();
      final envelope = candidate ?? stored?.envelope;
      if (envelope == null) {
        return const LicenseVerification(
          LicenseStatus.invalid,
          reason: 'License mojood nahi hai.',
        );
      }
      final installationId = await _identity.getInstallationId();
      final now = DateTime.now().toUtc();
      final result = await _verifier.verify(
        signedLicense: envelope,
        installationId: installationId,
        shopId: shopId,
        deviceId: deviceId,
        now: now,
        minimumRevision: stored?.revision ?? 0,
        lastObservedAt: stored?.lastObservedAt,
        acceptedPayloadBase64: stored?.payload,
      );
      final license = result.license;
      if (license == null ||
          result.status == LicenseStatus.invalid ||
          result.status == LicenseStatus.clockRollback) {
        return result;
      }
      if (stored?.serverBlocked == true &&
          (candidate == null || license.revision <= stored!.revision)) {
        return LicenseVerification(
          LicenseStatus.expired,
          license: license,
          reason:
              stored!.blockReason ??
              'Admin ne access rok di hai. Naya license hasil karein.',
        );
      }
      // An expired renewal must not replace a usable license.
      if (candidate != null && result.status == LicenseStatus.expired) {
        return const LicenseVerification(
          LicenseStatus.invalid,
          reason: 'Naya license expire ho chuka hai.',
        );
      }
      final observed = stored?.lastObservedAt;
      final highWater = observed != null && observed.isAfter(now)
          ? observed
          : now;
      if (candidate != null || observed != highWater) {
        final payload =
            (jsonDecode(envelope) as Map<String, dynamic>)['payload'] as String;
        await _storage.save(
          StoredLicense(
            envelope: envelope,
            revision: license.revision,
            payload: payload,
            lastObservedAt: highWater,
            serverBlocked: false,
          ),
        );
      }
      return result;
    } catch (_) {
      return const LicenseVerification(
        LicenseStatus.invalid,
        reason: 'License storage verify nahi ho saki.',
      );
    }
  }
}
