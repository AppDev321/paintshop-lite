enum LicenseStatus { valid, gracePeriod, expired, invalid, clockRollback }

enum ConnectivityMode { offlineOnly, onlineOffline }

class ShopLicense {
  const ShopLicense({
    required this.shopId,
    required this.deviceId,
    required this.installationId,
    required this.connectivityMode,
    required this.revision,
    required this.issuedAt,
    required this.startsAt,
    required this.expiresAt,
    required this.gracePeriodDays,
    this.isLifetime = false,
  });

  final bool isLifetime;
  final String shopId;
  final String deviceId;
  final String installationId;
  final ConnectivityMode connectivityMode;
  final int revision;
  final DateTime issuedAt;
  final DateTime startsAt;
  final DateTime expiresAt;
  final int gracePeriodDays;

  DateTime get graceEndsAt => expiresAt.add(Duration(days: gracePeriodDays));

  factory ShopLicense.fromJson(Map<String, dynamic> json) {
    if (json['version'] is! int || ![1, 2].contains(json['version'])) {
      throw const FormatException('Unsupported license version');
    }
    final revision = json['revision'];
    final grace = json['grace_period_days'];
    if (revision is! int || revision < 1 || grace != 7 || grace is! int) {
      throw const FormatException('Invalid license revision or grace period');
    }
    final issuedAt = _utcDate(json['issued_at']);
    final startsAt = _utcDate(json['starts_at']);
    final lifetime = json['version'] == 2 && json['plan_type'] == 'lifetime';
    if (json['version'] == 2 && !lifetime) {
      throw const FormatException('Invalid lifetime plan');
    }
    if (lifetime && json['expires_at'] != null) {
      throw const FormatException('Lifetime expiry must be null');
    }
    // Internal compatibility value only; lifetime validity never depends on it.
    final expiresAt = lifetime
        ? DateTime.utc(9999, 1, 1)
        : _utcDate(json['expires_at']);
    if (issuedAt.isBefore(startsAt) ||
        (!lifetime &&
            (!expiresAt.isAfter(startsAt) ||
                !issuedAt.isBefore(expiresAt.add(Duration(days: grace)))))) {
      throw const FormatException('Invalid license dates');
    }
    return ShopLicense(
      shopId: _uuid(json['shop_id']),
      deviceId: _uuid(json['device_id']),
      installationId: _uuid(json['installation_id']),
      connectivityMode: switch (json['connectivity_mode']) {
        'offline_only' => ConnectivityMode.offlineOnly,
        'online_offline' => ConnectivityMode.onlineOffline,
        _ => throw const FormatException('Invalid connectivity mode'),
      },
      revision: revision,
      issuedAt: issuedAt,
      startsAt: startsAt,
      expiresAt: expiresAt,
      isLifetime: lifetime,
      gracePeriodDays: grace,
    );
  }

  static String _uuid(Object? value) {
    if (value is! String ||
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
        ).hasMatch(value)) {
      throw const FormatException('Invalid license identifier');
    }
    return value;
  }

  static DateTime _utcDate(Object? value) {
    if (value is! String) throw const FormatException('Invalid license date');
    final date = DateTime.tryParse(value);
    if (date == null || !date.isUtc || date.toIso8601String() != value) {
      throw const FormatException('Expected canonical UTC timestamp');
    }
    return date;
  }
}

class LicenseVerification {
  const LicenseVerification(this.status, {this.license, this.reason});

  final LicenseStatus status;
  final ShopLicense? license;
  final String? reason;

  bool get canWrite =>
      status == LicenseStatus.valid || status == LicenseStatus.gracePeriod;
}
