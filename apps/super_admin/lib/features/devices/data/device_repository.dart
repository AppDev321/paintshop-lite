import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_provider.dart';

final deviceRepositoryProvider = Provider<DeviceRepository>(
  (ref) => DeviceRepository(ref.watch(supabaseProvider)),
);

class DeviceRepository {
  DeviceRepository(this.client);
  final SupabaseClient client;

  Future<List<Map<String, dynamic>>> list(String shopId) async {
    final rows = <Map<String, dynamic>>[];
    const size = 100;
    for (var offset = 0; ; offset += size) {
      final page = await client
          .from('shop_devices')
          .select(
            'id,shop_id,device_name,device_code,platform,status,app_version,activated_at,last_seen_at,revoked_at',
          )
          .eq('shop_id', shopId)
          .order('device_code')
          .order('id')
          .range(offset, offset + size - 1);
      rows.addAll(page);
      if (page.length < size) return rows;
    }
  }

  Future<void> configure(
    String shopId,
    String status,
    bool online,
    int limit,
  ) async {
    await client.rpc(
      'admin_manage_shop_access',
      params: {
        'p_shop': shopId,
        'p_status': status,
        'p_mode': online ? 'online_offline' : 'offline_only',
        'p_limit': online ? limit : 1,
      },
    );
  }

  Future<void> convertOffline(
    String shopId,
    String status,
    String? keepDevice,
    List<String> expectedDevices,
    bool syncConfirmed,
  ) async {
    await client.rpc(
      'admin_convert_shop_offline',
      params: {
        'p_shop': shopId,
        'p_status': status,
        'p_keep_device': keepDevice,
        'p_expected_devices': expectedDevices,
        'p_sync_confirmed': syncConfirmed,
      },
    );
  }

  Future<String> activationCode(String shopId) async {
    final result = await client.rpc(
      'admin_create_activation_code',
      params: {'p_shop': shopId},
    );
    return result as String;
  }

  Future<Object?> issueLicense(String deviceId) async {
    final result = await client.functions.invoke(
      'issue-offline-license',
      body: {'device_id': deviceId},
    );
    if (result.status != 200) {
      throw StateError('License issuance failed');
    }
    return result.data;
  }

  Future<void> reactivate(String deviceId) async {
    await client.rpc(
      'admin_reactivate_shop_device',
      params: {'p_device': deviceId},
    );
  }

  Future<void> revoke(String deviceId) async {
    await client.rpc(
      'admin_revoke_shop_device',
      params: {'p_device': deviceId},
    );
  }
}
