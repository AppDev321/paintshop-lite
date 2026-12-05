import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../subscription/data/subscription_access_controller.dart';
import '../../subscription/domain/shop_license.dart';
import '../../subscription/data/subscription_access_provider.dart';
import 'activation_provider.dart';
import 'activation_storage.dart';

enum ShopSetupState { needsSetup, needsRestore, ready }

class ShopWorker {
  const ShopWorker(this.id, this.name, this.role);

  final String id;
  final String name;
  final String role;
}

final shopSetupProvider = Provider<ShopSetupService>((ref) {
  return ShopSetupService(
    ref.watch(databaseProvider),
    ref.watch(activationStorageProvider),
    ref.watch(subscriptionAccessProvider),
  );
});

class ShopSetupService {
  ShopSetupService(this._db, this._activation, this._access);

  final AppDatabase _db;
  final ActivationStorage _activation;
  final SubscriptionAccessController _access;

  Future<ActivationDetails> details() async {
    final details = await _activation.read();
    if (details == null) throw StateError('Activation required');
    return details;
  }

  Future<ShopSetupState> state(ActivationDetails details) async {
    final shop = await _db
        .customSelect(
          'SELECT id FROM shops WHERE id = ?',
          variables: [Variable<String>(details.shopId)],
        )
        .getSingleOrNull();
    if (shop == null) {
      final existing = await _db
          .customSelect('SELECT id FROM shops LIMIT 1')
          .getSingleOrNull();
      final access = await _access.check(
        shopId: details.shopId,
        deviceId: details.deviceId,
      );
      return existing != null ||
              details.welcomeConfirmed ||
              details.deviceCode != 'PC01' ||
              access.license?.connectivityMode == ConnectivityMode.onlineOffline
          ? ShopSetupState.needsRestore
          : ShopSetupState.needsSetup;
    }
    final device = await _db
        .customSelect(
          '''SELECT s.device_id FROM local_device_state s
         JOIN shop_devices d ON d.id = s.device_id
         WHERE d.id = ? AND d.shop_id = ? AND d.auth_user_id = ?
           AND d.status = 'active' ''',
          variables: [
            Variable<String>(details.deviceId),
            Variable<String>(details.shopId),
            Variable<String>(details.authUserId),
          ],
        )
        .getSingleOrNull();
    if (device == null) return ShopSetupState.needsRestore;
    final owner = await _db
        .customSelect(
          "SELECT 1 FROM workers WHERE shop_id=? AND role='owner' AND status='active' LIMIT 1",
          variables: [Variable(details.shopId)],
        )
        .getSingleOrNull();
    return owner == null ? ShopSetupState.needsRestore : ShopSetupState.ready;
  }

  Future<void> confirmWelcome() async {
    final profile = await details();
    if (!profile.hasProfile) throw StateError('Shop profile required');
    final access = await _access.check(
      shopId: profile.shopId,
      deviceId: profile.deviceId,
    );
    if (!access.canWrite) throw StateError('License required');
    if (await state(profile) == ShopSetupState.needsSetup) {
      await complete(
        ownerName: profile.ownerName!,
        phone: profile.phone!,
        address: profile.address ?? '',
      );
    }
    await _activation.save(
      ActivationDetails.fromJson({
        ...profile.toJson(),
        'welcome_confirmed': true,
      }),
    );
  }

  /// Explicit recovery choice only; never delete or overwrite existing data.
  Future<void> startWithoutBackup() async {
    final profile = await details();
    if (!profile.welcomeConfirmed || !profile.hasProfile) {
      throw StateError('Shop profile required');
    }
    await complete(
      ownerName: profile.ownerName!,
      phone: profile.phone!,
      address: profile.address ?? '',
      skipOfflineRestore: true,
    );
  }

  Future<void> complete({
    required String ownerName,
    required String phone,
    required String address,
    bool skipOfflineRestore = false,
  }) async {
    final details = await this.details();
    final access = await _access.check(
      shopId: details.shopId,
      deviceId: details.deviceId,
    );
    final license = access.license;
    if (!access.canWrite || license == null) {
      throw StateError('License required');
    }
    ownerName = ownerName.trim();
    phone = phone.trim();
    address = address.trim();
    if (ownerName.isEmpty ||
        ownerName.length > 120 ||
        !RegExp(r'^(?:03[0-9]{9}|\+923[0-9]{9})$').hasMatch(phone) ||
        address.length > 300) {
      throw const FormatException('Invalid shop details');
    }
    if (!Platform.isAndroid && !Platform.isWindows) {
      throw StateError('Unsupported platform');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    await _db.transaction(() async {
      final setup = await state(details);
      if (skipOfflineRestore) {
        final current = await _access.check(
          shopId: details.shopId,
          deviceId: details.deviceId,
        );
        if (setup != ShopSetupState.needsRestore ||
            !details.welcomeConfirmed ||
            !current.canWrite ||
            current.license?.connectivityMode != ConnectivityMode.offlineOnly ||
            license.connectivityMode != ConnectivityMode.offlineOnly) {
          throw StateError('Fresh offline recovery not allowed');
        }
        // All active SQLite tables must be empty, including the deferred
        // sync table (which is not part of Drift's generated schema).
        for (final table in [
          ..._db.allTables.map((table) => table.actualTableName),
          'sync_deferred_groups',
        ]) {
          final row = await _db.customSelect(
            'SELECT 1 AS present FROM "$table" LIMIT 1',
          ).getSingleOrNull();
          if (row != null) {
            throw StateError('Existing local records must be preserved');
          }
        }
      } else if (setup != ShopSetupState.needsSetup) {
        throw StateError('Setup already completed or restore required');
      }
      await _db.customStatement(
        '''INSERT INTO shops
        (id, name, owner_name, phone, address, connectivity_mode, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)''',
        [
          details.shopId,
          details.shopName,
          ownerName,
          phone,
          address.isEmpty ? null : address,
          license.connectivityMode.name == 'offlineOnly'
              ? 'offline_only'
              : 'online_offline',
          now,
          now,
        ],
      );
      await _db.customStatement(
        '''INSERT INTO shop_devices
        (id, shop_id, auth_user_id, device_name, device_code, installation_id,
         platform, activated_at, license_revision) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)''',
        [
          details.deviceId,
          details.shopId,
          details.authUserId,
          details.deviceCode,
          details.deviceCode,
          license.installationId,
          Platform.isAndroid ? 'android' : 'windows',
          license.issuedAt.toIso8601String(),
          license.revision,
        ],
      );
      await _db.customStatement(
        'INSERT INTO shop_settings (shop_id, updated_at) VALUES (?, ?)',
        [details.shopId, now],
      );
      final ownerId = details.shopId;
      await _db.customStatement(
        '''INSERT INTO workers
        (id, shop_id, name, phone, role, created_at, updated_at)
        VALUES (?, ?, ?, ?, 'owner', ?, ?)''',
        [ownerId, details.shopId, ownerName, phone, now, now],
      );
      await _db.customStatement(
        'INSERT INTO local_device_state (device_id, last_selected_worker_id) VALUES (?, ?)',
        [details.deviceId, ownerId],
      );
    });
  }

  Future<List<ShopWorker>> activeWorkers(ActivationDetails details) async {
    final rows = await _db
        .customSelect(
          '''SELECT id, name, role FROM workers
      WHERE shop_id = ? AND status = 'active' ORDER BY role = 'owner' DESC, name COLLATE NOCASE''',
          variables: [Variable<String>(details.shopId)],
        )
        .get();
    return rows
        .map(
          (row) => ShopWorker(
            row.read<String>('id'),
            row.read<String>('name'),
            row.read<String>('role'),
          ),
        )
        .toList();
  }

  Future<List<ShopWorker>> loadWorkers() async =>
      activeWorkers(await details());

  Future<ShopWorker?> selectedWorker() async {
    final d = await details();
    final row = await _db
        .customSelect(
          '''SELECT w.id,w.name,w.role FROM local_device_state s
         JOIN shop_devices d ON d.id=s.device_id
         JOIN workers w ON w.shop_id=d.shop_id AND w.id=s.last_selected_worker_id
         WHERE d.id=? AND d.shop_id=? AND d.auth_user_id=?
           AND d.status='active' AND w.status='active' ''',
          variables: [
            Variable(d.deviceId),
            Variable(d.shopId),
            Variable(d.authUserId),
          ],
        )
        .getSingleOrNull();
    return row == null
        ? null
        : ShopWorker(
            row.read<String>('id'),
            row.read<String>('name'),
            row.read<String>('role'),
          );
  }

  Future<void> selectWorker(String workerId) async {
    final details = await this.details();
    final access = await _access.check(
      shopId: details.shopId,
      deviceId: details.deviceId,
    );
    if (!access.canWrite && access.status != LicenseStatus.expired) {
      throw StateError('License required');
    }
    await _db.transaction(() async {
      final status = await state(details);
      if (status != ShopSetupState.ready) {
        throw StateError('Setup required');
      }
      final worker = await _db
          .customSelect(
            "SELECT 1 FROM workers WHERE shop_id=? AND id=? AND status='active'",
            variables: [Variable(details.shopId), Variable(workerId)],
          )
          .getSingleOrNull();
      if (worker == null) throw StateError('Invalid worker');
      await _db.customStatement(
        'UPDATE local_device_state SET last_selected_worker_id = ? WHERE device_id = ?',
        [workerId, details.deviceId],
      );
    });
  }
}
