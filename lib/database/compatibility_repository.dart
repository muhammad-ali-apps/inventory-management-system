import 'package:sqflite/sqflite.dart';
import '../models/compatibility_models.dart';
import 'database_helper.dart';

/// Repository managing Accessory Categories, Compatibility Device Brands &
/// Models, Product-to-Model Mappings, and Sellable Product Variants.
class CompatibilityRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper();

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

  Future<int> addCategory(String name, String groupType) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 0;
    final db = await _dbHelper.database;
    return await db.insert(
      'accessory_categories',
      {
        'name': trimmed,
        'group_type': groupType,
        'is_default': 0,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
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
    List<int> deviceModelIds,
  ) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      await txn.delete(
        'product_compatibility',
        where: 'product_id = ?',
        whereArgs: [productId],
      );
      for (final modelId in deviceModelIds.toSet()) {
        await txn.insert(
          'product_compatibility',
          {
            'product_id': productId,
            'device_model_id': modelId,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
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

  Future<void> saveProductVariants(
    int productId,
    List<SellableProductVariant> variants,
  ) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      await txn.delete(
        'product_variants',
        where: 'product_id = ?',
        whereArgs: [productId],
      );
      for (final v in variants) {
        final data = v.toMap(overrideProductId: productId);
        data.remove('id');
        await txn.insert('product_variants', data);
      }
    });
  }
}

