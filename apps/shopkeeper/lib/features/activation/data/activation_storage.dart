import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ActivationDetails {
  const ActivationDetails({
    required this.shopId,
    required this.deviceId,
    required this.deviceCode,
    required this.shopName,
    required this.authUserId,
    this.ownerName,
    this.phone,
    this.address,
    this.welcomeConfirmed = true,
  });

  final String shopId;
  final String deviceId;
  final String deviceCode;
  final String shopName;
  final String authUserId;
  final String? ownerName, phone, address;
  final bool welcomeConfirmed;
  bool get hasProfile =>
      (ownerName?.trim().isNotEmpty ?? false) &&
      (phone?.trim().isNotEmpty ?? false);

  factory ActivationDetails.fromJson(Map<String, dynamic> json) {
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    );
    final shop = json['shop_id'] as String;
    final device = json['device_id'] as String;
    final user = json['auth_user_id'] as String;
    final code = json['device_code'] as String;
    final name = json['shop_name'] as String;
    if (![shop, device, user].every(uuid.hasMatch) ||
        !RegExp(r'^PC[0-9]{2,8}$').hasMatch(code) ||
        name.trim().isEmpty) {
      throw const FormatException('Invalid activation details');
    }
    return ActivationDetails(
      shopId: shop,
      deviceId: device,
      deviceCode: code,
      shopName: name,
      authUserId: user,
      ownerName: json['owner_name'] as String?,
      phone: json['phone'] as String?,
      address: json['address'] as String?,
      welcomeConfirmed: json['welcome_confirmed'] != false,
    );
  }

  Map<String, dynamic> toJson() => {
    'shop_id': shopId,
    'device_id': deviceId,
    'device_code': deviceCode,
    'shop_name': shopName,
    'auth_user_id': authUserId,
    'owner_name': ownerName,
    'phone': phone,
    'address': address,
    'welcome_confirmed': welcomeConfirmed,
  };
}

class ActivationStorage {
  ActivationStorage(this._storage);
  final FlutterSecureStorage _storage;
  static const _key = 'paintshop_lite.activation.v1';
  static const _userKey = 'paintshop_lite.activation_auth_user.v1';

  Future<ActivationDetails?> read() async {
    final raw = await _storage.read(key: _key);
    return raw == null
        ? null
        : ActivationDetails.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> save(ActivationDetails details) =>
      _storage.write(key: _key, value: jsonEncode(details.toJson()));

  Future<String?> readAuthUserId() => _storage.read(key: _userKey);

  Future<void> saveAuthUserId(String id) =>
      _storage.write(key: _userKey, value: id);
}
