import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

class DeviceIdentity {
  DeviceIdentity(this._storage);

  final FlutterSecureStorage _storage;
  static const _installationKey = 'paintshop_lite.installation_id';
  Future<String>? _pending;

  Future<String> getInstallationId() async {
    final pending = _pending;
    if (pending != null) return pending;

    final request = _loadOrCreate();
    _pending = request;
    try {
      return await request;
    } finally {
      _pending = null;
    }
  }

  Future<String> _loadOrCreate() async {
    final existing = await _storage.read(key: _installationKey);
    if (existing != null && existing.isNotEmpty) return existing;

    final id = const Uuid().v4();
    await _storage.write(key: _installationKey, value: id);
    return id;
  }
}
