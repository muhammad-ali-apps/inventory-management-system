import 'package:sqflite/sqflite.dart';
import '../models/compatibility_models.dart';
import '../models/product_model.dart';
import 'compatibility_repository.dart';
import 'database_helper.dart';

class BarcodeLookupResult {
  final Product product;
  final SellableProductVariant? variant;

  const BarcodeLookupResult({required this.product, this.variant});
}

class ProductRepository {
  final DatabaseHelper dbHelper = DatabaseHelper();
  final CompatibilityRepository _compatRepo = CompatibilityRepository();

  /// Creates or updates [product] together with its [deviceModelIds] and
  /// [variants] inside a single atomic SQLite transaction.
  ///
  /// Existing variant IDs are preserved in place; if any product,
  /// compatibility, or variant operation fails, the entire transaction rolls
  /// back cleanly.
  Future<int> saveProductWithDetails({
    required Product product,
    required List<int> deviceModelIds,
    required List<SellableProductVariant> variants,
  }) async {
    final Database db = await dbHelper.database;
    return await db.transaction((txn) async {
      final int productId;
      if (product.id == null) {
        productId = await txn.insert('products', product.toMap());
      } else {
        final updated = await txn.update(
          'products',
          product.toMap(),
          where: 'id = ?',
          whereArgs: [product.id],
        );
        if (updated != 1) {
          throw StateError('Product id ${product.id} not found for update.');
        }
        productId = product.id!;
      }

      await _compatRepo.setProductCompatibility(
        productId,
        deviceModelIds,
        executor: txn,
      );
      await _compatRepo.saveProductVariants(
        productId,
        variants,
        defaultBuyingPrice: product.buyingPrice,
        executor: txn,
      );

      return productId;
    });
  }

  // Add product
  Future<int> addProduct(Product product) async {
    Database db = await dbHelper.database;
    return await db.insert('products', product.toMap());
  }

  // Get all products
  Future<List<Product>> getAllProducts() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'products',
      orderBy: 'name ASC',
    );
    return List.generate(maps.length, (i) {
      return Product.fromMap(maps[i]);
    });
  }

  // Get product by ID
  Future<Product?> getProductById(int id) async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'products',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (maps.isNotEmpty) {
      return Product.fromMap(maps.first);
    }
    return null;
  }

  // Find product by Barcode or SKU (checks main product + sellable variants)
  Future<Product?> getProductByBarcodeOrSku(String code) async {
    if (code.trim().isEmpty) return null;
    Database db = await dbHelper.database;
    final trimmed = code.trim();
    List<Map<String, dynamic>> maps = await db.query(
      'products',
      where: 'barcode = ? OR sku = ?',
      whereArgs: [trimmed, trimmed],
      limit: 1,
    );
    if (maps.isNotEmpty) {
      return Product.fromMap(maps.first);
    }

    // Fallback: lookup variant-level barcode/SKU
    final variantMatches = await db.rawQuery(
      '''
      SELECT p.*
      FROM products p
      INNER JOIN product_variants pv ON pv.product_id = p.id
      WHERE pv.barcode = ? OR pv.sku = ?
      LIMIT 1
    ''',
      [trimmed, trimmed],
    );
    if (variantMatches.isNotEmpty) {
      return Product.fromMap(variantMatches.first);
    }
    return null;
  }

  /// Resolves a scanned barcode or SKU to either an exact sellable variant
  /// (checked first so variant barcodes add directly) or a parent product.
  Future<BarcodeLookupResult?> findProductAndVariantByCode(String code) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return null;
    final Database db = await dbHelper.database;

    // 1. Check sellable variant barcode/SKU first (case-insensitive)
    final variantRows = await db.query(
      'product_variants',
      where: 'LOWER(TRIM(barcode)) = LOWER(?) OR LOWER(TRIM(sku)) = LOWER(?)',
      whereArgs: [trimmed, trimmed],
      limit: 1,
    );
    if (variantRows.isNotEmpty) {
      final variant = SellableProductVariant.fromMap(variantRows.first);
      if (variant.productId != null) {
        final product = await getProductById(variant.productId!);
        if (product != null) {
          return BarcodeLookupResult(product: product, variant: variant);
        }
      }
    }

    // 2. Fallback to parent product barcode/SKU
    final productRows = await db.query(
      'products',
      where: 'LOWER(TRIM(barcode)) = LOWER(?) OR LOWER(TRIM(sku)) = LOWER(?)',
      whereArgs: [trimmed, trimmed],
      limit: 1,
    );
    if (productRows.isNotEmpty) {
      return BarcodeLookupResult(product: Product.fromMap(productRows.first));
    }

    return null;
  }

  // Update product
  Future<int> updateProduct(Product product) async {
    Database db = await dbHelper.database;
    return await db.update(
      'products',
      product.toMap(),
      where: 'id = ?',
      whereArgs: [product.id],
    );
  }

  // Delete product atomically (cleans up compatibility mappings & variants)
  Future<int> deleteProduct(int id) async {
    final Database db = await dbHelper.database;
    return await db.transaction((txn) async {
      await txn.delete(
        'product_compatibility',
        where: 'product_id = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'product_variants',
        where: 'product_id = ?',
        whereArgs: [id],
      );
      return await txn.delete('products', where: 'id = ?', whereArgs: [id]);
    });
  }

  // Get low stock products
  Future<List<Product>> getLowStockProducts() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.rawQuery('''
      SELECT * FROM products 
      WHERE current_quantity < min_stock_level 
      OR current_quantity = 0
      ORDER BY current_quantity ASC
    ''');
    return List.generate(maps.length, (i) {
      return Product.fromMap(maps[i]);
    });
  }

  // Update stock quantity
  Future<void> updateStock(int productId, int newQuantity) async {
    Database db = await dbHelper.database;
    await db.rawUpdate(
      '''
      UPDATE products 
      SET current_quantity = ?, updated_at = ?
      WHERE id = ?
    ''',
      [newQuantity, DateTime.now().toIso8601String(), productId],
    );
  }

  // Adjust stock quantity (add or subtract)
  Future<void> adjustStock(int productId, int delta) async {
    Database db = await dbHelper.database;
    await db.rawUpdate(
      '''
      UPDATE products 
      SET current_quantity = MAX(0, current_quantity + ?), updated_at = ?
      WHERE id = ?
    ''',
      [delta, DateTime.now().toIso8601String(), productId],
    );
  }

  // Search products across name, sku, barcode, category, brand
  Future<List<Product>> searchProducts(String query) async {
    Database db = await dbHelper.database;
    final term = '%$query%';
    List<Map<String, dynamic>> maps = await db.rawQuery(
      '''
      SELECT * FROM products 
      WHERE name LIKE ? OR sku LIKE ? OR barcode LIKE ? OR category LIKE ? OR brand LIKE ? OR description LIKE ?
      ORDER BY name ASC
    ''',
      [term, term, term, term, term, term],
    );

    return List.generate(maps.length, (i) {
      return Product.fromMap(maps[i]);
    });
  }

  // Get distinct categories
  Future<List<String>> getCategories() async {
    Database db = await dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.rawQuery('''
      SELECT DISTINCT category FROM products 
      WHERE category IS NOT NULL AND TRIM(category) != ''
      ORDER BY category ASC
    ''');
    return maps.map((m) => m['category'] as String).toList();
  }

  // Get distinct brands
  Future<List<String>> getBrands() async {
    Database db = await dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.rawQuery('''
      SELECT DISTINCT brand FROM products 
      WHERE brand IS NOT NULL AND TRIM(brand) != ''
      ORDER BY brand ASC
    ''');
    return maps.map((m) => m['brand'] as String).toList();
  }

  // Get total products count
  Future<int> getTotalProductsCount() async {
    Database db = await dbHelper.database;
    return Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM products'),
        ) ??
        0;
  }

  // Get total inventory cost value (variant-aware, no double-counting)
  Future<double> getTotalStockValue() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery('''
      SELECT COALESCE(SUM(val), 0) as total_value
      FROM (
        SELECT SUM(MAX(0, pv.stock_quantity) * pv.buying_price) as val
        FROM product_variants pv
        INNER JOIN products p ON p.id = pv.product_id
        GROUP BY pv.product_id

        UNION ALL

        SELECT MAX(0, p.current_quantity) * p.buying_price as val
        FROM products p
        WHERE NOT EXISTS (
          SELECT 1 FROM product_variants pv WHERE pv.product_id = p.id
        )
      )
    ''');

    return (result.first['total_value'] as num?)?.toDouble() ?? 0.0;
  }

  // Get total inventory retail/sale value
  Future<double> getTotalRetailValue() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery('''
      SELECT SUM(current_quantity * selling_price) as total_value 
      FROM products
    ''');

    return (result.first['total_value'] as num?)?.toDouble() ?? 0.0;
  }
}
