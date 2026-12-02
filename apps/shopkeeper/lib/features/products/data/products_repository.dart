import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/database_provider.dart';
import '../../../core/database/operation_recorder.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/product_item.dart';

final productsRepositoryProvider = Provider<ProductsRepository>((ref) {
  return ProductsRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
    ref.watch(licenseWriteGuardProvider),
  );
});

class ProductsRepository {
  ProductsRepository(this._db, this._setup, this._guard)
    : _recorder = OperationRecorder(_db);

  final AppDatabase _db;
  final ShopSetupService _setup;
  final LicenseWriteGuard _guard;
  final OperationRecorder _recorder;
  static const _uuid = Uuid();

  Future<List<QueryRow>> _query(String sql, List<Object?> args) => _db
      .customSelect(
        sql,
        variables: args
            .map(
              (value) => value is int
                  ? Variable<int>(value)
                  : Variable<String>(value as String?),
            )
            .toList(),
      )
      .get();

  Future<String> _actor(ActivationDetails d) async {
    final rows = await _query(
      '''SELECT w.id FROM local_device_state s
         JOIN shop_devices d ON d.id = s.device_id
         JOIN workers w ON w.shop_id = d.shop_id
           AND w.id = s.last_selected_worker_id
         WHERE d.id = ? AND d.shop_id = ? AND d.auth_user_id = ?
           AND d.status = 'active' AND w.status = 'active' ''',
      [d.deviceId, d.shopId, d.authUserId],
    );
    if (rows.length != 1) {
      throw StateError('Worker dobara select karein.');
    }
    return rows.single.read<String>('id');
  }

  Future<List<ProductItem>> search(
    String search, {
    int offset = 0,
    bool activeOnly = false,
  }) async {
    final d = await _setup.details();
    await _actor(d);
    final words = search
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(8)
        .toList();
    final conditions = words
        .map(
          (_) =>
              "instr(lower(p.name || ' ' || u.name || ' ' || "
              "coalesce(b.name,'') || ' ' || coalesce(c.name,'') || ' ' || "
              "coalesce(v.size,'') || ' ' || coalesce(v.color,'') || ' ' || "
              "coalesce(v.grade,'')), ?) > 0",
        )
        .join(' AND ');
    final rows = await _query(
      '''SELECT v.id, p.name, u.name AS unit, v.sale_rate,
         v.is_active AND p.is_active AS active,
         b.name AS brand, c.name AS category, v.size, v.color, v.grade
         FROM product_variants v
         JOIN products p ON p.shop_id = v.shop_id AND p.id = v.product_id
         JOIN product_units u ON u.shop_id = v.shop_id AND u.id = v.unit_id
         LEFT JOIN product_brands b ON b.shop_id = p.shop_id AND b.id = p.brand_id
         LEFT JOIN product_categories c ON c.shop_id = p.shop_id AND c.id = p.category_id
         WHERE v.shop_id = ?
         ${activeOnly ? 'AND v.is_active = 1 AND p.is_active = 1' : ''}
         ${conditions.isEmpty ? '' : 'AND $conditions'}
         ORDER BY active DESC, p.name COLLATE NOCASE, v.id
         LIMIT 40 OFFSET ?''',
      [d.shopId, ...words, offset],
    );
    return rows
        .map(
          (row) => ProductItem(
            id: row.read<String>('id'),
            name: row.read<String>('name'),
            unit: row.read<String>('unit'),
            rate: row.readNullable<int>('sale_rate'),
            active: row.read<int>('active') == 1,
            brand: row.readNullable<String>('brand') ?? '',
            category: row.readNullable<String>('category') ?? '',
            size: row.readNullable<String>('size') ?? '',
            color: row.readNullable<String>('color') ?? '',
            grade: row.readNullable<String>('grade') ?? '',
          ),
        )
        .toList();
  }

  // Table names are internal constants, never user input.
  Future<String?> _lookup(
    String table,
    String shop,
    String name,
    String now,
  ) async {
    name = name.trim();
    if (name.isEmpty) {
      return null;
    }
    final rows = await _query(
      'SELECT id FROM $table WHERE shop_id = ? AND lower(trim(name)) = lower(?)',
      [shop, name],
    );
    if (rows.isNotEmpty) {
      return rows.single.read<String>('id');
    }
    final id = _uuid.v4();
    await _db.customStatement(
      'INSERT INTO $table (id,shop_id,name,created_at,updated_at) VALUES (?,?,?,?,?)',
      [id, shop, name, now, now],
    );
    return id;
  }

  Future<void> save(ProductInput input, {String? id}) async {
    final name = input.name.trim();
    final unit = input.unit.trim();
    if (name.isEmpty ||
        unit.isEmpty ||
        [
          name,
          unit,
          input.brand,
          input.category,
          input.size,
          input.color,
          input.grade,
        ].any((value) => value.trim().length > 120) ||
        (input.rate != null &&
            (input.rate! <= 0 || input.rate! > 99999999999))) {
      throw const FormatException('Maal ki maloomat sahi likhein.');
    }
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    await _db.transaction(() async {
      final actor = await _actor(d);
      final now = DateTime.now().toUtc().toIso8601String();
      QueryRow? previous;
      if (id != null) {
        final rows = await _query(
          '''SELECT v.*, p.name, p.brand_id, p.category_id
             FROM product_variants v JOIN products p
             ON p.shop_id = v.shop_id AND p.id = v.product_id
             WHERE v.shop_id = ? AND v.id = ?''',
          [d.shopId, id],
        );
        if (rows.length != 1) {
          throw StateError('Maal dobara load karein.');
        }
        previous = rows.single;
      }
      final unitId = (await _lookup('product_units', d.shopId, unit, now))!;
      final brandId = await _lookup(
        'product_brands',
        d.shopId,
        input.brand,
        now,
      );
      final categoryId = await _lookup(
        'product_categories',
        d.shopId,
        input.category,
        now,
      );
      final parents = await _query(
        '''SELECT id FROM products WHERE shop_id = ?
           AND lower(trim(name)) = lower(?)
           AND brand_id IS ? AND category_id IS ?''',
        [d.shopId, name, brandId, categoryId],
      );
      final productId = parents.isEmpty
          ? _uuid.v4()
          : parents.single.read<String>('id');
      if (parents.isEmpty) {
        await _db.customStatement(
          '''INSERT INTO products
             (id,shop_id,name,brand_id,category_id,created_at,updated_at)
             VALUES (?,?,?,?,?,?,?)''',
          [productId, d.shopId, name, brandId, categoryId, now, now],
        );
      }
      final variantId = id ?? _uuid.v4();
      final size = input.size.trim();
      final color = input.color.trim();
      final grade = input.grade.trim();
      final packing = previous?.readNullable<int>('packing_value_milli');
      final packingUnit = previous?.readNullable<String>('packing_unit_id');
      final duplicate = await _query(
        '''SELECT id FROM product_variants WHERE shop_id = ?
           AND product_id = ? AND unit_id = ? AND id <> ?
           AND lower(trim(coalesce(size,''))) = lower(?)
           AND lower(trim(coalesce(color,''))) = lower(?)
           AND lower(trim(coalesce(grade,''))) = lower(?)
           AND packing_value_milli IS ? AND packing_unit_id IS ?''',
        [
          d.shopId,
          productId,
          unitId,
          variantId,
          size,
          color,
          grade,
          packing,
          packingUnit,
        ],
      );
      if (duplicate.isNotEmpty) {
        throw StateError('Yeh maal pehle se mojood hai.');
      }
      final active = input.active ? 1 : 0;
      if (previous == null) {
        await _db.customStatement(
          '''INSERT INTO product_variants
             (id,shop_id,product_id,unit_id,size,color,grade,sale_rate,
              is_active,created_at,updated_at)
             VALUES (?,?,?,?,?,?,?,?,?,?,?)''',
          [
            variantId,
            d.shopId,
            productId,
            unitId,
            size,
            color,
            grade,
            input.rate,
            active,
            now,
            now,
          ],
        );
      } else {
        await _db.customStatement(
          '''UPDATE product_variants SET product_id = ?, unit_id = ?,
             size = ?, color = ?, grade = ?, sale_rate = ?, is_active = ?,
             updated_at = ?, version = version + 1 WHERE shop_id = ? AND id = ?''',
          [
            productId,
            unitId,
            size,
            color,
            grade,
            input.rate,
            active,
            now,
            d.shopId,
            variantId,
          ],
        );
      }
      await _recorder.record(
        d,
        actor,
        now,
        _uuid.v4(),
        previous == null ? 'create_product' : 'edit_product',
        variantId,
        {
          'id': variantId,
          'product_id': productId,
          'name': name,
          'unit_id': unitId,
          'unit': unit,
          'brand_id': brandId,
          'brand': input.brand.trim(),
          'category_id': categoryId,
          'category': input.category.trim(),
          'size': size,
          'color': color,
          'grade': grade,
          'sale_rate': input.rate,
          'is_active': input.active,
          'version': (previous?.read<int>('version') ?? 0) + 1,
        },
        before: previous == null
            ? null
            : {
                'product_id': previous.read<String>('product_id'),
                'unit_id': previous.read<String>('unit_id'),
                'sale_rate': previous.readNullable<int>('sale_rate'),
                'size': previous.readNullable<String>('size'),
                'color': previous.readNullable<String>('color'),
                'grade': previous.readNullable<String>('grade'),
                'is_active': previous.read<int>('is_active') == 1,
                'version': previous.read<int>('version'),
              },
      );
    });
  }
}
