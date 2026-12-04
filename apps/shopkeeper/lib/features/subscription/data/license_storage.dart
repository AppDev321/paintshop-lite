import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class StoredLicense {
  const StoredLicense({
    required this.envelope,
    required this.revision,
    required this.payload,
    required this.lastObservedAt,
    this.serverBlocked = false,
    this.blockReason,
  });

  final String envelope;
  final int revision;
  final String payload;
  final DateTime lastObservedAt;
  final bool serverBlocked;
  final String? blockReason;

  factory StoredLicense.fromJson(Map<String, dynamic> json) {
    final revision = json['revision'] as int;
    if (revision < 1) throw const FormatException('Invalid stored revision');
    return StoredLicense(
      envelope: json['envelope'] as String,
      revision: revision,
      serverBlocked: json['server_blocked'] == true,
      blockReason: json['block_reason'] as String?,
      payload: json['payload'] as String,
      lastObservedAt: DateTime.parse(json['last_observed_at'] as String)
          .toUtc(),
    );
  }

  Map<String, dynamic> toJson() => {
    'envelope': envelope,
    'revision': revision,
    'server_blocked': serverBlocked,
    'block_reason': blockReason,
    'payload': payload,
    'last_observed_at': lastObservedAt.toIso8601String(),
  };
}

class LicenseStorage {
  LicenseStorage(this._storage);
  final FlutterSecureStorage _storage;
  static const _key = 'paintshop_lite.signed_license.v1';

  Future<StoredLicense?> read() async {
    final value = await _storage.read(key: _key);
    if (value == null) return null;
    return StoredLicense.fromJson(jsonDecode(value) as Map<String, dynamic>);
  }

  Future<void> save(StoredLicense license) =>
      _storage.write(key: _key, value: jsonEncode(license.toJson()));
}
