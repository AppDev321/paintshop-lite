import 'dart:convert';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_provider.dart';
import '../../../core/device/device_identity.dart';
import '../../../core/device/device_identity_provider.dart';
import '../../activation/data/activation_provider.dart';
import '../../activation/data/activation_storage.dart';
import '../domain/shop_license.dart';
import 'subscription_access_controller.dart';
import 'subscription_access_provider.dart';

final onlineRenewalProvider = Provider<OnlineRenewalService>((ref) {
  return OnlineRenewalService(
    ref.watch(supabaseProvider),
    ref.watch(deviceIdentityProvider),
    ref.watch(activationStorageProvider),
    ref.watch(subscriptionAccessProvider),
  );
});

class RenewalFailure implements Exception {
  const RenewalFailure(this.message);
  final String message;
}

class OnlineRenewalService {
  OnlineRenewalService(
    this._client,
    this._identity,
    this._storage,
    this._access,
  );

  final SupabaseClient _client;
  final DeviceIdentity _identity;
  final ActivationStorage _storage;
  final SubscriptionAccessController _access;
  Future<bool>? _inFlight;
  final Stopwatch _cooldown = Stopwatch();
  Duration _interval = const Duration(minutes: 5);

  Object? _decodeError(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<bool> refresh({bool automatic = false}) async {
    final pending = _inFlight;
    if (pending != null) return pending;
    final task = _refresh(automatic: automatic);
    _inFlight = task;
    try {
      return await task;
    } finally {
      _inFlight = null;
    }
  }

  String _denialMessage(Object? code) => switch (code) {
    'DEVICE_NOT_FOUND' => 'Yeh device admin ne revoke kar di hai. Nayi sale ya payment nahi kar sakte.',
    'SHOP_INACTIVE' =>
      'Shop admin ne suspend kar di hai. Nayi sale ya payment nahi kar sakte.',
    _ => 'Subscription active nahi hai. Admin se renewal karwayein.',
  };

  Future<bool> _refresh({required bool automatic}) async {
    if (automatic && _cooldown.isRunning && _cooldown.elapsed < _interval) {
      return false;
    }
    try {
      final details = await _storage.read();
      if (details == null) return false;
      final current = await _access.check(
        shopId: details.shopId,
        deviceId: details.deviceId,
      );
      if (current.license == null ||
          current.status == LicenseStatus.invalid ||
          current.status == LicenseStatus.clockRollback) {
        if (automatic) return false;
        throw const RenewalFailure(
          'Online renewal ke liye durust online license zaroori hai.',
        );
      }
      _interval = const Duration(minutes: 1);
      _cooldown
        ..reset()
        ..start();
      var session = _client.auth.currentSession;
      if (session == null ||
          session.user.id != details.authUserId ||
          !session.user.isAnonymous) {
        throw const RenewalFailure(
          'Device session mojood nahi hai. Admin se rabta karein.',
        );
      }
      if (session.isExpired) {
        session = (await _client.auth.refreshSession().timeout(
          const Duration(seconds: 5),
        )).session;
      }
      if (session == null ||
          session.user.id != details.authUserId ||
          !session.user.isAnonymous) {
        throw const RenewalFailure('Device session verify nahi ho saki.');
      }
      final installationId = await _identity.getInstallationId();
      final result = await _client.functions
          .invoke(
            'renew-license',
            headers: {'Authorization': 'Bearer ${session.accessToken}'},
            body: {'installation_id': installationId},
          )
          .timeout(const Duration(seconds: 5));
      final data = result.data is String
          ? jsonDecode(result.data as String)
          : result.data;
      if (result.status == 200 &&
          data is Map &&
          data['access_denied'] == true &&
          const [
            'DEVICE_NOT_FOUND',
            'SHOP_INACTIVE',
            'SUBSCRIPTION_REQUIRED',
          ].contains(data['error'])) {
        final reason = _denialMessage(data['error']);
        await _access.blockFromServer(
          shopId: details.shopId,
          deviceId: details.deviceId,
          reason: reason,
        );
        throw RenewalFailure(reason);
      }
      if (data is! Map ||
          result.status != 200 ||
          data['signed_license'] is! String) {
        throw const RenewalFailure('Server se durust license nahi mila.');
      }
      final verification = await _access.accept(
        signedLicense: data['signed_license'] as String,
        shopId: details.shopId,
        deviceId: details.deviceId,
      );
      if (!verification.canWrite) {
        throw RenewalFailure(
          verification.reason ?? 'License verify nahi ho saka.',
        );
      }
      _interval = const Duration(minutes: 1);
      return true;
    } on RenewalFailure {
      rethrow;
    } on FunctionException catch (error) {
      final raw = error.details;
      final data = raw is String ? _decodeError(raw) : raw;
      final code = data is Map ? data['error'] : null;
      if (error.status == 403 &&
          const [
            'DEVICE_NOT_FOUND',
            'SHOP_INACTIVE',
            'SUBSCRIPTION_REQUIRED',
          ].contains(code)) {
        final details = await _storage.read();
        if (details != null) {
          await _access.blockFromServer(
            shopId: details.shopId,
            deviceId: details.deviceId,
            reason: _denialMessage(code),
          );
        }
      }
      throw RenewalFailure(switch (code) {
        'SUBSCRIPTION_REQUIRED' =>
          'Subscription renew karwane ke liye admin se rabta karein.',
        'OFFLINE_LICENSE_REQUIRED' => 'Admin se offline license file lein.',
        'DEVICE_NOT_FOUND' ||
        'SHOP_INACTIVE' ||
        'INVALID_IDENTITY' ||
        'UNAUTHORIZED' =>
          'Device ya shop verify nahi ho saki. Admin se rabta karein.',
        'RATE_LIMITED' => 'Ek minute baad dobara koshish karein.',
        _ => 'Server se license nahi mil saka. Dobara koshish karein.',
      });
    } on AuthException catch (error) {
      if (const ['refresh_token_not_found', 'refresh_token_already_used',
        'session_not_found', 'user_not_found', 'session_expired'].contains(error.code)) {
        throw const RenewalFailure(
          'Device session valid nahi hai. Admin se rabta karein. Local records mehfooz hain.',
        );
      }
      throw const RenewalFailure(
        'Device session verify nahi ho saki. Dobara koshish karein.',
      );
    } catch (_) {
      throw const RenewalFailure(
        'Online renewal nahi ho saki. Internet check karein.',
      );
    }
  }
}
