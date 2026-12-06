import 'package:sqflite/sqflite.dart';
import '../models/cart_item_model.dart';
import '../models/compatibility_models.dart';
import '../models/product_model.dart';
import '../models/purchase_model.dart';
import '../utils/inventory_exceptions.dart';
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
  ///
  /// Parent stock policy:
  /// - Newly created variant products derive `products.current_quantity` from
  ///   `SUM(variants.stock_quantity)`.
  /// - Existing consistent variant products keep `products.current_quantity`
  ///   equal to the updated variant sum.
  /// - Existing variant products with pre-existing legacy drift preserve their
  ///   drift offset (`oldParent + (newVariantSum - oldVariantSum)`) rather than
  ///   silently reconciling historical discrepancies during ordinary edits.
  Future<int> saveProductWithDetails({
    required Product product,
    required List<int> deviceModelIds,
    required List<SellableProductVariant> variants,
  }) async {
    int newVariantSum = 0;
    if (variants.isNotEmpty) {
      for (final v in variants) {
        if (v.stockQuantity < 0) {
          throw ArgumentError(
            'Stock quantity for variant "${v.displaySummary}" cannot be negative.',
          );
        }
        newVariantSum += v.stockQuantity;
      }
    } else if (product.currentQuantity < 0) {
      throw ArgumentError('Product stock quantity cannot be negative.');
    }

    final Database db = await dbHelper.database;
    return await db.transaction((txn) async {
      final int productId;
      if (product.id == null) {
        if (variants.isNotEmpty) {
          product.currentQuantity = newVariantSum;
        }
        productId = await txn.insert('products', product.toMap());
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
      } else {
        productId = product.id!;
        final existingProductRows = await txn.query(
          'products',
          columns: ['id', 'current_quantity'],
          where: 'id = ?',
          whereArgs: [productId],
          limit: 1,
        );
        if (existingProductRows.isEmpty) {
          throw StateError('Product id $productId not found for update.');
        }
        final int oldParentStock =
            (existingProductRows.first['current_quantity'] as num?)?.toInt() ??
            0;

        final existingVariantRows = await txn.query(
          'product_variants',
          columns: ['stock_quantity'],
          where: 'product_id = ?',
          whereArgs: [productId],
        );
        final bool hadExistingVariants = existingVariantRows.isNotEmpty;
        final int oldVariantSum = existingVariantRows.fold<int>(
          0,
          (sum, row) => sum + ((row['stock_quantity'] as num?)?.toInt() ?? 0),
        );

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

        if (variants.isNotEmpty) {
          if (hadExistingVariants && oldParentStock != oldVariantSum) {
            // Preserve existing legacy drift offset without silently reconciling
            product.currentQuantity =
                oldParentStock + (newVariantSum - oldVariantSum);
          } else {
            product.currentQuantity = newVariantSum;
          }
        }

        final updated = await txn.update(
          'products',
          product.toMap(),
          where: 'id = ?',
          whereArgs: [productId],
        );
        if (updated != 1) {
          throw StateError('Product id $productId not found for update.');
        }
      }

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

  // Delete product atomically (cleans up compatibility mappings & variants).
  // Preserves SQLite FK rollback behavior directly for callers expecting DB errors.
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

  /// Checks all relational FK and JSON snapshot references that prevent safe
  /// hard deletion of product [productId].
  Future<Map<String, int>> getProductDeletionBlockers(
    int productId, {
    DatabaseExecutor? executor,
  }) async {
    final DatabaseExecutor exec = executor ?? await dbHelper.database;
    final blockers = <String, int>{};

    // 1. Sales (both direct product_id FK and multi-item items_json)
    final saleRows = await exec.query(
      'sales',
      columns: ['id', 'product_id', 'items_json'],
    );
    int salesCount = 0;
    for (final row in saleRows) {
      final directPid = (row['product_id'] as num?)?.toInt();
      if (directPid == productId) {
        salesCount++;
        continue;
      }
      final items = CartItem.decodeList(row['items_json']?.toString());
      if (items.any((it) => it.productId == productId)) {
        salesCount++;
      }
    }
    if (salesCount > 0) blockers['sale invoice(s)'] = salesCount;

    // 2. Sale Returns (items_json)
    final saleReturnRows = await exec.query(
      'sale_returns',
      columns: ['id', 'items_json'],
    );
    int saleReturnsCount = 0;
    for (final row in saleReturnRows) {
      final items = CartItem.decodeList(row['items_json']?.toString());
      if (items.any((it) => it.productId == productId)) {
        saleReturnsCount++;
      }
    }
    if (saleReturnsCount > 0) blockers['sale return(s)'] = saleReturnsCount;

    // 3. Purchases (items_json)
    final purchaseRows = await exec.query(
      'purchases',
      columns: ['id', 'items_json'],
    );
    int purchasesCount = 0;
    for (final row in purchaseRows) {
      final items = PurchaseItem.decodeList(row['items_json']?.toString());
      if (items.any((it) => it.productId == productId)) {
        purchasesCount++;
      }
    }
    if (purchasesCount > 0) blockers['purchase order(s)'] = purchasesCount;

    // 4. Purchase Returns (items_json)
    final purchaseReturnRows = await exec.query(
      'purchase_returns',
      columns: ['id', 'items_json'],
    );
    int purchaseReturnsCount = 0;
    for (final row in purchaseReturnRows) {
      final items = PurchaseItem.decodeList(row['items_json']?.toString());
      if (items.any((it) => it.productId == productId)) {
        purchaseReturnsCount++;
      }
    }
    if (purchaseReturnsCount > 0) {
      blockers['purchase return(s)'] = purchaseReturnsCount;
    }

    // 5. Investments (product_id FK)
    final invCount = Sqflite.firstIntValue(
          await exec.rawQuery(
            'SELECT COUNT(*) FROM investments WHERE product_id = ?',
            [productId],
          ),
        ) ??
        0;
    if (invCount > 0) blockers['investment record(s)'] = invCount;

    return blockers;
  }

  /// Safely deletes product [id] only when no historical sales, purchases,
  /// returns, or investments reference it. Throws [RecordInUseException] with
  /// a user-friendly explanation when deletion is blocked.
  Future<int> deleteProductSafely(int id) async {
    final Database db = await dbHelper.database;
    try {
      return await db.transaction((txn) async {
        final rows = await txn.query(
          'products',
          columns: ['id', 'name'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) return 0;
        final productName = (rows.first['name'] ?? 'Product #$id').toString();

        final blockers = await getProductDeletionBlockers(id, executor: txn);
        if (blockers.isNotEmpty) {
          throw RecordInUseException(
            entityType: 'Product',
            entityName: productName,
            referenceCounts: blockers,
          );
        }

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
    } on DatabaseException catch (_) {
      throw RecordInUseException(
        entityType: 'Product',
        entityName: 'Product #$id',
        customReason:
            'This product cannot be deleted because it is still referenced by historical database records.',
      );
    }
  }

  // Get low stock products (variant-aware: evaluates summed variant stock for
  // variant products and current_quantity for simple products)
  Future<List<Product>> getLowStockProducts() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.rawQuery('''
      SELECT p.*,
        CASE
          WHEN EXISTS (SELECT 1 FROM product_variants pv WHERE pv.product_id = p.id)
          THEN COALESCE((SELECT SUM(pv.stock_quantity) FROM product_variants pv WHERE pv.product_id = p.id), 0)
          ELSE p.current_quantity
        END AS effective_qty
      FROM products p
      WHERE (
        CASE
          WHEN EXISTS (SELECT 1 FROM product_variants pv WHERE pv.product_id = p.id)
          THEN COALESCE((SELECT SUM(pv.stock_quantity) FROM product_variants pv WHERE pv.product_id = p.id), 0)
          ELSE p.current_quantity
        END
      ) < p.min_stock_level
      OR (
        CASE
          WHEN EXISTS (SELECT 1 FROM product_variants pv WHERE pv.product_id = p.id)
          THEN COALESCE((SELECT SUM(pv.stock_quantity) FROM product_variants pv WHERE pv.product_id = p.id), 0)
          ELSE p.current_quantity
        END
      ) <= 0
      ORDER BY effective_qty ASC
    ''');
    return List.generate(maps.length, (i) {
      return Product.fromMap(maps[i]);
    });
  }

  // Update stock quantity (simple products only; rejects negative values and
  // blocks parent-only mutation on variant products to prevent stock drift)
  Future<void> updateStock(int productId, int newQuantity) async {
    if (newQuantity < 0) {
      throw ArgumentError('Stock quantity cannot be negative.');
    }
    final Database db = await dbHelper.database;
    await db.transaction((txn) async {
      final variantCount = Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM product_variants WHERE product_id = ?',
              [productId],
            ),
          ) ??
          0;
      if (variantCount > 0) {
        throw StateError(
          'Cannot update parent stock directly for a product with variants. Update variant stock instead.',
        );
      }
      await txn.rawUpdate(
        '''
        UPDATE products
        SET current_quantity = ?, updated_at = ?
        WHERE id = ?
      ''',
        [newQuantity, DateTime.now().toIso8601String(), productId],
      );
    });
  }

  // Adjust stock quantity (simple products only; blocks negative results and
  // parent-only mutation on variant products)
  Future<void> adjustStock(int productId, int delta) async {
    final Database db = await dbHelper.database;
    await db.transaction((txn) async {
      final variantCount = Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM product_variants WHERE product_id = ?',
              [productId],
            ),
          ) ??
          0;
      if (variantCount > 0) {
        throw StateError(
          'Cannot adjust parent stock directly for a product with variants. Adjust variant stock instead.',
        );
      }
      final rows = await txn.query(
        'products',
        columns: ['current_quantity'],
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Product id $productId not found.');
      }
      final currentQty = (rows.first['current_quantity'] as num?)?.toInt() ?? 0;
      final nextQty = currentQty + delta;
      if (nextQty < 0) {
        throw ArgumentError(
          'Stock adjustment ($delta) would result in negative stock ($nextQty).',
        );
      }
      await txn.rawUpdate(
        '''
        UPDATE products
        SET current_quantity = ?, updated_at = ?
        WHERE id = ?
      ''',
        [nextQty, DateTime.now().toIso8601String(), productId],
      );
    });
  }

  /// Atomically adjusts a single variant's stock by [delta] and updates the
  /// parent product's cached `current_quantity` by the same delta.
  Future<void> adjustVariantStock(
    int productId,
    int variantId,
    int delta,
  ) async {
    final Database db = await dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      final rows = await txn.query(
        'product_variants',
        columns: ['id', 'stock_quantity', 'variant_label'],
        where: 'id = ? AND product_id = ?',
        whereArgs: [variantId, productId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError(
          'Variant id $variantId does not belong to product id $productId.',
        );
      }
      final currentQty = (rows.first['stock_quantity'] as num?)?.toInt() ?? 0;
      final nextQty = currentQty + delta;
      if (nextQty < 0) {
        throw ArgumentError(
          'Variant stock adjustment ($delta) would result in negative stock ($nextQty).',
        );
      }

      await txn.rawUpdate(
        '''
        UPDATE product_variants
        SET stock_quantity = ?
        WHERE id = ? AND product_id = ?
      ''',
        [nextQty, variantId, productId],
      );

      await txn.rawUpdate(
        '''
        UPDATE products
        SET current_quantity = MAX(0, current_quantity + ?), updated_at = ?
        WHERE id = ?
      ''',
        [delta, nowIso, productId],
      );
    });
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

  // Get total inventory retail/sale value (variant-aware, aligned with getTotalStockValue)
  Future<double> getTotalRetailValue() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery('''
      SELECT COALESCE(SUM(val), 0) as total_value
      FROM (
        SELECT SUM(MAX(0, pv.stock_quantity) * MAX(0, p.selling_price + pv.price_adjustment)) as val
        FROM product_variants pv
        INNER JOIN products p ON p.id = pv.product_id
        GROUP BY pv.product_id

        UNION ALL

        SELECT MAX(0, p.current_quantity) * MAX(0, p.selling_price) as val
        FROM products p
        WHERE NOT EXISTS (
          SELECT 1 FROM product_variants pv WHERE pv.product_id = p.id
        )
      )
    ''');

    return (result.first['total_value'] as num?)?.toDouble() ?? 0.0;
  }
}
