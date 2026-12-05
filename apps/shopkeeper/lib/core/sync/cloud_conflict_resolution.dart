part of 'bill_sync_service.dart';

const _conflictTables = {
  'confirm_bill': 'bills',
  'correct_bill': 'bills',
  'cancel_bill': 'bills',
  'create_return': 'bills',
  'create_expense': 'expenses',
  'edit_expense': 'expenses',
  'create_customer': 'customers',
  'edit_customer': 'customers',
  'create_painter': 'painters',
  'edit_painter': 'painters',
  'create_worker': 'workers',
  'edit_worker': 'workers',
  'worker_status': 'workers',
  'recover_customer': 'customer_payments',
  'add_previous_due': 'customer_previous_dues',
  'pay_painter': 'painter_payments',
  'create_product': 'product_variants',
  'edit_product': 'product_variants',
};
const _billLinks = {
  'bills': 'id',
  'bill_items': 'bill_id',
  'bill_payments': 'bill_id',
  'customer_payments': 'source_bill_id',
  'painter_commissions': 'bill_id',
  'returns': 'bill_id',
  'return_items': 'bill_id',
  'refunds': 'bill_id',
};
const _catalogueTables = ['product_brands', 'product_categories', 'product_units', 'products'];
const _dependencyOrder = [..._catalogueTables, 'product_variants', 'workers', 'customers', 'painters'];

bool supportsCloudConflict(Object? type) => _conflictTables.containsKey(type);

typedef _Rows = Map<String, List<Map<String, dynamic>>>;

Map<String, dynamic> _asMap(Object? value) => Map<String, dynamic>.from(value as Map);

_Rows _asRows(Object? value) => _asMap(value).map((key, rows) => MapEntry(key, (rows as List).map(_asMap).toList()));

List<Map<String, dynamic>> _rowsOf(_Rows rows, String table) => rows[table] ?? [];

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNullSafe {
    final it = iterator;
    return it.moveNext() ? it.current : null;
  }
}

Map<String, dynamic>? _first(_Rows rows, String table) => _rowsOf(rows, table).isEmpty ? null : _rowsOf(rows, table).single;

bool _same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

Never _rejectConflict() => throw StateError('Cloud ka record ya local hisaab badal gaya. Dobara sync karein.');

class _PreviewReady implements Exception {
  const _PreviewReady(this.value);

  final Map<String, dynamic> value;
}

extension CloudConflictResolution on BillSyncService {
  Future<List<Map<String, dynamic>>> _scopedRows(ActivationDetails d, String table, String link, String id, {bool billAudit = false}) async {
    final rows = await _db
        .customSelect('SELECT * FROM $table WHERE shop_id=? AND $link=? ${billAudit ? "AND entity_type='bill'" : ""} ORDER BY id LIMIT 2001', variables: [Variable(d.shopId), Variable(id)])
        .get();
    if (rows.length > 2000) _rejectConflict();
    return rows.map((row) => _asMap(row.data)).toList();
  }

  Future<_Rows> _localConflictRows(ActivationDetails d, String table, String scope) async {
    final links = table == 'bills' ? _billLinks : {table: 'id'};
    final result = <String, List<Map<String, dynamic>>>{};
    for (final entry in links.entries) {
      result[entry.key] = await _scopedRows(d, entry.key, entry.value, scope);
    }
    if (table == 'bills') {
      result['audit_history'] = await _scopedRows(d, 'audit_history', 'entity_id', scope, billAudit: true);
    }
    return result;
  }

  Future<Map<String, dynamic>> _catalogueLocal(ActivationDetails d, _Rows rows) async {
    final variant = _first(rows, 'product_variants');
    final related = <String, dynamic>{};
    final deps = <String, List<Map<String, dynamic>>>{for (final t in _catalogueTables) t: []};
    if (variant != null) {
      for (final field in ['product_id', 'unit_id', 'packing_unit_id']) {
        related[field] = variant[field];
      }
      final product = await _scopedRows(d, 'products', 'id', variant['product_id'] as String);
      if (product.length != 1) _rejectConflict();
      deps['products'] = product;
      related['brand_id'] = product.single['brand_id'];
      related['category_id'] = product.single['category_id'];
      final units = {related['unit_id'], related['packing_unit_id']}.whereType<String>().toList()..sort();
      for (final id in units) {
        deps['product_units']!.addAll(await _scopedRows(d, 'product_units', 'id', id));
      }
      for (final entry in {'product_brands': 'brand_id', 'product_categories': 'category_id'}.entries) {
        final id = related[entry.value];
        if (id is String) deps[entry.key] = await _scopedRows(d, entry.key, 'id', id);
      }
    }
    return {'related': related, 'dependencies': deps};
  }

  Future<Map<String, dynamic>?> _conflictInput(ActivationDetails d, String operationId) async {
    final record = await _db.customSelect("SELECT * FROM sync_outbox WHERE shop_id=? AND id=? AND status='conflict'", variables: [Variable(d.shopId), Variable(operationId)]).getSingleOrNull();
    if (record == null) return null;
    final op = _asMap(record.data);
    final type = op['operation_type'] as String;
    final table = _conflictTables[type];
    final reason = op['last_error'];
    if (table == null || reason is! String || reason.startsWith('PAYLOAD_') || reason == 'OPERATION_ID_CONFLICT') return null;
    final conflicts = await _db
        .customSelect(
          "SELECT id FROM sync_conflicts WHERE shop_id=? AND operation_id=? AND status='pending' AND local_payload=? AND reason=? LIMIT 2",
          variables: [Variable(d.shopId), Variable(operationId), Variable(op['payload'] as String), Variable(reason)],
        )
        .get();
    if (conflicts.length != 1) return null;
    final payload = _decodeSyncPayload(op['payload'] as String);
    final entity = op['entity_id'] as String;
    var scope = entity;
    if (type == 'create_return') {
      final returned = await _scopedRows(d, 'returns', 'id', entity);
      if (returned.length != 1) return null;
      scope = returned.single['bill_id'] as String;
      final header = payload['return'];
      if (header is! Map || header['bill_id'] != scope || header['id'] != entity) return null;
    } else if (table == 'bills' && type != 'confirm_bill' && payload['bill_id'] != entity) {
      return null;
    }
    final rows = await _localConflictRows(d, table, scope);
    final target = _first(rows, table);
    if (target == null || target['shop_id'] != d.shopId) return null;
    if (table == 'workers' && target['role'] != 'worker') return null;
    if ((table == 'customers' || table == 'painters') && (target['merged_into_id'] != null || (table == 'painters' && target['personal_customer_id'] != null))) return null;
    if (table == 'bills' && !['confirmed', 'cancelled'].contains(target['status'])) return null;
    final cat = table == 'product_variants' ? await _catalogueLocal(d, rows) : {'related': <String, dynamic>{}, 'dependencies': <String, dynamic>{}};
    final cursor = await _db.customSelect('SELECT last_cursor FROM sync_state WHERE shop_id=?', variables: [Variable(d.shopId)]).getSingleOrNull();
    if (cursor == null) return null;
    return {'operation': op, 'table': table, 'scope': scope, 'cursor': cursor.read<int>('last_cursor'), 'rows': rows, 'related': cat['related'], 'dependencies': cat['dependencies']};
  }

  Future<Map<String, dynamic>> _fetchConflict(ActivationDetails d, Map<String, dynamic> input) async {
    final access = await _access.check(shopId: d.shopId, deviceId: d.deviceId);
    if (!access.canWrite || access.license?.connectivityMode != ConnectivityMode.onlineOffline || _supabase.auth.currentUser?.id != d.authUserId) _rejectConflict();
    final op = _asMap(input['operation']);
    final raw = await _supabase
        .rpc(
          'lite_sync_conflict_snapshot',
          params: {
            'p_installation_id': await _installationId(),
            'p_operation_type': op['operation_type'],
            'p_entity_id': op['entity_id'],
            'p_bill_id': op['operation_type'] == 'create_return' ? input['scope'] : null,
            'p_related': input['related'],
          },
        )
        .timeout(const Duration(seconds: 30));
    return _asMap(raw);
  }

  Future<Map<String, dynamic>> _conflictPlan(ActivationDetails d, Map<String, dynamic> input, Map<String, dynamic> remote) async {
    final op = _asMap(input['operation']);
    final current = await _conflictInput(d, op['id'] as String);
    if (current == null ||
        !_same(current, input) ||
        remote['shop_id'] != d.shopId ||
        remote['device_id'] != d.deviceId ||
        remote['cursor'] != input['cursor'] ||
        remote['entity_id'] != op['entity_id'] ||
        remote['operation_type'] != op['operation_type'] ||
        remote['target_table'] != input['table'] ||
        remote['scope_id'] != input['scope']) {
      _rejectConflict();
    }
    final table = input['table'] as String;
    final scope = input['scope'] as String;
    final local = _asRows(input['rows']);
    final cloud = _asRows(remote['rows']);
    final localDeps = _asRows(input['dependencies']);
    final deps = _asRows(remote['dependencies']);
    final links = table == 'bills' ? _billLinks : {table: 'id'};
    final expected = {...links.keys, if (table == 'bills') 'audit_history'};
    final depExpected = table == 'bills'
        ? _dependencyOrder.toSet()
        : table == 'product_variants'
        ? _catalogueTables.toSet()
        : <String>{};
    if (cloud.keys.toSet().difference(expected).isNotEmpty || cloud.length != expected.length || deps.keys.toSet().difference(depExpected).isNotEmpty || deps.length != depExpected.length) {
      _rejectConflict();
    }
    for (final group in [cloud, deps]) {
      for (final entry in group.entries) {
        final ids = <String>{};
        for (final row in entry.value) {
          final id = row['id'];
          if (id is! String || id.length != 36 || !ids.add(id) || row['shop_id'] != d.shopId || row['version'] is! int || (row['version'] as int) < 1) _rejectConflict();
          if (group == cloud) {
            if (entry.key == 'audit_history') {
              if (row['entity_type'] != 'bill' || row['entity_id'] != scope) _rejectConflict();
            } else if (row[links[entry.key]] != scope) {
              _rejectConflict();
            }
          }
        }
      }
    }
    if (_rowsOf(cloud, table).length > 1) _rejectConflict();
    if (table == 'bills' && _first(cloud, table) == null && cloud.entries.any((e) => e.key != 'audit_history' && e.value.isNotEmpty)) _rejectConflict();
    if (table == 'workers' && _first(cloud, table) != null && _first(cloud, table)!['role'] != 'worker') _rejectConflict();

    final protection = SyncPullProtection(_db, d.shopId);
    final changes = <Map<String, dynamic>>[];
    for (final set in [local, cloud, localDeps, deps]) {
      for (final entry in set.entries) {
        if (entry.key == 'audit_history') continue;
        for (final row in entry.value) {
          changes.add({
            'entity_type': entry.key,
            'entity_id': row['id'],
            'action': 'upsert',
            'row': entry.key == 'bill_items' ? {...row, 'variant_id': row['variant_id'] ?? row['product_variant_id']} : row,
          });
        }
      }
    }
    final targetScope = await protection.group(changes);
    if (targetScope.unknown || targetScope.overlaps(await protection.pending(excludingOperationId: op['id'] as String))) {
      _rejectConflict();
    }

    final held = await _db
        .customSelect('SELECT first_sequence,last_sequence,changes FROM sync_deferred_groups WHERE shop_id=? ORDER BY first_sequence LIMIT 501', variables: [Variable(d.shopId)])
        .get();
    if (held.length > 500) _rejectConflict();
    final selected = <Map<String, dynamic>>[];
    final knownItems = {
      for (final r in [..._rowsOf(local, 'bill_items'), ..._rowsOf(cloud, 'bill_items')]) r['id'],
    };
    bool primary(Map<String, dynamic> c, bool billAnchor) {
      final t = c['entity_type'];
      final row = c['row'];
      if (table != 'bills') return t == table && c['entity_id'] == scope;
      if (t == 'bill_items' && c['action'] == 'delete') return billAnchor || knownItems.contains(c['entity_id']);
      if (row is! Map) return t == 'bills' && c['entity_id'] == scope;
      if (t == 'audit_history') return row['entity_type'] == 'bill' && row['entity_id'] == scope;
      return links.containsKey(t) && row[links[t]] == scope;
    }

    bool coveredDependency(Map<String, dynamic> c) =>
        c['action'] == 'upsert' &&
        deps.containsKey(c['entity_type']) &&
        _rowsOf(deps, c['entity_type'] as String).any((r) => r['id'] == c['entity_id'] && c['version'] is int && (r['version'] as int) >= (c['version'] as int));
    for (final entry in held) {
      final group = _decodeDeferredGroup(entry.read<String>('changes'));
      final anchor = table == 'bills' && group.any((c) => c['entity_type'] == 'bills' && c['entity_id'] == scope);
      if (!group.any((c) => primary(c, anchor))) continue;
      if (group.isEmpty ||
          group.first['sequence'] != entry.read<int>('first_sequence') ||
          group.last['sequence'] != entry.read<int>('last_sequence') ||
          entry.read<int>('last_sequence') > (input['cursor'] as int)) {
        _rejectConflict();
      }
      for (final c in group) {
        if (!primary(c, anchor) && !coveredDependency(c)) _rejectConflict();
        final row = c['row'];
        if (c['action'] == 'upsert' && (row is! Map || row['shop_id'] != d.shopId || row['id'] != c['entity_id'])) _rejectConflict();
        if (c['action'] != 'upsert' && !(c['action'] == 'delete' && c['entity_type'] == 'bill_items' && row == null)) _rejectConflict();
        if (c['entity_type'] == 'audit_history' && !_rowsOf(cloud, 'audit_history').any((r) => r['id'] == c['entity_id'])) _rejectConflict();
      }
      selected.add(_asMap(entry.data));
    }
    final dates = <String>{};
    final customers = <String>{};
    final painters = <String>{};
    for (final set in [local, cloud]) {
      for (final entry in set.entries) {
        for (final row in entry.value) {
          final date = row['business_date'];
          if (date is String && date.length == 10 && DateTime.tryParse(date) != null) dates.add(date);
          if (row['customer_id'] is String) customers.add(row['customer_id'] as String);
          if (row['painter_id'] is String) painters.add(row['painter_id'] as String);
          if (entry.key == 'customers') customers.add(row['id'] as String);
          if (entry.key == 'painters') painters.add(row['id'] as String);
          if (entry.key == 'audit_history' && row['action'] == 'correct_bill') {
            final after = row['after_data'];
            final map = after is String ? jsonDecode(after) : after;
            final stamp = map is Map ? map['updated_at'] ?? row['created_at'] : row['created_at'];
            final parsed = stamp is String ? DateTime.tryParse(stamp) : null;
            if (parsed != null) dates.add(parsed.toUtc().add(const Duration(hours: 5)).toIso8601String().substring(0, 10));
          }
        }
      }
    }
    final names = <String, String>{};
    for (final pair in [('customers', customers), ('painters', painters)]) {
      for (final id in pair.$2.toList()..sort()) {
        final matches = await _scopedRows(d, pair.$1, 'id', id);
        final remoteName = _rowsOf(deps, pair.$1).where((r) => r['id'] == id).firstOrNullSafe?['name'];
        final name = matches.isNotEmpty ? matches.single['name'] : remoteName;
        names['${pair.$1}:$id'] = name?.toString() ?? (pair.$1 == 'customers' ? 'Customer' : 'Painter');
      }
    }
    return {'input': input, 'remote': remote, 'held': selected, 'dates': dates.toList()..sort(), 'names': names};
  }

  Future<void> _replaceConflict(ActivationDetails d, Map<String, dynamic> plan) async {
    final input = _asMap(plan['input']);
    final op = _asMap(input['operation']);
    final remote = _asMap(plan['remote']);
    final table = input['table'] as String;
    final scope = input['scope'] as String;
    final id = op['id'] as String;
    final local = _asRows(input['rows']);
    final cloud = _asRows(remote['rows']);
    final deps = _asRows(remote['dependencies']);
    final localDeps = _asRows(input['dependencies']);
    Future<void> remove(String t, String key, String value) => _db.customStatement('DELETE FROM $t WHERE shop_id=? AND $key=?', [d.shopId, value]);

    for (final t in _dependencyOrder) {
      for (final row in _rowsOf(deps, t)) {
        await _apply(t, Map<String, dynamic>.of(row), d);
        final saved = await _scopedRows(d, t, 'id', row['id'] as String);
        if (saved.length != 1 || saved.single['version'] != row['version']) _rejectConflict();
      }
    }
    if (table == 'bills') {
      for (final t in ['return_items', 'refunds', 'returns', 'customer_payments', 'painter_commissions', 'bill_payments', 'bill_items']) {
        await remove(t, _billLinks[t]!, scope);
      }
      if (_first(cloud, 'bills') == null) {
        await remove('bills', 'id', scope);
      } else {
        for (final t in _billLinks.keys) {
          for (final row in _rowsOf(cloud, t)) {
            await _apply(t, Map<String, dynamic>.of(row), d, replaceVersion: true);
          }
        }
      }
      final authoritative = {for (final a in _rowsOf(cloud, 'audit_history')) a['id']};
      final payload = _decodeSyncPayload(op['payload'] as String);
      for (final audit in _rowsOf(local, 'audit_history')) {
        if (audit['action'] != 'correct_bill' || authoritative.contains(audit['id'])) continue;
        final previouslyRejected = await _db
            .customSelect(
              r"""SELECT id FROM sync_outbox WHERE shop_id=? AND entity_id=? AND status='synced' AND last_error='RESOLVED_CLOUD'
             AND json_extract(CASE WHEN json_valid(payload) THEN payload ELSE '{}' END,'$.audit_id')=? LIMIT 1""",
              variables: [Variable(d.shopId), Variable(scope), Variable(audit['id'] as String)],
            )
            .getSingleOrNull();
        if (audit['id'] != payload['audit_id'] && previouslyRejected == null) _rejectConflict();
        await _db.customStatement("UPDATE audit_history SET action='rejected_correct_bill' WHERE shop_id=? AND id=? AND action='correct_bill'", [d.shopId, audit['id']]);
      }
      for (final row in _rowsOf(cloud, 'audit_history')) {
        await _apply('audit_history', Map<String, dynamic>.of(row), d, replaceVersion: true);
      }
    } else {
      final row = _first(cloud, table);
      if (row == null) {
        if (table == 'workers') {
          await _db.customStatement('UPDATE local_device_state SET last_selected_worker_id=NULL WHERE last_selected_worker_id=? AND device_id IN (SELECT id FROM shop_devices WHERE shop_id=?)', [
            scope,
            d.shopId,
          ]);
        }
        await remove(table, 'id', scope);
      } else {
        await _apply(table, Map<String, dynamic>.of(row), d, replaceVersion: true);
      }
      if (table == 'product_variants') {
        for (final t in ['products', 'product_units', 'product_brands', 'product_categories']) {
          final present = {for (final r in _rowsOf(deps, t)) r['id']};
          for (final row in _rowsOf(localDeps, t)) {
            if (!present.contains(row['id'])) await remove(t, 'id', row['id'] as String);
          }
        }
      }
    }
    final actual = await _localConflictRows(d, table, scope);
    for (final t in (table == 'bills' ? _billLinks.keys : [table])) {
      final expected = _rowsOf(cloud, t);
      final got = _rowsOf(actual, t);
      if (expected.length != got.length) _rejectConflict();
      for (var i = 0; i < expected.length; i++) {
        if (expected[i]['id'] != got[i]['id'] || expected[i]['version'] != got[i]['version']) _rejectConflict();
      }
    }
    final now = DateTime.now().toUtc().toIso8601String();
    Map<String, dynamic> archived(_Rows source) => Map<String, dynamic>.from(source)..remove('audit_history');
    await _db.customStatement(
      '''INSERT INTO audit_history(id,shop_id,device_id,entity_type,entity_id,
         action,before_data,after_data,reason,created_at,updated_at)
         VALUES (?,?,?,?,?,'resolve_cloud_record',?,?,?,?,?)''',
      [
        id,
        d.shopId,
        d.deviceId,
        table == 'bills' ? 'bill' : table,
        scope,
        jsonEncode({'rows': archived(local), 'dependencies': localDeps, 'rejected_operation': op}),
        jsonEncode({
          'rows': archived(cloud),
          'dependencies': deps,
          'held_sequences': (plan['held'] as List).map((g) => [g['first_sequence'], g['last_sequence']]).toList(),
        }),
        'Shopkeeper confirmed the cloud record and rejected local changes.',
        now,
        now,
      ],
    );
    for (final group in plan['held'] as List) {
      await _db.customStatement('DELETE FROM sync_deferred_groups WHERE shop_id=? AND first_sequence=?', [d.shopId, group['first_sequence']]);
    }
    await _db.customStatement("UPDATE sync_conflicts SET status='resolved',resolved_at=? WHERE shop_id=? AND operation_id=? AND status='pending'", [now, d.shopId, id]);
    await _db.customStatement("UPDATE sync_outbox SET status='synced',last_error='RESOLVED_CLOUD',next_retry_at=NULL WHERE shop_id=? AND id=? AND status='conflict'", [d.shopId, id]);
  }

  Future<Map<String, String>> _conflictDisplay(ActivationDetails d, Map<String, dynamic> plan) async {
    final input = _asMap(plan['input']);
    final table = input['table'] as String;
    final rows = await _localConflictRows(d, table, input['scope'] as String);
    final record = _first(rows, table);
    final out = <String, String>{'Record': record == null ? 'Mojood nahi' : 'Mojood hai'};
    String rs(Object? amount) => amount is int ? 'Rs. ${Money.format(amount)}' : '—';
    String val(Object? value) => value == null || value.toString().trim().isEmpty ? '—' : value.toString();
    int sum(String t, String field) => _rowsOf(rows, t).where((r) => r['status'] == 'confirmed').fold<int>(0, (total, r) => total + (r[field] as int));
    String state(Map<String, dynamic>? r) => r == null
        ? '—'
        : r['status'] == 'confirmed'
        ? 'Tasdeeq shuda'
        : r['status'] == 'cancelled'
        ? 'Cancel'
        : r['status'] == 'active' || r['is_active'] == 1
        ? 'Chalu'
        : 'Band';
    if (table == 'bills') {
      out['Bill number'] = val(record?['bill_number']);
      out['Bill ki tareekh'] = val(record?['business_date']);
      out['Customer'] = val(record?['customer_name']);
      out['Haalat'] = state(record);
      out['Maal ki raqam'] = rs(record?['subtotal'] ?? 0);
      out['Discount'] = rs(record?['discount'] ?? 0);
      out['Bill total'] = rs(record?['total'] ?? 0);
      final items = _rowsOf(rows, 'bill_items').toList()..sort((a, b) => (a['sort_order'] as int).compareTo(b['sort_order'] as int));
      out['Maal / quantity'] = items.isEmpty
          ? '—'
          : items.take(20).map((r) => '${r['product_name']} — ${(r['quantity_milli'] as int) / 1000} ${r['unit_name']} × ${rs(r['sale_rate'])} = ${rs(r['total_amount'])}').join('\n') +
                (items.length > 20 ? '\n+ ${items.length - 20} aur items' : '');
      out['Bill wasooli'] = rs(sum('bill_payments', 'amount'));
      out['Purani wasooli'] = rs(sum('customer_payments', 'amount'));
      out['Maal wapsi'] = rs(sum('returns', 'total'));
      final returnItems = _rowsOf(rows, 'return_items');
      out['Wapas quantity'] = returnItems.isEmpty
          ? '—'
          : returnItems
                    .take(20)
                    .map((r) {
                      final item = items.where((i) => i['id'] == r['bill_item_id']).firstOrNullSafe;
                      return '${item?['product_name'] ?? 'Maal'} — ${(r['quantity_milli'] as int) / 1000} = ${rs(r['amount'])}';
                    })
                    .join('\n') +
                (returnItems.length > 20 ? '\n+ ${returnItems.length - 20} aur items' : '');
      out['Refund'] = rs(sum('refunds', 'amount'));
      out['Commission'] = rs(sum('painter_commissions', 'amount'));
      out['Bill ka udhar'] = rs(
        record?['status'] == 'confirmed' && record?['customer_id'] != null
            ? (record!['total'] as int) -
                  sum('bill_payments', 'amount') -
                  sum('returns', 'credit_offset') +
                  _rowsOf(rows, 'refunds').where((r) => r['status'] == 'confirmed' && r['return_id'] == null).fold<int>(0, (n, r) => n + (r['amount'] as int))
            : 0,
      );
    } else if (table == 'product_variants') {
      final cat = await _catalogueLocal(d, rows);
      final dep = _asRows(cat['dependencies']);
      final product = _first(dep, 'products');
      out['Maal'] = val(product?['name']);
      out['Unit'] = val(_rowsOf(dep, 'product_units').where((r) => r['id'] == record?['unit_id']).firstOrNullSafe?['name']);
      out['Brand'] = val(_first(dep, 'product_brands')?['name']);
      out['Category'] = val(_first(dep, 'product_categories')?['name']);
      for (final key in ['size', 'color', 'grade']) {
        out[{'size': 'Size', 'color': 'Rang', 'grade': 'Grade'}[key]!] = val(record?[key]);
      }
      out['Rate'] = rs(record?['sale_rate']);
      out['Haalat'] = state(record);
    } else if (['customers', 'painters', 'workers'].contains(table)) {
      out['Naam'] = val(record?['name']);
      out['Phone'] = val(record?['phone']);
      out['Haalat'] = state(record);
    } else {
      if (table == 'expenses') out['Kharcha'] = val(record?['description']);
      out['Tareekh'] = val(record?['business_date']);
      out['Raqam'] = rs(record?['amount'] ?? 0);
      if (table != 'customer_previous_dues') {
        out['Payment tareeqa'] = record == null
            ? '—'
            : record['payment_method'] == 'online'
            ? 'Online'
            : 'Cash';
      }
      out['Haalat'] = state(record);
    }
    final names = _asMap(plan['names']);
    for (final entry in names.entries) {
      final parts = entry.key.split(':');
      final customer = parts.first == 'customers';
      final party = parts.last;
      final due = customer
          ? customerDueSql('?1', '?2')
          : """coalesce((SELECT sum(c.amount) FROM painter_commissions c JOIN bills b ON b.shop_id=c.shop_id AND b.id=c.bill_id
           WHERE c.shop_id=?1 AND c.painter_id=?2 AND c.status='confirmed' AND b.status='confirmed'),0)
           -coalesce((SELECT sum(amount) FROM painter_payments WHERE shop_id=?1 AND painter_id=?2 AND status='confirmed'),0)""";
      final value = await _db.customSelect('SELECT $due AS due', variables: [Variable(d.shopId), Variable(party)]).getSingle();
      final label = '${customer ? 'Khata baqi' : 'Commission baqi'}: ${entry.value}';
      out[label] = rs(value.read<int>('due'));
    }
    final dates = (plan['dates'] as List).cast<String>();
    if (dates.isNotEmpty && DateTime.parse(dates.last).difference(DateTime.parse(dates.first)).inDays <= 366) {
      final report = await LiteReportsRepository(_db, _setup).summary(dates.first, dates.last);
      final period = dates.first == dates.last ? dates.first : '${dates.first} se ${dates.last}';
      if (table == 'bills') {
        out['Net sale ($period)'] = rs(report.netSales);
        out['Kul wasooli ($period)'] = rs(report.received);
        out['Kul refund ($period)'] = rs(report.refunds);
        out['Kul commission ($period)'] = rs(report.commissionEarned);
      } else if (table == 'expenses') {
        out['Kul kharcha ($period)'] = rs(report.expenses);
      } else if (table == 'customer_payments') {
        out['Kul purani wasooli ($period)'] = rs(report.recovery);
      } else if (table == 'customer_previous_dues') {
        out['Kul purana udhar ($period)'] = rs(report.previousDueAdded);
      } else if (table == 'painter_payments') {
        out['Kul commission payment ($period)'] = rs(report.commissionPaid);
      }
    }
    return out;
  }

  Future<Map<String, dynamic>?> cloudConflictPreview(String operationId) async {
    final d = await _setup.details();
    final input = await _db.transaction(() => _conflictInput(d, operationId));
    if (input == null) return null;
    final remote = await _fetchConflict(d, input);
    try {
      await _db.transaction(() async {
        final plan = await _conflictPlan(d, input, remote);
        final before = await _conflictDisplay(d, plan);
        await _replaceConflict(d, plan);
        final after = await _conflictDisplay(d, plan);
        throw _PreviewReady({'plan': plan, 'before': before, 'after': after});
      });
    } on _PreviewReady catch (result) {
      return result.value;
    }
  }

  Future<void> acceptCloudConflict(Map<String, dynamic> preview) async {
    if (_inFlight != null) _rejectConflict();
    final future = _acceptCloudConflict(preview).then((_) => 0).whenComplete(() {
      _inFlight = null;
      onActivityChanged?.call(false);
    });
    _inFlight = future;
    onActivityChanged?.call(true);
    await future;
  }

  Future<void> _acceptCloudConflict(Map<String, dynamic> preview) async {
    final d = await _setup.details();
    final original = _asMap(preview['plan']);
    final input = _asMap(original['input']);
    final remote = await _fetchConflict(d, input);
    await _db.transaction(() async {
      final plan = await _conflictPlan(d, input, remote);
      if (!_same(plan, original) || !_same(await _conflictDisplay(d, plan), preview['before'])) _rejectConflict();
      await _replaceConflict(d, plan);
      if (!_same(await _conflictDisplay(d, plan), preview['after'])) _rejectConflict();
    });
    onDataChanged?.call();
  }
}
