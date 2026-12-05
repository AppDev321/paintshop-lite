import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/data/subscription_access_controller.dart';
import '../../subscription/data/subscription_access_provider.dart';
import '../../subscription/domain/shop_license.dart';

final localBackupProvider = Provider<LocalBackupService>((ref) => LocalBackupService(
  ref.watch(databaseProvider),
  ref.watch(shopSetupProvider),
  ref.watch(subscriptionAccessProvider),
));

class BackupFailure implements Exception {
  const BackupFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class LocalBackupService {
  LocalBackupService(this._db, this._setup, this._access);
  final AppDatabase _db;
  final ShopSetupService _setup;
  final SubscriptionAccessController _access;
  static const _channel = MethodChannel('paintshop_lite/backup');
  static const _format = 'paintshop-lite-backup';
  static const _maxBytes = 64 * 1024 * 1024;
  static const _maxLine = 1024 * 1024;
  static const _batchSize = 50;
  static const _types = XTypeGroup(label: 'Paint Shop backup', extensions: ['psbackup'], mimeTypes: ['application/octet-stream']);
  static const _tables = [
    'shops', 'shop_devices', 'shop_settings', 'workers',
    'product_categories', 'product_brands', 'product_units', 'products',
    'product_variants', 'customers', 'painters', 'bills', 'bill_items',
    'bill_payments', 'customer_previous_dues', 'customer_payments',
    'painter_commissions', 'painter_payments', 'expenses', 'returns',
    'return_items', 'refunds', 'audit_history', 'sync_outbox', 'sync_conflicts',
  ];
  bool _busy = false;

  Future<(ActivationDetails, ShopLicense)> _identity({required bool restore}) async {
    final d = await _setup.details();
    final access = await _access.check(shopId: d.shopId, deviceId: d.deviceId);
    final license = access.license;
    if (license == null || license.connectivityMode != ConnectivityMode.offlineOnly) {
      throw const BackupFailure('Local backup aur restore sirf offline-only shop ke liye hai. Online shop ka cloud restore use karein.');
    }
    if (restore ? !access.canWrite :
        (!access.canWrite && access.status != LicenseStatus.expired)) {
      throw const BackupFailure('Device ka durust license zaroori hai.');
    }
    return (d, license);
  }

  Future<int> _count(String table, [String? where, List<Variable> variables = const []]) async {
    final row = await _db.customSelect(
      'SELECT count(*) AS n FROM "$table"${where == null ? '' : ' WHERE $where'}',
      variables: variables,
    ).getSingle();
    return row.read<int>('n');
  }

  String _shopFilter(String table) => table == 'shops' ? 'id = ?' : 'shop_id = ?';

  Future<List<String>> _columns(String table) async {
    final rows = await _db.customSelect('PRAGMA table_info("$table")').get();
    return rows.map((r) => r.read<String>('name')).toList();
  }

  Future<void> _checkNoPending() async {
    if (await _count('sync_outbox', "status <> 'synced'") != 0 ||
        await _count('sync_conflicts', "status <> 'resolved'") != 0 ||
        await _count('sync_deferred_groups') != 0) {
      throw const BackupFailure('Cloud sync ke kuch records baqi hain. Pehle admin se masail hal karwayein.');
    }
  }

  Future<bool> exportBackup() async {
    if (_busy) return false;
    _busy = true;
    Directory? directory;
    try {
      final (d, _) = await _identity(restore: false);
      if (await _setup.state(d) != ShopSetupState.ready) {
        throw const BackupFailure('Shop ka local data tayyar nahi hai.');
      }
      final temp = await Directory.systemTemp.createTemp('paintshop_backup_');
      directory = temp;
      final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
      final name = 'PaintShop-$stamp.psbackup';
      final file = File('${temp.path}${Platform.pathSeparator}$name');
      final output = await file.open(mode: FileMode.write);
      try {
        await _db.transaction(() async {
          await _checkNoPending();
          if (await _count('shops') != 1 ||
              await _count('shops', "id = ? AND connectivity_mode = 'offline_only'", [Variable(d.shopId)]) != 1) {
            throw const BackupFailure('Shop ka local mode verify nahi hua.');
          }
          final seq = await _db.customSelect(
            'SELECT next_bill_sequence FROM local_device_state WHERE device_id=?',
            variables: [Variable(d.deviceId)],
          ).getSingle();
          final hash = Sha256().newHashSink();
          var bytesWritten = 0;
          Future<void> line(Map<String, dynamic> data, {bool checksum = true}) async {
            final bytes = utf8.encode('${jsonEncode(data)}\n');
            bytesWritten += bytes.length;
            if (bytes.length > _maxLine || bytesWritten > _maxBytes) {
              throw const BackupFailure('Backup file supported size se bari hai.');
            }
            if (checksum) hash.add(bytes);
            await output.writeFrom(bytes);
          }

          await line({
            'format': _format, 'version': 1, 'shop_id': d.shopId,
            'device_id': d.deviceId, 'device_code': d.deviceCode,
            'created_at': DateTime.now().toUtc().toIso8601String(),
            'next_bill_sequence': seq.read<int>('next_bill_sequence'),
          });
          for (final table in _tables) {
            final filter = _shopFilter(table);
            final count = await _count(table, filter, [Variable(d.shopId)]);
            if (count != await _count(table)) {
              throw const BackupFailure('Backup mein doosri shop ke records hain.');
            }
            await line({'table': table, 'count': count});
            var last = 0;
            var written = 0;
            while (written < count) {
              final rows = await _db.customSelect(
                'SELECT rowid AS backup_rowid,* FROM "$table" WHERE $filter AND rowid>? ORDER BY rowid LIMIT $_batchSize',
                variables: [Variable(d.shopId), Variable(last)],
              ).get();
              if (rows.isEmpty) throw const BackupFailure('Backup mukammal nahi hua.');
              for (final row in rows) {
                final data = Map<String, dynamic>.from(row.data);
                last = data.remove('backup_rowid') as int;
                if (table == 'shop_devices') {
                  data['auth_user_id'] = null;
                  data['installation_id'] = null;
                }
                await line(data);
                written++;
              }
            }
          }
          hash.close();
          await line({'sha256': base64Encode((await hash.hash()).bytes)}, checksum: false);
        });
        await output.flush();
      } finally {
        await output.close();
      }

      if (Platform.isAndroid) {
        return await _channel.invokeMethod<bool>('save', {'path': file.path, 'name': name}) ?? false;
      }
      final location = await getSaveLocation(suggestedName: name, acceptedTypeGroups: [_types]);
      if (location == null) return false;
      await file.copy(location.path);
      return true;
    } finally {
      try { if (directory != null) await directory.delete(recursive: true); } catch (_) {}
      _busy = false;
    }
  }

  Future<bool> restoreBackup() async {
    if (_busy) return false;
    _busy = true;
    StreamIterator<String>? iterator;
    try {
      final (d, _) = await _identity(restore: true);
      final file = await openFile(acceptedTypeGroups: [_types]);
      if (file == null) return false;
      final size = await file.length();
      if (size <= 0 || size > _maxBytes) {
        throw const BackupFailure('Backup file ka size durust nahi hai.');
      }
      final input = StreamIterator(_lines(file));
      iterator = input;
      final hash = Sha256().newHashSink();
      Future<Map<String, dynamic>> next({bool checksum = true}) async {
        if (!await input.moveNext()) throw const BackupFailure('Backup file adhoori hai.');
        final raw = input.current;
        if (checksum) hash.add(utf8.encode('$raw\n'));
        final value = jsonDecode(raw);
        if (value is! Map<String, dynamic>) throw const BackupFailure('Backup file ka format durust nahi hai.');
        return value;
      }
      final header = await next();
      if (header['format'] != _format || header['version'] != 1 ||
          header['shop_id'] != d.shopId || header['device_id'] is! String ||
          header['device_code'] is! String ||
          header['next_bill_sequence'] is! int ||
          (header['next_bill_sequence'] as int) < 1) {
        throw const BackupFailure('Yeh backup is shop ka nahi hai ya iska format supported nahi hai.');
      }
      await _db.transaction(() async {
        final (current, license) = await _identity(restore: true);
        if (current.shopId != d.shopId || current.deviceId != d.deviceId ||
            current.authUserId != d.authUserId || current.deviceCode != d.deviceCode) {
          throw const BackupFailure('Device ki activation change ho gayi hai.');
        }
        await _ensureEmpty(d);
        await _db.customStatement('PRAGMA defer_foreign_keys=ON');
        for (final table in ['local_device_state','shop_devices','shop_settings','workers','shops']) {
          await _db.customStatement('DELETE FROM "$table"');
        }

        for (final table in _tables) {
          final section = await next();
          final count = section['count'];
          if (section['table'] != table || count is! int || count < 0 || count > 1000000 ||
              (table == 'shops' && count != 1)) {
            throw const BackupFailure('Backup file ke records durust nahi hain.');
          }
          final columns = await _columns(table);
          final keys = columns.toSet();
          final sql = 'INSERT INTO "$table" (${columns.map((c) => '"$c"').join(',')}) VALUES (${List.filled(columns.length, '?').join(',')})';
          for (var offset = 0; offset < count;) {
            final batch = <List<Object?>>[];
            for (var i = 0; i < _batchSize && offset < count; i++, offset++) {
              final row = await next();
              if (row.length != keys.length || !row.keys.every(keys.contains) ||
                  row[table == 'shops' ? 'id' : 'shop_id'] != d.shopId ||
                  row.values.any((v) => v != null && v is! String && v is! int)) {
                throw const BackupFailure('Backup mein ghalat ya doosri shop ka record hai.');
              }
              if (table == 'shops' && row['connectivity_mode'] != 'offline_only') {
                throw const BackupFailure('Online shop ka local restore supported nahi hai.');
              }
              if (table == 'shop_devices') {
                row['auth_user_id'] = null;
                row['installation_id'] = null;
                if (row['id'] != d.deviceId) {
                  row['status'] = 'revoked';
                  row['revoked_at'] ??= DateTime.now().toUtc().toIso8601String();
                }
              }
              batch.add(columns.map((c) => row[c]).toList());
            }
            await _db.batch((b) {
              for (final args in batch) { b.customStatement(sql, args); }
            });
          }
        }
        hash.close();
        final footer = await next(checksum: false);
        if (footer['sha256'] != base64Encode((await hash.hash()).bytes) ||
            await input.moveNext()) {
          throw const BackupFailure('Backup file damage ho gayi hai ya mukammal nahi hai.');
        }
        await _checkNoPending();
        final owner = await _db.customSelect(
          "SELECT id FROM workers WHERE shop_id=? AND role='owner' AND status='active'",
          variables: [Variable(d.shopId)],
        ).getSingleOrNull();
        if (owner == null) throw const BackupFailure('Shop ka owner record backup mein nahi hai.');
        final collision = await _count('shop_devices', 'shop_id=? AND device_code=? AND id<>?',
          [Variable(d.shopId), Variable(d.deviceCode), Variable(d.deviceId)]);
        if (collision != 0) throw const BackupFailure('Device code backup se match nahi karta. Admin se rabta karein.');
        final now = DateTime.now().toUtc().toIso8601String();
        await _db.customStatement(
          "UPDATE shops SET connectivity_mode='offline_only',status='active',max_devices=1 WHERE id=?",
          [d.shopId],
        );
        await _db.customStatement(
          '''INSERT INTO shop_devices
            (id,shop_id,auth_user_id,installation_id,device_name,device_code,platform,status,activated_at,license_revision)
            VALUES (?,?,?,?,?,?,?,'active',?,?)
            ON CONFLICT(id) DO UPDATE SET auth_user_id=excluded.auth_user_id,
              installation_id=excluded.installation_id,device_code=excluded.device_code,
              platform=excluded.platform,status='active',revoked_at=NULL,license_revision=excluded.license_revision''',
          [d.deviceId,d.shopId,d.authUserId,license.installationId,d.deviceCode,d.deviceCode,
           Platform.isAndroid ? 'android' : 'windows',license.issuedAt.toIso8601String(),license.revision],
        );
        await _db.customStatement(
          'INSERT INTO shop_settings(shop_id,updated_at) VALUES (?,?) ON CONFLICT(shop_id) DO NOTHING',
          [d.shopId, now],
        );
        final sequence = await _db.customSelect(
          "SELECT coalesce(max(CAST(substr(bill_number,length(?)+2) AS INTEGER)),0)+1 AS n FROM bills WHERE shop_id=? AND device_id=? AND bill_number IS NOT NULL",
          variables: [Variable(d.deviceCode), Variable(d.shopId), Variable(d.deviceId)],
        ).getSingle();
        final nextSequence = sequence.read<int>('n');
        final previousSequence = header['device_id'] == d.deviceId && header['device_code'] == d.deviceCode
            ? header['next_bill_sequence'] as int : 1;
        await _db.customStatement(
          'INSERT INTO local_device_state(device_id,next_bill_sequence,last_selected_worker_id) VALUES (?,?,?)',
          [d.deviceId, nextSequence > previousSequence ? nextSequence : previousSequence, owner.read<String>('id')],
        );
        await _identity(restore: true);
        if ((await _db.customSelect('PRAGMA foreign_key_check').get()).isNotEmpty ||
            await _setup.state(d) != ShopSetupState.ready) {
          throw const BackupFailure('Backup records verify nahi ho sake. Purana data change nahi hua.');
        }
      });
      return true;
    } finally {
      try { await iterator?.cancel(); } finally { _busy = false; }
    }
  }

  Future<void> _ensureEmpty(ActivationDetails d) async {
    if (await _count('shops', 'id<>?', [Variable(d.shopId)]) != 0 ||
        await _count('shops', "connectivity_mode<>'offline_only'") != 0) {
      throw const BackupFailure('Mojooda shop backup se match nahi karti.');
    }
    for (final table in [..._tables.skip(4), 'shop_subscriptions', 'sync_state', 'sync_deferred_groups']) {
      if (await _count(table) != 0) {
        throw const BackupFailure('Is device par pehle se records hain. Unhein overwrite nahi kar sakte.');
      }
    }
    if (await _count('workers', "role<>'owner'") != 0) {
      throw const BackupFailure('Is device par pehle se workers hain. Unhein overwrite nahi kar sakte.');
    }
  }

  static Stream<String> _lines(XFile file) async* {
    final buffer = BytesBuilder(copy: true);
    var total = 0;
    await for (final chunk in file.openRead()) {
      total += chunk.length;
      if (total > _maxBytes) throw const BackupFailure('Backup file bohat bari hai.');
      var start = 0;
      while (start < chunk.length) {
        final end = chunk.indexOf(10, start);
        final stop = end < 0 ? chunk.length : end;
        if (buffer.length + stop - start >= _maxLine) throw const BackupFailure('Backup record bohat bara hai.');
        buffer.add(chunk.sublist(start, stop));
        if (end < 0) break;
        yield utf8.decode(buffer.takeBytes());
        start = end + 1;
      }
    }
    if (buffer.isNotEmpty) throw const BackupFailure('Backup file adhoori hai.');
  }
}
