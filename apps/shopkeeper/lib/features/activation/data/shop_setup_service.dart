import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../subscription/data/subscription_access_controller.dart';
import '../../subscription/domain/shop_license.dart';
import '../../subscription/data/subscription_access_provider.dart';
import 'activation_provider.dart';
import 'activation_storage.dart';

enum ShopSetupState { needsSetup, needsRestore, needsWorker, ready }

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
      // A replacement or additional device must not create another owner.
      final existing = await _db
          .customSelect('SELECT id FROM shops LIMIT 1')
          .getSingleOrNull();
      return existing != null || details.deviceCode != 'PC01'
          ? ShopSetupState.needsRestore
          : ShopSetupState.needsSetup;
    }
    final device = await _db
        .customSelect(
          '''SELECT s.last_selected_worker_id FROM local_device_state s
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
    final workers = await activeWorkers(details);
    if (!workers.any((worker) => worker.role == 'owner')) {
      return ShopSetupState.needsRestore;
    }
    final selected = device.readNullable<String>('last_selected_worker_id');
    return workers.any((worker) => worker.id == selected)
        ? ShopSetupState.ready
        : ShopSetupState.needsWorker;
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

  Future<void> complete({
    required String ownerName,
    required String phone,
    required String address,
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
      if (await state(details) != ShopSetupState.needsSetup) {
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
      final ownerId = const Uuid().v4();
      await _db.customStatement(
        '''INSERT INTO workers
        (id, shop_id, name, phone, role, created_at, updated_at)
        VALUES (?, ?, ?, ?, 'owner', ?, ?)''',
        [ownerId, details.shopId, ownerName, phone, now, now],
      );
      await _db.customStatement(
        '''INSERT INTO accounts
           (id,shop_id,name,account_type,account_category,worker_id,
            created_at,updated_at) VALUES (?,?,?,'asset','cash',?,?,?)''',
        [
          const Uuid().v4(),
          details.shopId,
          '$ownerName Cash',
          ownerId,
          now,
          now,
        ],
      );
      await _db.customStatement(
        '''INSERT INTO accounts
           (id,shop_id,name,account_type,account_category,created_at,updated_at)
           VALUES (?,?,'Shop Drawer','asset','personal',?,?)''',
        [const Uuid().v4(), details.shopId, now, now],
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
      if (status != ShopSetupState.ready &&
          status != ShopSetupState.needsWorker) {
        throw StateError('Setup required');
      }
      final workers = await activeWorkers(details);
      if (!workers.any((worker) => worker.id == workerId)) {
        throw StateError('Invalid worker');
      }
      await _db.customStatement(
        'UPDATE local_device_state SET last_selected_worker_id = ? WHERE device_id = ?',
        [workerId, details.deviceId],
      );
    });
  }
}
