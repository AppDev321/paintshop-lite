import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'package:paintshop/core/security/license_verifier.dart';
import 'package:paintshop/features/subscription/domain/shop_license.dart';

Future<void> main() async {
  final algorithm = Ed25519();
  final keyPair = await algorithm.newKeyPair();
  final publicKey = await keyPair.extractPublicKey();
  final verifier = LicenseVerifier(
    publicKeyBase64: base64Encode(publicKey.bytes),
  );
  const shopId = '11111111-1111-4111-8111-111111111111';
  const deviceId = '22222222-2222-4222-8222-222222222222';
  const installationId = '33333333-3333-4333-8333-333333333333';
  final issued = DateTime.utc(2026, 12, 1);
  final expiry = DateTime.utc(2027, 1, 1);
  final fields = <String, dynamic>{
    'version': 1,
    'revision': 2,
    'shop_id': shopId,
    'device_id': deviceId,
    'installation_id': installationId,
    'connectivity_mode': 'offline_only',
    'issued_at': issued.toIso8601String(),
    'starts_at': issued.toIso8601String(),
    'expires_at': expiry.toIso8601String(),
    'grace_period_days': 7,
  };
  final payload = utf8.encode(jsonEncode(fields));
  final signature = await algorithm.sign(payload, keyPair: keyPair);
  final encodedPayload = base64Encode(payload);
  final envelope = jsonEncode({
    'payload': encodedPayload,
    'signature': base64Encode(signature.bytes),
  });
  Future<void> check(
    String name,
    LicenseStatus expected,
    DateTime now, {
    String? token,
    String? installation,
    int revision = 0,
    DateTime? observed,
    String? acceptedPayload,
  }) async {
    final result = await verifier.verify(
      signedLicense: token ?? envelope,
      installationId: installation ?? installationId,
      shopId: shopId,
      deviceId: deviceId,
      now: now,
      minimumRevision: revision,
      lastObservedAt: observed,
      acceptedPayloadBase64: acceptedPayload,
    );
    if (result.status != expected) {
      throw StateError('$name: expected $expected, got ${result.status}');
    }
    print('PASS: $name');
  }

  await check('Valid', LicenseStatus.valid, issued);
  await check('Grace starts', LicenseStatus.gracePeriod, expiry);
  await check(
    'Expired',
    LicenseStatus.expired,
    expiry.add(const Duration(days: 7)),
  );
  await check(
    'Wrong installation',
    LicenseStatus.invalid,
    issued,
    installation: shopId,
  );
  await check('Old revision', LicenseStatus.invalid, issued, revision: 3);
  await check(
    'Same accepted revision',
    LicenseStatus.valid,
    issued,
    revision: 2,
    acceptedPayload: encodedPayload,
  );
  await check(
    'Same revision without accepted payload',
    LicenseStatus.invalid,
    issued,
    revision: 2,
  );
  await check(
    'Clock rollback',
    LicenseStatus.clockRollback,
    issued,
    observed: issued.add(const Duration(hours: 1)),
  );
  final tampered = jsonEncode({
    'payload': base64Encode(
      utf8.encode(jsonEncode({...fields, 'revision': 99})),
    ),
    'signature': base64Encode(signature.bytes),
  });
  await check(
    'Tampered payload',
    LicenseStatus.invalid,
    issued,
    token: tampered,
  );
  await check('Malformed license', LicenseStatus.invalid, issued, token: '{}');
}
