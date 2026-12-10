import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_provider.dart';

final shopRepositoryProvider = Provider<ShopRepository>(
  (ref) => ShopRepository(ref.watch(supabaseProvider)),
);

class ShopRepository {
  ShopRepository(this.client);
  final SupabaseClient client;

  Future<List<Map<String, dynamic>>> list() async {
    final rows = <Map<String, dynamic>>[];
    const pageSize = 100;
    for (var offset = 0; ; offset += pageSize) {
      final page = await client
          .from('shops')
          .select(
            'id,name,owner_name,phone,address,status,connectivity_mode,max_devices',
          )
          .order('name')
          .order('id')
          .range(offset, offset + pageSize - 1);
      rows.addAll(page);
      if (page.length < pageSize) return rows;
    }
  }

  Future<void> save(Map<String, dynamic> data, {String? id}) async {
    if (id == null) {
      await client.from('shops').insert(data);
    } else {
      final rows = await client
          .from('shops')
          .update(data)
          .eq('id', id)
          .select('id');
      if (rows.isEmpty) throw StateError('Shop not found or access denied');
    }
  }

  Future<void> deletePermanently({
    required String id,
    required String name,
    required String confirmation,
  }) async {
    await client.rpc(
      'admin_delete_shop_permanently',
      params: {
        'p_shop': id,
        'p_shop_name': name,
        'p_confirmation': confirmation,
      },
    );
  }

  Future<List<Map<String, dynamic>>> subscriptions() async {
    final rows = <Map<String, dynamic>>[];
    const size = 100;
    for (var offset = 0; ; offset += size) {
      final page = await client
          .from('shop_subscriptions')
          .select(
            'id,shop_id,amount:paid_amount,starts_at:starts_on,expires_at:expires_on,status,payment_method,paid_at,payment_reference,billing_anchor_day,plan_type:plan,purchased_months,created_at',
          )
          .order('created_at', ascending: false)
          .order('id')
          .range(offset, offset + size - 1);
      rows.addAll(page);
      if (page.length < size) return rows;
    }
  }
}
