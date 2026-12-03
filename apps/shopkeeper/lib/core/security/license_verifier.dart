import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../../features/subscription/domain/shop_license.dart';

class LicenseVerifier {
  LicenseVerifier({required this.publicKeyBase64});

  final String publicKeyBase64;
  static const _clockTolerance = Duration(minutes: 5);
  static const _maxEnvelopeLength = 16384;

  Future<LicenseVerification> verify({
    required String signedLicense,
    required String installationId,
    required String shopId,
    required String deviceId,
    required DateTime now,
    required int minimumRevision,
    DateTime? lastObservedAt,
    String? acceptedPayloadBase64,
  }) async {
    if (publicKeyBase64.isEmpty || signedLicense.length > _maxEnvelopeLength) {
      return _invalid('License key ya format durust nahi hai.');
    }
    try {
      final envelope = jsonDecode(signedLicense) as Map<String, dynamic>;
      final payloadBase64 = envelope['payload'] as String;
      final payload = base64Decode(payloadBase64);
      final signature = base64Decode(envelope['signature'] as String);
      final publicKey = base64Decode(publicKeyBase64);
      if (signature.length != 64 || publicKey.length != 32) {
        return _invalid('License signature durust nahi hai.');
      }
      // Verify the original payload bytes, not re-encoded JSON.
      final verified = await Ed25519().verify(
        payload,
        signature: Signature(
          signature,
          publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519),
        ),
      );
      if (!verified) return _invalid('License signature durust nahi hai.');

      final license = ShopLicense.fromJson(
        jsonDecode(utf8.decode(payload)) as Map<String, dynamic>,
      );
      if (license.installationId != installationId ||
          license.shopId != shopId ||
          license.deviceId != deviceId) {
        return _invalid('Yeh license is device ke liye nahi hai.');
      }
      if (minimumRevision < 0 || license.revision < minimumRevision) {
        return _invalid('Yeh purana license hai.');
      }
      if (minimumRevision > 0 &&
          license.revision == minimumRevision &&
          (acceptedPayloadBase64 == null ||
              base64Encode(base64Decode(acceptedPayloadBase64)) !=
                  base64Encode(payload))) {
        return _invalid('License revision match nahi karti.');
      }
      final current = now.toUtc();
      final observed = lastObservedAt?.toUtc();
      if (observed != null && current.add(_clockTolerance).isBefore(observed)) {
        return LicenseVerification(
          LicenseStatus.clockRollback,
          license: license,
          reason: 'Device ki date aur time check karein.',
        );
      }
      final effectiveNow = observed != null && observed.isAfter(current)
          ? observed
          : current;
      if (effectiveNow.add(_clockTolerance).isBefore(license.issuedAt) ||
          effectiveNow.isBefore(license.startsAt)) {
        return _invalid('License abhi valid nahi hai.');
      }
      final status =
          license.isLifetime || effectiveNow.isBefore(license.expiresAt)
          ? LicenseStatus.valid
          : effectiveNow.isBefore(license.graceEndsAt)
          ? LicenseStatus.gracePeriod
          : LicenseStatus.expired;
      return LicenseVerification(status, license: license);
    } on FormatException {
      return _invalid('License format durust nahi hai.');
    } on TypeError {
      return _invalid('License format durust nahi hai.');
    }
  }

  LicenseVerification _invalid(String reason) =>
      LicenseVerification(LicenseStatus.invalid, reason: reason);
}
