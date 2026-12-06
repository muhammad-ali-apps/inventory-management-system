import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../models/cart_item_model.dart';
import '../models/compatibility_models.dart';
import '../models/purchase_model.dart';
import '../utils/inventory_exceptions.dart';
import 'database_helper.dart';
import 'settings_repository.dart';

/// Repository managing Accessory Categories, Product Brands, Compatibility
/// Device Brands & Models, Product-to-Model Mappings, and Sellable Product Variants.
class CompatibilityRepository {
  static const String _keyManagedBrands = 'managed_product_brands';

  final DatabaseHelper _dbHelper = DatabaseHelper();
  final SettingsRepository _settingsRepo = SettingsRepository();

  // ---------------------------------------------------------------------------
  // Accessory Categories
  // ---------------------------------------------------------------------------

  Future<List<AccessoryCategory>> getCategories() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'accessory_categories',
      orderBy: 'group_type ASC, name ASC',
    );
    return rows.map(AccessoryCategory.fromMap).toList();
  }

  /// Adds a new accessory category. Returns the inserted row id (> 0),
  /// -1 if a category with the same name already exists (case-insensitive),
  /// or 0 if the name is empty.
  Future<int> addCategory(String name, String groupType) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 0;
    final db = await _dbHelper.database;
    final existing = await db.query(
      'accessory_categories',
      where: 'LOWER(TRIM(name)) = LOWER(?)',
      whereArgs: [trimmed],
      limit: 1,
    );
    if (existing.isNotEmpty) return -1;

    return await db.insert(
      'accessory_categories',
      {
        'name': trimmed,
        'group_type': groupType,
        'is_default': 0,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  Future<int> deleteCategory(int id) async {
    final db = await _dbHelper.database;
    return await db.delete(
      'accessory_categories',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Returns a map of lowercase trimmed category names to their live product counts.
  Future<Map<String, int>> getCategoryProductCounts() async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery('''
      SELECT LOWER(TRIM(category)) AS cat_key, COUNT(*) AS cnt
      FROM products
      WHERE category IS NOT NULL AND TRIM(category) != ''
      GROUP BY LOWER(TRIM(category))
    ''');
    final map = <String, int>{};
    for (final row in rows) {
      final key = (row['cat_key'] ?? '').toString();
      if (key.isNotEmpty) {
        map[key] = (row['cnt'] as num?)?.toInt() ?? 0;
      }
    }
    return map;
  }

  /// Counts products currently assigned to [categoryName] (case-insensitive).
  Future<int> countProductsInCategory(String categoryName) async {
    final trimmed = categoryName.trim();
    if (trimmed.isEmpty) return 0;
    final db = await _dbHelper.database;
    final res = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM products WHERE LOWER(TRIM(category)) = LOWER(?)',
      [trimmed],
    );
    return (res.first['cnt'] as num?)?.toInt() ?? 0;
  }

  /// Renames or regroups an accessory category atomically, updating all
  /// products currently assigned to [oldName] so no product links break.
  /// Returns 1 on success, -1 on duplicate name, or 0 if [newName] is empty.
  Future<int> updateCategory({
    required int id,
    required String oldName,
    required String newName,
    required String newGroupType,
  }) async {
    final trimmedNew = newName.trim();
    if (trimmedNew.isEmpty) return 0;

    final db = await _dbHelper.database;
    final duplicate = await db.query(
      'accessory_categories',
      where: 'LOWER(TRIM(name)) = LOWER(?) AND id != ?',
      whereArgs: [trimmedNew, id],
      limit: 1,
    );
    if (duplicate.isNotEmpty) return -1;

    final nowIso = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      await txn.update(
        'accessory_categories',
        {
          'name': trimmedNew,
          'group_type': newGroupType,
        },
        where: 'id = ?',
        whereArgs: [id],
      );

      if (oldName.trim().toLowerCase() != trimmedNew.toLowerCase() ||
          oldName.trim() != trimmedNew) {
        await txn.rawUpdate(
          '''
          UPDATE products
          SET category = ?, updated_at = ?
          WHERE LOWER(TRIM(category)) = LOWER(?)
        ''',
          [trimmedNew, nowIso, oldName.trim()],
        );
      }
    });
    return 1;
  }

  /// Safely deletes a category without ever deleting its products.
  /// Affected products are reassigned to [reassignToCategory], or marked
  /// uncategorized (NULL) if [reassignToCategory] is null/empty.
  Future<int> deleteCategorySafely({
    required int id,
    required String categoryName,
    String? reassignToCategory,
  }) async {
    final db = await _dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();
    final target = reassignToCategory?.trim();
    int deleted = 0;

    await db.transaction((txn) async {
      await txn.rawUpdate(
        '''
        UPDATE products
        SET category = ?, updated_at = ?
        WHERE LOWER(TRIM(category)) = LOWER(?)
      ''',
        [
          (target != null && target.isNotEmpty) ? target : null,
          nowIso,
          categoryName.trim(),
        ],
      );

      deleted = await txn.delete(
        'accessory_categories',
        where: 'id = ?',
        whereArgs: [id],
      );
    });

    return deleted;
  }

  // ---------------------------------------------------------------------------
  // Device Brands Master List
  // ---------------------------------------------------------------------------

  Future<List<DeviceBrand>> getDeviceBrands({String? deviceType}) async {
    final db = await _dbHelper.database;
    List<Map<String, dynamic>> rows;
    if (deviceType == 'mobile' || deviceType == 'laptop') {
      rows = await db.query(
        'device_brands',
        where: 'device_type = ? OR device_type = ?',
        whereArgs: [deviceType, 'both'],
        orderBy: 'name ASC',
      );
    } else {
      rows = await db.query('device_brands', orderBy: 'name ASC');
    }
    return rows.map(DeviceBrand.fromMap).toList();
  }

  Future<DeviceBrand> addOrGetDeviceBrand(
    String name,
    String deviceType,
  ) async {
    final trimmed = name.trim();
    final db = await _dbHelper.database;

    final existing = await db.query(
      'device_brands',
      where: 'LOWER(name) = LOWER(?)',
      whereArgs: [trimmed],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final brand = DeviceBrand.fromMap(existing.first);
      // Widen brand to 'both' if it previously supported the opposite device type
      if (brand.deviceType != deviceType && brand.deviceType != 'both') {
        await db.update(
          'device_brands',
          {'device_type': 'both'},
          where: 'id = ?',
          whereArgs: [brand.id],
        );
        return DeviceBrand(id: brand.id, name: brand.name, deviceType: 'both');
      }
      return brand;
    }

    final id = await db.insert(
      'device_brands',
      {
        'name': trimmed,
        'device_type': deviceType,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return DeviceBrand(id: id, name: trimmed, deviceType: deviceType);
  }

  // ---------------------------------------------------------------------------
  // Device Models Master List
  // ---------------------------------------------------------------------------

  Future<List<DeviceModel>> getDeviceModels({
    int? brandId,
    String? deviceType,
  }) async {
    final db = await _dbHelper.database;
    final whereClauses = <String>[];
    final whereArgs = <dynamic>[];

    if (brandId != null) {
      whereClauses.add('m.brand_id = ?');
      whereArgs.add(brandId);
    }
    if (deviceType == 'mobile' || deviceType == 'laptop') {
      whereClauses.add('m.device_type = ?');
      whereArgs.add(deviceType);
    }

    final whereSql =
        whereClauses.isNotEmpty ? 'WHERE ${whereClauses.join(' AND ')}' : '';

    final rows = await db.rawQuery('''
      SELECT m.*, b.name AS brand_name
      FROM device_models m
      INNER JOIN device_brands b ON b.id = m.brand_id
      $whereSql
      ORDER BY b.name ASC, m.name ASC
    ''', whereArgs);

    return rows.map(DeviceModel.fromMap).toList();
  }

  Future<DeviceModel> addOrGetDeviceModel({
    required int brandId,
    required String brandName,
    required String modelName,
    required String deviceType,
  }) async {
    final trimmed = modelName.trim();
    final db = await _dbHelper.database;

    final existing = await db.rawQuery('''
      SELECT m.*, b.name AS brand_name
      FROM device_models m
      INNER JOIN device_brands b ON b.id = m.brand_id
      WHERE m.brand_id = ? AND LOWER(m.name) = LOWER(?) AND m.device_type = ?
      LIMIT 1
    ''', [brandId, trimmed, deviceType]);

    if (existing.isNotEmpty) {
      return DeviceModel.fromMap(existing.first);
    }

    final id = await db.insert(
      'device_models',
      {
        'brand_id': brandId,
        'name': trimmed,
        'device_type': deviceType,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return DeviceModel(
      id: id,
      brandId: brandId,
      brandName: brandName,
      name: trimmed,
      deviceType: deviceType,
    );
  }

  // ---------------------------------------------------------------------------
  // Product-to-Compatible-Model Many-to-Many Mapping
  // ---------------------------------------------------------------------------

  Future<List<DeviceModel>> getModelsForProduct(int productId) async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery('''
      SELECT m.*, b.name AS brand_name
      FROM product_compatibility pc
      INNER JOIN device_models m ON m.id = pc.device_model_id
      INNER JOIN device_brands b ON b.id = m.brand_id
      WHERE pc.product_id = ?
      ORDER BY b.name ASC, m.name ASC
    ''', [productId]);
    return rows.map(DeviceModel.fromMap).toList();
  }

  Future<Map<int, List<DeviceModel>>> getCompatibilityMapForAllProducts() async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery('''
      SELECT pc.product_id, m.*, b.name AS brand_name
      FROM product_compatibility pc
      INNER JOIN device_models m ON m.id = pc.device_model_id
      INNER JOIN device_brands b ON b.id = m.brand_id
      ORDER BY b.name ASC, m.name ASC
    ''');

    final map = <int, List<DeviceModel>>{};
    for (final row in rows) {
      final pid = (row['product_id'] as num?)?.toInt();
      if (pid == null) continue;
      map.putIfAbsent(pid, () => []).add(DeviceModel.fromMap(row));
    }
    return map;
  }

  Future<void> setProductCompatibility(
    int productId,
    List<int> deviceModelIds, {
    DatabaseExecutor? executor,
  }) async {
    Future<void> run(DatabaseExecutor exec) async {
      await exec.delete(
        'product_compatibility',
        where: 'product_id = ?',
        whereArgs: [productId],
      );
      for (final modelId in deviceModelIds.toSet()) {
        await exec.insert(
          'product_compatibility',
          {
            'product_id': productId,
            'device_model_id': modelId,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }

    if (executor != null) {
      await run(executor);
      return;
    }

    final db = await _dbHelper.database;
    await db.transaction((txn) => run(txn));
  }

  // ---------------------------------------------------------------------------
  // Sellable Product Variants
  // ---------------------------------------------------------------------------

  Future<List<SellableProductVariant>> getVariantsForProduct(
    int productId,
  ) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'product_variants',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'id ASC',
    );
    return rows.map(SellableProductVariant.fromMap).toList();
  }

  Future<Map<int, List<SellableProductVariant>>>
      getVariantsMapForAllProducts() async {
    final db = await _dbHelper.database;
    final rows = await db.query('product_variants', orderBy: 'id ASC');
    final map = <int, List<SellableProductVariant>>{};
    for (final row in rows) {
      final pid = (row['product_id'] as num?)?.toInt();
      if (pid == null) continue;
      map.putIfAbsent(pid, () => []).add(SellableProductVariant.fromMap(row));
    }
    return map;
  }

  /// Checks all historical sales, returns, and purchase records referencing
  /// [variantId] inside JSON snapshots to prevent safe deletion from orphaning
  /// historical variant references.
  Future<Map<String, int>> getVariantDeletionBlockers(
    int variantId, {
    DatabaseExecutor? executor,
  }) async {
    final DatabaseExecutor exec = executor ?? await _dbHelper.database;
    final blockers = <String, int>{};

    final saleRows = await exec.query('sales', columns: ['id', 'items_json']);
    int salesCount = 0;
    for (final row in saleRows) {
      final items = CartItem.decodeList(row['items_json']?.toString());
      if (items.any((it) => it.variantId == variantId)) {
        salesCount++;
      }
    }
    if (salesCount > 0) blockers['sale invoice(s)'] = salesCount;

    final saleReturnRows = await exec.query(
      'sale_returns',
      columns: ['id', 'items_json'],
    );
    int saleReturnsCount = 0;
    for (final row in saleReturnRows) {
      final items = CartItem.decodeList(row['items_json']?.toString());
      if (items.any((it) => it.variantId == variantId)) {
        saleReturnsCount++;
      }
    }
    if (saleReturnsCount > 0) blockers['sale return(s)'] = saleReturnsCount;

    final purchaseRows = await exec.query(
      'purchases',
      columns: ['id', 'items_json'],
    );
    int purchasesCount = 0;
    for (final row in purchaseRows) {
      final items = PurchaseItem.decodeList(row['items_json']?.toString());
      if (items.any((it) => it.variantId == variantId)) {
        purchasesCount++;
      }
    }
    if (purchasesCount > 0) blockers['purchase order(s)'] = purchasesCount;

    final purchaseReturnRows = await exec.query(
      'purchase_returns',
      columns: ['id', 'items_json'],
    );
    int purchaseReturnsCount = 0;
    for (final row in purchaseReturnRows) {
      final items = PurchaseItem.decodeList(row['items_json']?.toString());
      if (items.any((it) => it.variantId == variantId)) {
        purchaseReturnsCount++;
      }
    }
    if (purchaseReturnsCount > 0) {
      blockers['purchase return(s)'] = purchaseReturnsCount;
    }

    return blockers;
  }

  /// Saves [variants] for [productId] while preserving existing database IDs.
  ///
  /// Matching is performed strictly by persisted primary key (`id`), never by
  /// list index:
  /// - Variants with an existing `id` belonging to [productId] are updated in
  ///   place so references in `sales.items_json` and held POS carts stay valid.
  /// - Variants with `id == null` are inserted as new records.
  /// - Existing variants omitted from [variants] are deleted ONLY when they are
  ///   not referenced by historical sales, purchases, or returns.
  Future<void> saveProductVariants(
    int productId,
    List<SellableProductVariant> variants, {
    double? defaultBuyingPrice,
    DatabaseExecutor? executor,
  }) async {
    for (final v in variants) {
      if (v.stockQuantity < 0) {
        throw ArgumentError(
          'Stock quantity for variant "${v.displaySummary}" cannot be negative.',
        );
      }
    }

    Future<void> run(DatabaseExecutor exec) async {
      final existingRows = await exec.query(
        'product_variants',
        where: 'product_id = ?',
        whereArgs: [productId],
      );
      final existingById = <int, SellableProductVariant>{};
      for (final row in existingRows) {
        final v = SellableProductVariant.fromMap(row);
        if (v.id != null) {
          existingById[v.id!] = v;
        }
      }
      final existingIds = existingById.keys.toSet();

      final retainedIds = <int>{};
      for (final v in variants) {
        final variantId = v.id;
        if (variantId != null) {
          if (!existingIds.contains(variantId)) {
            throw StateError(
              'Variant id $variantId does not belong to product $productId.',
            );
          }
          if (!retainedIds.add(variantId)) {
            throw StateError(
              'Duplicate variant id $variantId submitted for product $productId.',
            );
          }
        }
      }

      // 1. Delete only variants intentionally removed by the user, blocking
      //    removal when historical transactions still reference that variant.
      final removedIds = existingIds.difference(retainedIds);
      for (final removedId in removedIds) {
        final blockers = await getVariantDeletionBlockers(
          removedId,
          executor: exec,
        );
        if (blockers.isNotEmpty) {
          final label =
              existingById[removedId]?.displaySummary ?? 'Variant #$removedId';
          throw RecordInUseException(
            entityType: 'Variant',
            entityName: label,
            referenceCounts: blockers,
          );
        }
        await exec.delete(
          'product_variants',
          where: 'id = ? AND product_id = ?',
          whereArgs: [removedId, productId],
        );
      }

      // 2. Update retained variants in place and insert only genuinely new ones
      for (final v in variants) {
        final data = v.toMap(overrideProductId: productId);
        data.remove('id');
        if (v.id != null) {
          // Preserve existing variant WAC when caller did not supply buyingPrice.
          if (v.buyingPrice == null) {
            data.remove('buying_price');
          }
          final updated = await exec.update(
            'product_variants',
            data,
            where: 'id = ? AND product_id = ?',
            whereArgs: [v.id, productId],
          );
          if (updated != 1) {
            throw StateError(
              'Failed to update variant id ${v.id} for product $productId.',
            );
          }
        } else {
          data['buying_price'] = v.buyingPrice ?? defaultBuyingPrice ?? 0.0;
          await exec.insert('product_variants', data);
        }
      }
    }

    if (executor != null) {
      await run(executor);
      return;
    }

    final db = await _dbHelper.database;
    await db.transaction((txn) => run(txn));
  }

  // ---------------------------------------------------------------------------
  // Product Brands (Persisted via existing app_settings + products.brand)
  // ---------------------------------------------------------------------------

  Future<List<String>> _readStoredBrandList() async {
    final raw = await _settingsRepo.getSetting(_keyManagedBrands);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      } catch (_) {}
    }

    // Bootstrap once from existing SQLite tables (device_brands + products.brand)
    // without introducing hardcoded brand lists or new DB tables.
    final db = await _dbHelper.database;
    final seenLower = <String>{};
    final seeded = <String>[];

    void addUnique(String name) {
      final trimmed = name.trim();
      if (trimmed.isEmpty) return;
      final key = trimmed.toLowerCase();
      if (seenLower.add(key)) {
        seeded.add(trimmed);
      }
    }

    final productRows = await db.rawQuery('''
      SELECT DISTINCT TRIM(brand) AS b
      FROM products
      WHERE brand IS NOT NULL AND TRIM(brand) != ''
      ORDER BY b ASC
    ''');
    for (final row in productRows) {
      addUnique((row['b'] ?? '').toString());
    }

    final deviceBrandRows = await db.query(
      'device_brands',
      columns: ['name'],
      orderBy: 'name ASC',
    );
    for (final row in deviceBrandRows) {
      addUnique((row['name'] ?? '').toString());
    }

    seeded.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    await _writeStoredBrandList(seeded);
    return seeded;
  }

  Future<void> _writeStoredBrandList(
    List<String> brands, {
    DatabaseExecutor? executor,
  }) async {
    final sorted = List<String>.from(brands)
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    await _settingsRepo.setSetting(
      _keyManagedBrands,
      jsonEncode(sorted),
      executor: executor,
    );
  }

  /// Returns all saved product brands merged with any brand currently assigned
  /// to products in SQLite.
  Future<List<String>> getManagedBrands() async {
    final stored = await _readStoredBrandList();
    final db = await _dbHelper.database;
    final productRows = await db.rawQuery('''
      SELECT DISTINCT TRIM(brand) AS b
      FROM products
      WHERE brand IS NOT NULL AND TRIM(brand) != ''
    ''');

    final seenLower = stored.map((e) => e.toLowerCase()).toSet();
    bool addedFromProducts = false;
    for (final row in productRows) {
      final name = (row['b'] ?? '').toString().trim();
      if (name.isNotEmpty && seenLower.add(name.toLowerCase())) {
        stored.add(name);
        addedFromProducts = true;
      }
    }
    if (addedFromProducts) {
      await _writeStoredBrandList(stored);
    }

    stored.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return stored;
  }

  /// Returns a map of lowercase trimmed brand names to live product counts.
  Future<Map<String, int>> getBrandProductCounts() async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery('''
      SELECT LOWER(TRIM(brand)) AS brand_key, COUNT(*) AS cnt
      FROM products
      WHERE brand IS NOT NULL AND TRIM(brand) != ''
      GROUP BY LOWER(TRIM(brand))
    ''');
    final map = <String, int>{};
    for (final row in rows) {
      final key = (row['brand_key'] ?? '').toString();
      if (key.isNotEmpty) {
        map[key] = (row['cnt'] as num?)?.toInt() ?? 0;
      }
    }
    return map;
  }

  /// Counts products currently assigned to [brandName] (case-insensitive).
  Future<int> countProductsInBrand(String brandName) async {
    final trimmed = brandName.trim();
    if (trimmed.isEmpty) return 0;
    final db = await _dbHelper.database;
    final res = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM products WHERE LOWER(TRIM(brand)) = LOWER(?)',
      [trimmed],
    );
    return (res.first['cnt'] as num?)?.toInt() ?? 0;
  }

  /// Adds a new persistent product brand. Returns 1 on success, -1 if duplicate,
  /// or 0 if empty.
  Future<int> addProductBrand(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 0;
    final current = await getManagedBrands();
    if (current.any((b) => b.toLowerCase() == trimmed.toLowerCase())) {
      return -1;
    }
    current.add(trimmed);
    await _writeStoredBrandList(current);
    return 1;
  }

  /// Renames a brand and atomically updates all products assigned to [oldName].
  /// Returns 1 on success, -1 if duplicate, or 0 if empty.
  Future<int> renameProductBrand({
    required String oldName,
    required String newName,
  }) async {
    final trimmedOld = oldName.trim();
    final trimmedNew = newName.trim();
    if (trimmedNew.isEmpty) return 0;

    final current = await getManagedBrands();
    final isSameInsensitive =
        trimmedOld.toLowerCase() == trimmedNew.toLowerCase();
    if (!isSameInsensitive &&
        current.any((b) => b.toLowerCase() == trimmedNew.toLowerCase())) {
      return -1;
    }

    final updatedList = current
        .map((b) => b.toLowerCase() == trimmedOld.toLowerCase() ? trimmedNew : b)
        .toList();
    if (!updatedList.any((b) => b.toLowerCase() == trimmedNew.toLowerCase())) {
      updatedList.add(trimmedNew);
    }

    final db = await _dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      await txn.rawUpdate(
        '''
        UPDATE products
        SET brand = ?, updated_at = ?
        WHERE LOWER(TRIM(brand)) = LOWER(?)
      ''',
        [trimmedNew, nowIso, trimmedOld],
      );
      await _writeStoredBrandList(updatedList, executor: txn);
    });
    return 1;
  }

  /// Safely deletes a brand without ever deleting assigned products.
  /// Affected products are reassigned to [reassignToBrand], or cleared (NULL).
  Future<void> deleteProductBrandSafely({
    required String brandName,
    String? reassignToBrand,
  }) async {
    final trimmed = brandName.trim();
    final target = reassignToBrand?.trim();
    final current = await getManagedBrands();
    current.removeWhere((b) => b.toLowerCase() == trimmed.toLowerCase());

    final db = await _dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      await txn.rawUpdate(
        '''
        UPDATE products
        SET brand = ?, updated_at = ?
        WHERE LOWER(TRIM(brand)) = LOWER(?)
      ''',
        [
          (target != null && target.isNotEmpty) ? target : null,
          nowIso,
          trimmed,
        ],
      );
      await _writeStoredBrandList(current, executor: txn);
    });
  }
}

