import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/device/device_identity.dart';
import '../../subscription/data/subscription_access_controller.dart';
import '../../subscription/domain/shop_license.dart';
import 'activation_storage.dart';

class ActivationFailure implements Exception {
  const ActivationFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class ActivationService {
  ActivationService(this._client, this._identity, this._storage, this._access);
  final SupabaseClient _client;
  final DeviceIdentity _identity;
  final ActivationStorage _storage;
  final SubscriptionAccessController _access;
  bool _busy = false;
  static const _requestTimeout = Duration(seconds: 15);

  Future<ActivationDetails> activate({
    required String activationCode,
    required String deviceName,
    String? appVersion,
  }) async {
    if (_busy) {
      throw const ActivationFailure('Activation pehle se chal rahi hai.');
    }
    _busy = true;
    try {
      final code = activationCode.trim().toUpperCase();
      final name = deviceName.trim();
      if (!RegExp(r'^[A-Z2-9]{12}$').hasMatch(code)) {
        throw const ActivationFailure(
          '12 characters ka durust activation code likhein.',
        );
      }
      if (name.isEmpty || name.length > 100 || (appVersion?.length ?? 0) > 40) {
        throw const ActivationFailure(
          'Device ka durust naam aur version likhein.',
        );
      }
      final platform = Platform.isAndroid
          ? 'android'
          : Platform.isWindows
          ? 'windows'
          : null;
      if (platform == null) {
        throw const ActivationFailure(
          'Is device par activation supported nahi hai.',
        );
      }
      final existing = await _storage.read();
      if (existing != null) {
        final status = await _access.check(
          shopId: existing.shopId,
          deviceId: existing.deviceId,
        );
        if (status.license != null &&
            status.status != LicenseStatus.invalid &&
            status.status != LicenseStatus.clockRollback) {
          return existing;
        }
      }
      final installationId = await _identity.getInstallationId();
      final savedUserId = await _storage.readAuthUserId();
      final expectedUserId = existing?.authUserId ?? savedUserId;
      var session = _client.auth.currentSession;
      if (session == null) {
        if (expectedUserId != null) {
          throw const ActivationFailure(
            'Purani device session mojood nahi hai. Admin se rabta karein.',
          );
        }
        session = (await _client.auth.signInAnonymously()).session;
      }
      if (session == null ||
          !session.user.isAnonymous ||
          (expectedUserId != null && expectedUserId != session.user.id)) {
        throw const ActivationFailure(
          'Device ki authentication durust nahi hai. Admin se rabta karein.',
        );
      }
      // Bind the identity before any request can consume the activation code.
      final authUserId = session.user.id;
      await _storage.saveAuthUserId(authUserId);
      final result = await _client.functions
          .invoke(
            'activate-device',
            body: {
              'activation_code': code,
              'installation_id': installationId,
              'device_name': name,
              'platform': platform,
              'app_version': appVersion,
            },
          )
          .timeout(_requestTimeout);
      final data = result.data is String
          ? jsonDecode(result.data as String)
          : result.data;
      if (data is! Map) throw const FormatException('Invalid response');
      if (result.status != 200 || data['error'] != null) {
        throw ActivationFailure(_message(data['error']));
      }
      final details = ActivationDetails.fromJson({
        ...Map<String, dynamic>.from(data),
        'auth_user_id': authUserId,
        'welcome_confirmed': false,
      });
      if (existing != null &&
          (existing.shopId != details.shopId ||
              existing.deviceId != details.deviceId ||
              existing.authUserId != authUserId)) {
        throw const ActivationFailure(
          'Yeh device kisi aur shop ke saath registered hai.',
        );
      }
      final verification = await _access.accept(
        signedLicense: data['signed_license'] as String,
        shopId: details.shopId,
        deviceId: details.deviceId,
      );
      if (!verification.canWrite) {
        throw ActivationFailure(
          verification.reason ?? 'License verify nahi ho saka.',
        );
      }
      // If storage fails here, the same user and code can retry safely.
      await _storage.save(details);
      return details;
    } on ActivationFailure {
      rethrow;
    } on FunctionException catch (e) {
      final details = e.details;
      throw ActivationFailure(
        _message(details is Map ? details['error'] : null, status: e.status),
      );
    } on AuthException {
      throw const ActivationFailure(
        'Device authentication nahi ho saki. Internet check karein ya admin se rabta karein.',
      );
    } on SocketException {
      throw const ActivationFailure(
        'Internet connection check karein aur dobara koshish karein.',
      );
    } on TimeoutException {
      throw const ActivationFailure(
        'Server se jawab nahi mila. Isi code se dobara koshish karein.',
      );
    } catch (_) {
      throw const ActivationFailure(
        'Activation mukammal nahi hui. Isi code se dobara koshish karein.',
      );
    } finally {
      _busy = false;
    }
  }

  Future<ActivationDetails> loadProfile() async {
    final existing = await _storage.read();
    if (existing == null) throw const ActivationFailure('Activation required');
    if (existing.hasProfile) return existing;
    final session = _client.auth.currentSession;
    if (session == null ||
        session.user.id != existing.authUserId ||
        !session.user.isAnonymous) {
      throw const ActivationFailure(
        'Device session durust nahi. Admin se rabta karein.',
      );
    }
    final result = await _client.functions
        .invoke(
          'activate-device',
          body: {
            'action': 'shop_profile',
            'installation_id': await _identity.getInstallationId(),
          },
        )
        .timeout(_requestTimeout);
    final raw = result.data;
    final data = raw is String ? jsonDecode(raw) : raw;
    if (result.status != 200 ||
        data is! Map ||
        data['shop_id'] != existing.shopId ||
        data['device_id'] != existing.deviceId ||
        data['device_code'] != existing.deviceCode) {
      throw const ActivationFailure('Shop ki maloomat nahi mil saki.');
    }
    final updated = ActivationDetails.fromJson({
      ...existing.toJson(),
      ...Map<String, dynamic>.from(data),
      'auth_user_id': existing.authUserId,
      'welcome_confirmed': existing.welcomeConfirmed,
    });
    if (!updated.hasProfile) {
      throw const ActivationFailure(
        'Admin se shop ki maloomat mukammal karwayein.',
      );
    }
    await _storage.save(updated);
    return updated;
  }

  String _message(Object? code, {int? status}) => switch (code) {
    'RATE_LIMITED' =>
      'Bohat zyada koshishain. Ek minute baad dobara koshish karein.',
    'ACTIVATION_DENIED' => 'Activation code durust nahi, expire ho chuka hai ya shop active nahi hai.',
    'DEVICE_LIMIT' => 'Shop ki device limit poori ho chuki hai.',
    'SUBSCRIPTION_REQUIRED' => 'Shop ki subscription active nahi hai.',
    'INVALID_IDENTITY' || 'UNAUTHORIZED' =>
      'Device authentication durust nahi hai. Admin se rabta karein.',
    'INVALID_REQUEST' => 'Activation ki information durust nahi hai.',
    _ => status == 429 ? 'Ek minute baad dobara koshish karein.' : 'Activation nahi ho saki. Internet check karein aur isi code se dobara koshish karein.',
  };
}
