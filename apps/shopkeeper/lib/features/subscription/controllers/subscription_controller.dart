import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../activation/data/activation_provider.dart';
import '../../activation/data/activation_storage.dart';
import '../data/subscription_access_controller.dart';
import '../data/subscription_access_provider.dart';
import '../data/online_renewal_service.dart';
import '../domain/shop_license.dart';

final subscriptionControllerProvider = Provider<SubscriptionController>(
  (ref) => SubscriptionController(
    ref.watch(activationStorageProvider),
    ref.watch(subscriptionAccessProvider),
    ref.watch(onlineRenewalProvider),
  ),
);

class SubscriptionController {
  SubscriptionController(this._storage, this._access, this._renewal);
  final ActivationStorage _storage;
  final SubscriptionAccessController _access;
  final OnlineRenewalService _renewal;
  static const _maxFileSize = 16384;

  Future<LicenseVerification> load() async {
    final details = await _storage.read();
    if (details == null) {
      return const LicenseVerification(
        LicenseStatus.invalid,
        reason: 'Pehle device activate karein.',
      );
    }
    return _access.check(shopId: details.shopId, deviceId: details.deviceId);
  }

  Future<bool> renew() => _renewal.refresh();

  Future<ActivationDetails> importDetails() async {
    final details = await _storage.read();
    if (details == null) {
      throw const FormatException('Pehle device activate karein.');
    }
    return details;
  }

  Future<LicenseVerification> importFile(
    XFile file,
    ActivationDetails details,
  ) async {
    // Android document providers may return a cached filename without the
    // original extension. Trust the signed envelope, not the filename.
    final length = await file.length();
    if (length == 0 || length > _maxFileSize) {
      throw const FormatException('License file ka size durust nahi hai.');
    }
    final bytes = <int>[];
    await for (final chunk in file.openRead(0, length)) {
      if (bytes.length + chunk.length > _maxFileSize) {
        throw const FormatException('License file bohat bari hai.');
      }
      bytes.addAll(chunk);
    }
    if (bytes.length != length) {
      throw const FormatException('License file dobara select karein.');
    }
    final String envelope;
    try {
      envelope = utf8.decode(bytes).trim();
      final parsed = jsonDecode(envelope);
      if (parsed is! Map<String, dynamic> ||
          parsed['payload'] is! String ||
          parsed['signature'] is! String) {
        throw const FormatException('Invalid license envelope');
      }
    } on FormatException {
      throw const FormatException('License file ka format durust nahi hai.');
    }
    return _access.accept(
      signedLicense: envelope,
      shopId: details.shopId,
      deviceId: details.deviceId,
    );
  }
}
