import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory/database/compatibility_repository.dart';
import 'package:inventory/database/database_helper.dart';
import 'package:inventory/database/product_repository.dart';
import 'package:inventory/database/purchase_repository.dart';
import 'package:inventory/database/sale_repository.dart';
import 'package:inventory/database/supplier_repository.dart';
import 'package:inventory/models/cart_item_model.dart';
import 'package:inventory/models/compatibility_models.dart';
import 'package:inventory/models/dashboard_models.dart';
import 'package:inventory/models/product_model.dart';
import 'package:inventory/models/purchase_model.dart';
import 'package:inventory/models/sale_model.dart';
import 'package:inventory/models/supplier_model.dart';
import 'package:inventory/screens/pos_screen.dart';
import 'package:inventory/screens/purchases_screen.dart';
import 'package:inventory/utils/costing_utils.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxAttempts = 80,
}) async {
  for (int i = 0; i < maxAttempts; i++) {
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late Directory tempDir;
  late String tempDbPath;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ims_step23_test_');
    tempDbPath = p.join(tempDir.path, 'step23_isolated.db');
    await DatabaseHelper.configureForTesting(databasePath: tempDbPath);
  });

  tearDown(() async {
    await DatabaseHelper.closeAndResetForTesting();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  // ===========================================================================
  // 1. Migration Tests (v7 -> v8)
  // ===========================================================================
  group('Stage A — Schema Migration v7 -> v8 & Backward Compatibility', () {
    test(
      'Migrates v7 DB to v8, backfills variant buying_price, preserves IDs and historical rows, and stays idempotent on reopen',
      () async {
        await DatabaseHelper.closeAndResetForTesting();
        final v7Path = p.join(tempDir.path, 'legacy_v7.db');

        // Build a genuine v7 database (no product_variants.buying_price,
        // no purchase_returns.payable_reduced / pending_refund_amount,
        // and no sale_returns.balance_deducted / returned_cogs).
        final v7Db = await databaseFactory.openDatabase(
          v7Path,
          options: OpenDatabaseOptions(
            version: 7,
            singleInstance: false,
            onCreate: (db, version) async {
              await db.execute('''
                CREATE TABLE products(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  name TEXT NOT NULL,
                  sku TEXT,
                  barcode TEXT,
                  category TEXT,
                  brand TEXT,
                  unit TEXT DEFAULT 'Pcs',
                  current_quantity INTEGER DEFAULT 0,
                  min_stock_level INTEGER DEFAULT 5,
                  max_stock_level INTEGER DEFAULT 100,
                  buying_price REAL NOT NULL,
                  selling_price REAL NOT NULL,
                  image_path TEXT,
                  variants_json TEXT,
                  description TEXT,
                  device_type TEXT DEFAULT 'universal',
                  specifications_json TEXT,
                  created_at TEXT,
                  updated_at TEXT
                )
              ''');
              await db.execute('''
                CREATE TABLE product_variants(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  product_id INTEGER NOT NULL,
                  variant_label TEXT NOT NULL,
                  color TEXT,
                  connector_type TEXT,
                  cable_length TEXT,
                  wattage TEXT,
                  other_option TEXT,
                  sku TEXT,
                  barcode TEXT,
                  stock_quantity INTEGER DEFAULT 0,
                  price_adjustment REAL DEFAULT 0,
                  FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
                )
              ''');
              await db.execute('''
                CREATE TABLE suppliers(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  name TEXT NOT NULL,
                  company TEXT,
                  phone TEXT,
                  email TEXT,
                  address TEXT,
                  balance REAL DEFAULT 0,
                  created_at TEXT
                )
              ''');
              await db.execute('''
                CREATE TABLE purchases(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  supplier_id INTEGER,
                  supplier_name TEXT,
                  invoice_no TEXT,
                  total_amount REAL NOT NULL,
                  paid_amount REAL NOT NULL,
                  due_amount REAL NOT NULL,
                  payment_status TEXT,
                  payment_method TEXT,
                  purchase_date TEXT NOT NULL,
                  notes TEXT,
                  items_json TEXT,
                  FOREIGN KEY (supplier_id) REFERENCES suppliers(id)
                )
              ''');
              await db.execute('''
                CREATE TABLE purchase_returns(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  purchase_id INTEGER,
                  supplier_id INTEGER,
                  supplier_name TEXT,
                  total_amount REAL NOT NULL,
                  return_date TEXT NOT NULL,
                  reason TEXT,
                  items_json TEXT,
                  FOREIGN KEY (purchase_id) REFERENCES purchases(id),
                  FOREIGN KEY (supplier_id) REFERENCES suppliers(id)
                )
              ''');
              await db.execute('''
                CREATE TABLE sales(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  invoice_no TEXT,
                  customer_id INTEGER,
                  product_id INTEGER,
                  product_name TEXT,
                  quantity INTEGER,
                  unit_price REAL,
                  buying_price REAL DEFAULT 0,
                  subtotal REAL DEFAULT 0,
                  discount REAL DEFAULT 0,
                  tax REAL DEFAULT 0,
                  total_amount REAL,
                  paid_amount REAL DEFAULT 0,
                  due_amount REAL DEFAULT 0,
                  profit REAL DEFAULT 0,
                  payment_method TEXT DEFAULT 'Cash',
                  payment_status TEXT DEFAULT 'Paid',
                  sale_date TEXT,
                  customer_name TEXT,
                  customer_phone TEXT,
                  customer_address TEXT,
                  items_json TEXT,
                  is_returned INTEGER DEFAULT 0
                )
              ''');
              await db.execute('''
                CREATE TABLE sale_returns(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  sale_id INTEGER NOT NULL,
                  invoice_no TEXT,
                  customer_name TEXT,
                  total_refund REAL NOT NULL,
                  return_date TEXT NOT NULL,
                  reason TEXT,
                  items_json TEXT,
                  FOREIGN KEY (sale_id) REFERENCES sales(id)
                )
              ''');

              await db.insert('products', {
                'id': 10,
                'name': 'Braided Cable',
                'buying_price': 175.5,
                'selling_price': 350.0,
                'current_quantity': 15,
              });
              await db.insert('product_variants', {
                'id': 101,
                'product_id': 10,
                'variant_label': '1m Black',
                'stock_quantity': 10,
                'price_adjustment': 0.0,
              });
              await db.insert('product_variants', {
                'id': 102,
                'product_id': 10,
                'variant_label': '2m White',
                'stock_quantity': 5,
                'price_adjustment': 50.0,
              });
              await db.insert('suppliers', {
                'id': 20,
                'name': 'Legacy Wholesale',
                'balance': 500.0,
              });
              await db.insert('purchases', {
                'id': 30,
                'supplier_id': 20,
                'supplier_name': 'Legacy Wholesale',
                'invoice_no': 'PO-LEGACY-1',
                'total_amount': 1755.0,
                'paid_amount': 1255.0,
                'due_amount': 500.0,
                'payment_status': 'Partial',
                'payment_method': 'Cash',
                'purchase_date': '2026-02-01T10:00:00.000',
                'items_json': jsonEncode([
                  {
                    'product_id': 10,
                    'product_name': 'Braided Cable',
                    'sku': 'CBL-1',
                    'quantity': 10,
                    'cost_price': 175.5,
                    'subtotal': 1755.0,
                  },
                ]),
              });
              await db.insert('sales', {
                'id': 40,
                'invoice_no': 'INV-LEGACY-1',
                'product_id': 10,
                'product_name': 'Braided Cable',
                'quantity': 2,
                'unit_price': 350.0,
                'buying_price': 175.5,
                'total_amount': 700.0,
                'paid_amount': 700.0,
                'due_amount': 0.0,
                'profit': 349.0,
                'sale_date': '2026-02-02T12:00:00.000',
                'is_returned': 0,
              });
              await db.insert('sale_returns', {
                'id': 50,
                'sale_id': 40,
                'invoice_no': 'INV-LEGACY-1',
                'customer_name': 'Walk-in Customer',
                'total_refund': 350.0,
                'return_date': '2026-02-03T12:00:00.000',
                'reason': 'Legacy v7 partial return',
                'items_json': jsonEncode([
                  {
                    'product_id': 10,
                    'product_name': 'Braided Cable',
                    'unit_price': 350.0,
                    'buying_price': 175.5,
                    'quantity': 1,
                    'max_stock': 15,
                  },
                ]),
              });
            },
          ),
        );
        await v7Db.close();

        // Open with DatabaseHelper (triggers v7 -> v8 migration)
        await DatabaseHelper.configureForTesting(databasePath: v7Path);
        final helper = DatabaseHelper();
        final db = await helper.database;

        final ver = (await db.rawQuery('PRAGMA user_version')).first.values.first;
        expect(ver, DatabaseHelper.schemaVersion);
        expect(await helper.runForeignKeyCheck(), isEmpty);

        // Verify product & variant IDs preserved and buying_price backfilled
        final compatRepo = CompatibilityRepository();
        final variants = await compatRepo.getVariantsForProduct(10);
        expect(variants.map((v) => v.id).toList(), [101, 102]);
        expect(variants[0].buyingPrice, closeTo(175.5, 1e-9));
        expect(variants[1].buyingPrice, closeTo(175.5, 1e-9));

        // Verify legacy purchase preserved without inventing variant_id
        final purchaseRepo = PurchaseRepository();
        final purchases = await purchaseRepo.getAllPurchases();
        expect(purchases, hasLength(1));
        expect(purchases.first.id, 30);
        expect(purchases.first.items, hasLength(1));
        expect(purchases.first.items.first.variantId, isNull);
        expect(purchases.first.items.first.variantLabel, isNull);
        expect(purchases.first.items.first.grossUnitCost, closeTo(175.5, 1e-9));
        expect(purchases.first.items.first.costPrice, closeTo(175.5, 1e-9));

        // Verify legacy sale preserved
        final saleRows = await db.query('sales', where: 'id = ?', whereArgs: [40]);
        expect(saleRows, hasLength(1));
        expect(saleRows.first['buying_price'], 175.5);
        expect(saleRows.first['profit'], 349.0);

        // Verify v7 -> v9 added nullable sale_returns columns and preserved legacy row as NULL
        final saleReturnCols = (await db.rawQuery('PRAGMA table_info("sale_returns")'))
            .map((r) => r['name']?.toString())
            .toSet();
        expect(saleReturnCols, containsAll(['balance_deducted', 'returned_cogs']));
        final legacyReturnRows = await db.query(
          'sale_returns',
          where: 'id = ?',
          whereArgs: [50],
        );
        expect(legacyReturnRows, hasLength(1));
        expect(legacyReturnRows.first['total_refund'], 350.0);
        expect(legacyReturnRows.first['balance_deducted'], isNull);
        expect(legacyReturnRows.first['returned_cogs'], isNull);

        // Modify variant 101 buying_price to a new WAC (e.g. 220.0), close,
        // and reopen v8 DB to prove migration does NOT re-run or overwrite it.
        await db.rawUpdate(
          'UPDATE product_variants SET buying_price = ? WHERE id = ?',
          [220.0, 101],
        );
        await DatabaseHelper.closeAndResetForTesting();

        await DatabaseHelper.configureForTesting(databasePath: v7Path);
        final reopenedVariants = await CompatibilityRepository()
            .getVariantsForProduct(10);
        expect(reopenedVariants[0].id, 101);
        expect(reopenedVariants[0].buyingPrice, closeTo(220.0, 1e-9));
        expect(reopenedVariants[1].buyingPrice, closeTo(175.5, 1e-9));
      },
    );
  });

  // ===========================================================================
  // 2. WAC Calculation Tests
  // ===========================================================================
  group('Stage B — WAC Calculation Rules & Edge Cases', () {
    test('Pure WAC formula covers all business rules accurately', () {
      // First purchase (zero existing stock)
      expect(
        CostingUtils.calculateWeightedAverageCost(
          existingQuantity: 0,
          existingAverageCost: 999.0,
          purchasedQuantity: 10,
          purchaseUnitCost: 120.0,
        ),
        closeTo(120.0, 1e-9),
      );

      // Second purchase at different cost: (10*120 + 10*200) / 20 = 160
      expect(
        CostingUtils.calculateWeightedAverageCost(
          existingQuantity: 10,
          existingAverageCost: 120.0,
          purchasedQuantity: 10,
          purchaseUnitCost: 200.0,
        ),
        closeTo(160.0, 1e-9),
      );

      // Purchase with flat discount: qty=5, gross=100, discount=50 -> net=90
      final netAfterDisc = CostingUtils.calculateNetPurchaseUnitCost(
        quantity: 5,
        grossUnitCost: 100.0,
        discountAmount: 50.0,
      );
      expect(netAfterDisc, closeTo(90.0, 1e-9));

      // Negative existing stock -> becomes new net unit cost (Decision 7)
      expect(
        CostingUtils.calculateWeightedAverageCost(
          existingQuantity: -4,
          existingAverageCost: 500.0,
          purchasedQuantity: 10,
          purchaseUnitCost: 145.75,
        ),
        closeTo(145.75, 1e-9),
      );

      // Zero-cost (free) stock reduces average proportionally, never zeroes all
      expect(
        CostingUtils.calculateWeightedAverageCost(
          existingQuantity: 10,
          existingAverageCost: 100.0,
          purchasedQuantity: 10,
          purchaseUnitCost: 0.0,
        ),
        closeTo(50.0, 1e-9),
      );

      // Full double precision retained (no premature rounding):
      // (1*100 + 2*101) / 3 = 302 / 3 = 100.66666666666667
      final preciseWac = CostingUtils.calculateWeightedAverageCost(
        existingQuantity: 1,
        existingAverageCost: 100.0,
        purchasedQuantity: 2,
        purchaseUnitCost: 101.0,
      );
      expect(preciseWac, closeTo(302.0 / 3.0, 1e-12));

      // Invalid inputs rejected
      expect(
        () => CostingUtils.calculateWeightedAverageCost(
          existingQuantity: 5,
          existingAverageCost: 100,
          purchasedQuantity: 0,
          purchaseUnitCost: 100,
        ),
        throwsArgumentError,
      );
      expect(
        () => CostingUtils.calculateWeightedAverageCost(
          existingQuantity: 5,
          existingAverageCost: 100,
          purchasedQuantity: 2,
          purchaseUnitCost: -1,
        ),
        throwsArgumentError,
      );
      expect(
        () => CostingUtils.calculateNetPurchaseUnitCost(
          quantity: 2,
          grossUnitCost: 50,
          discountAmount: 101,
        ),
        throwsArgumentError,
      );
    });

    test(
      'Sequential purchases on a simple product compute exact WAC, retain precision, and preserve historical purchase snapshots',
      () async {
        final productRepo = ProductRepository();
        final purchaseRepo = PurchaseRepository();

        final pid = await productRepo.addProduct(
          Product(
            name: 'Screen Cleaner',
            buyingPrice: 50.0,
            sellingPrice: 150.0,
            currentQuantity: 0,
          ),
        );

        // Purchase 1 from zero stock: 10 @ 100 -> WAC = 100
        await purchaseRepo.addPurchase(
          Purchase(
            supplierName: 'General Supplier',
            invoiceNo: 'PO-1',
            totalAmount: 1000,
            paidAmount: 1000,
            dueAmount: 0,
            items: [
              PurchaseItem(
                productId: pid,
                productName: 'Screen Cleaner',
                quantity: 10,
                grossUnitCost: 100,
                costPrice: 100,
                subtotal: 1000,
              ),
            ],
          ),
        );
        var prod = (await productRepo.getProductById(pid))!;
        expect(prod.currentQuantity, 10);
        expect(prod.buyingPrice, closeTo(100.0, 1e-9));

        // Purchase 2 with flat discount: 10 @ 220 gross - 200 discount = 200 net/unit
        // New WAC = (10*100 + 10*200) / 20 = 150
        await purchaseRepo.addPurchase(
          Purchase(
            supplierName: 'General Supplier',
            invoiceNo: 'PO-2',
            totalAmount: 2000,
            paidAmount: 2000,
            dueAmount: 0,
            items: [
              PurchaseItem(
                productId: pid,
                productName: 'Screen Cleaner',
                quantity: 10,
                grossUnitCost: 220,
                discountAmount: 200,
                costPrice: 200,
                subtotal: 2000,
              ),
            ],
          ),
        );
        prod = (await productRepo.getProductById(pid))!;
        expect(prod.currentQuantity, 20);
        expect(prod.buyingPrice, closeTo(150.0, 1e-9));

        // Purchase 3 zero-cost free stock: 5 @ 0 -> (20*150 + 5*0) / 25 = 120
        await purchaseRepo.addPurchase(
          Purchase(
            supplierName: 'General Supplier',
            invoiceNo: 'PO-3',
            totalAmount: 0,
            paidAmount: 0,
            dueAmount: 0,
            items: [
              PurchaseItem(
                productId: pid,
                productName: 'Screen Cleaner',
                quantity: 5,
                grossUnitCost: 0,
                costPrice: 0,
                subtotal: 0,
              ),
            ],
          ),
        );
        prod = (await productRepo.getProductById(pid))!;
        expect(prod.currentQuantity, 25);
        expect(prod.buyingPrice, closeTo(120.0, 1e-9));

        // Historical purchase records stay completely immutable
        final allPos = await purchaseRepo.getAllPurchases();
        final byInv = {for (final po in allPos) po.invoiceNo: po};
        expect(byInv['PO-1']!.items.first.costPrice, closeTo(100.0, 1e-9));
        expect(byInv['PO-2']!.items.first.grossUnitCost, closeTo(220.0, 1e-9));
        expect(byInv['PO-2']!.items.first.discountAmount, closeTo(200.0, 1e-9));
        expect(byInv['PO-2']!.items.first.costPrice, closeTo(200.0, 1e-9));
        expect(byInv['PO-3']!.items.first.costPrice, closeTo(0.0, 1e-9));
      },
    );
  });

  // ===========================================================================
  // 3. Variant Stock Isolation, Validation & Edit Compatibility
  // ===========================================================================
  group('Stage B — Variant Stock Isolation, Validation & Edit Preservation', () {
    test(
      'Variant purchase updates ONLY selected variant WAC & stock, preserves parent buyingPrice, and rejects cross-product/missing variants',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final purchaseRepo = PurchaseRepository();

        final p1Id = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'USB-C Cable',
            category: 'USB Cables',
            buyingPrice: 100.0,
            sellingPrice: 300.0,
            currentQuantity: 15,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: '1m Black',
              stockQuantity: 10,
              buyingPrice: 100.0,
            ),
            SellableProductVariant(
              variantLabel: '2m Red',
              stockQuantity: 5,
              buyingPrice: 250.0,
              priceAdjustment: 100.0,
            ),
          ],
        );

        final p2Id = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Other Adapter',
            category: 'Chargers & Adapters',
            buyingPrice: 500.0,
            sellingPrice: 900.0,
            currentQuantity: 4,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: '30W',
              stockQuantity: 4,
              buyingPrice: 500.0,
            ),
          ],
        );

        final p1Variants = await compatRepo.getVariantsForProduct(p1Id);
        final v1m = p1Variants[0];
        final v2m = p1Variants[1];
        final p2Variant = (await compatRepo.getVariantsForProduct(p2Id)).first;

        // Purchase 10 units of v1m at gross 220 with flat discount 200 -> net 200
        // v1m WAC = (10*100 + 10*200) / 20 = 150.0
        await purchaseRepo.addPurchase(
          Purchase(
            supplierName: 'Cable House',
            invoiceNo: 'PO-VAR-1',
            totalAmount: 2000,
            paidAmount: 2000,
            dueAmount: 0,
            items: [
              PurchaseItem(
                productId: p1Id,
                variantId: v1m.id,
                variantLabel: v1m.variantLabel,
                productName: 'USB-C Cable',
                quantity: 10,
                grossUnitCost: 220,
                discountAmount: 200,
                costPrice: 200,
                subtotal: 2000,
              ),
            ],
          ),
        );

        final afterVars = await compatRepo.getVariantsForProduct(p1Id);
        final afterV1 = afterVars.firstWhere((v) => v.id == v1m.id);
        final afterV2 = afterVars.firstWhere((v) => v.id == v2m.id);
        final afterP1 = (await productRepo.getProductById(p1Id))!;

        expect(afterV1.stockQuantity, 20);
        expect(afterV1.buyingPrice, closeTo(150.0, 1e-9));
        // Unrelated variant untouched
        expect(afterV2.stockQuantity, 5);
        expect(afterV2.buyingPrice, closeTo(250.0, 1e-9));
        // Parent base buying_price NOT overwritten; parent stock synced to 25
        expect(afterP1.buyingPrice, closeTo(100.0, 1e-9));
        expect(afterP1.currentQuantity, 25);

        // Editing product & variant details via saveProductWithDetails MUST
        // preserve both variant IDs and accumulated WAC (even if caller omits buyingPrice)
        afterP1.name = 'USB-C Braided Cable';
        await productRepo.saveProductWithDetails(
          product: afterP1,
          deviceModelIds: const [],
          variants: [
            SellableProductVariant(
              id: afterV1.id,
              productId: p1Id,
              variantLabel: '1m Matte Black',
              stockQuantity: afterV1.stockQuantity,
              // buyingPrice intentionally null to verify preservation
            ),
            afterV2,
            // Brand-new variant should inherit parent base buyingPrice (100.0)
            const SellableProductVariant(
              variantLabel: '3m Blue',
              stockQuantity: 2,
            ),
          ],
        );

        final afterEditVars = await compatRepo.getVariantsForProduct(p1Id);
        expect(afterEditVars, hasLength(3));
        expect(
          afterEditVars.firstWhere((v) => v.id == v1m.id).buyingPrice,
          closeTo(150.0, 1e-9),
        );
        expect(
          afterEditVars.firstWhere((v) => v.id == v2m.id).buyingPrice,
          closeTo(250.0, 1e-9),
        );
        expect(
          afterEditVars
              .firstWhere((v) => v.variantLabel == '3m Blue')
              .buyingPrice,
          closeTo(100.0, 1e-9),
        );

        // Missing variantId on variant product rejected
        await expectLater(
          purchaseRepo.addPurchase(
            Purchase(
              supplierName: 'Cable House',
              invoiceNo: 'PO-BAD-1',
              totalAmount: 200,
              paidAmount: 200,
              dueAmount: 0,
              items: [
                PurchaseItem(
                  productId: p1Id,
                  productName: 'USB-C Braided Cable',
                  quantity: 1,
                  costPrice: 200,
                  subtotal: 200,
                ),
              ],
            ),
          ),
          throwsArgumentError,
        );

        // Cross-product variantId rejected
        await expectLater(
          purchaseRepo.addPurchase(
            Purchase(
              supplierName: 'Cable House',
              invoiceNo: 'PO-BAD-2',
              totalAmount: 200,
              paidAmount: 200,
              dueAmount: 0,
              items: [
                PurchaseItem(
                  productId: p1Id,
                  variantId: p2Variant.id,
                  productName: 'USB-C Braided Cable',
                  quantity: 1,
                  costPrice: 200,
                  subtotal: 200,
                ),
              ],
            ),
          ),
          throwsStateError,
        );

        // Paid > total rejected
        await expectLater(
          purchaseRepo.addPurchase(
            Purchase(
              supplierName: 'Cable House',
              invoiceNo: 'PO-BAD-3',
              totalAmount: 200,
              paidAmount: 250,
              dueAmount: 0,
              items: [
                PurchaseItem(
                  productId: p1Id,
                  variantId: v1m.id,
                  productName: 'USB-C Braided Cable',
                  quantity: 1,
                  costPrice: 200,
                  subtotal: 200,
                ),
              ],
            ),
          ),
          throwsArgumentError,
        );

        // Nonexistent supplier rejected
        await expectLater(
          purchaseRepo.addPurchase(
            Purchase(
              supplierId: 99999,
              supplierName: 'Ghost Supplier',
              invoiceNo: 'PO-BAD-4',
              totalAmount: 200,
              paidAmount: 0,
              dueAmount: 200,
              items: [
                PurchaseItem(
                  productId: p1Id,
                  variantId: v1m.id,
                  productName: 'USB-C Braided Cable',
                  quantity: 1,
                  costPrice: 200,
                  subtotal: 200,
                ),
              ],
            ),
          ),
          throwsStateError,
        );
      },
    );

    test(
      'Variant purchase handles negative existing variant stock without corrupting WAC and preserves legacy parent stock delta',
      () async {
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final purchaseRepo = PurchaseRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Legacy Drift Item',
            buyingPrice: 80.0,
            sellingPrice: 200.0,
            currentQuantity: 12, // Intentional legacy offset vs variant sum
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: 'Standard',
              stockQuantity: 0,
              buyingPrice: 90.0,
            ),
          ],
        );
        final vId = (await compatRepo.getVariantsForProduct(pid)).first.id!;
        // Seed simulated legacy parent stock drift and negative variant stock
        // via raw SQL (new product creation derives parent stock from variants)
        await db.rawUpdate(
          'UPDATE products SET current_quantity = 12 WHERE id = ?',
          [pid],
        );
        await db.rawUpdate(
          'UPDATE product_variants SET stock_quantity = -2 WHERE id = ?',
          [vId],
        );

        await purchaseRepo.addPurchase(
          Purchase(
            supplierName: 'Vendor',
            invoiceNo: 'PO-NEG-1',
            totalAmount: 1000,
            paidAmount: 1000,
            dueAmount: 0,
            items: [
              PurchaseItem(
                productId: pid,
                variantId: vId,
                productName: 'Legacy Drift Item',
                quantity: 10,
                costPrice: 100.0,
                subtotal: 1000,
              ),
            ],
          ),
        );

        final vAfter = (await compatRepo.getVariantsForProduct(pid)).first;
        final pAfter = (await productRepo.getProductById(pid))!;
        // Existing qty <= 0 -> new WAC = new net unit cost (100.0)
        expect(vAfter.buyingPrice, closeTo(100.0, 1e-9));
        expect(vAfter.stockQuantity, 8); // -2 + 10
        // Legacy parent quantity updated by delta (+10) without clobbering
        expect(pAfter.currentQuantity, 22);
      },
    );
  });

  // ===========================================================================
  // 4. Atomicity & Rollback Tests
  // ===========================================================================
  group('Stage B/C — Atomic Transaction Rollback Guarantees', () {
    test(
      'Purchase insert failure rolls back variant stock & WAC; variant update failure rolls back purchase insert; outer executor works without nested transactions',
      () async {
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final supplierRepo = SupplierRepository();
        final purchaseRepo = PurchaseRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'GaN Charger',
            buyingPrice: 1000.0,
            sellingPrice: 1800.0,
            currentQuantity: 5,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: '65W Black',
              stockQuantity: 5,
              buyingPrice: 1000.0,
            ),
          ],
        );
        final vId = (await compatRepo.getVariantsForProduct(pid)).first.id!;
        final supId = await supplierRepo.addSupplier(
          Supplier(name: 'Power Corp', balance: 400.0),
        );

        // 1. Trigger failure on INSERT INTO purchases
        await db.execute('''
          CREATE TRIGGER fail_purchase_insert
          BEFORE INSERT ON purchases
          BEGIN
            SELECT RAISE(ABORT, 'simulated_purchase_insert_failure');
          END;
        ''');

        await expectLater(
          purchaseRepo.addPurchase(
            Purchase(
              supplierId: supId,
              supplierName: 'Power Corp',
              invoiceNo: 'PO-FAIL-1',
              totalAmount: 6000,
              paidAmount: 0,
              dueAmount: 6000,
              items: [
                PurchaseItem(
                  productId: pid,
                  variantId: vId,
                  productName: 'GaN Charger',
                  quantity: 5,
                  costPrice: 1200,
                  subtotal: 6000,
                ),
              ],
            ),
          ),
          throwsA(isA<DatabaseException>()),
        );

        expect(await purchaseRepo.getAllPurchases(), isEmpty);
        final vAfterFail1 = (await compatRepo.getVariantsForProduct(pid)).first;
        expect(vAfterFail1.stockQuantity, 5);
        expect(vAfterFail1.buyingPrice, closeTo(1000.0, 1e-9));
        expect((await productRepo.getProductById(pid))!.currentQuantity, 5);
        expect((await supplierRepo.getSupplierById(supId))!.balance, 400.0);

        await db.execute('DROP TRIGGER fail_purchase_insert');

        // 2. Trigger failure on UPDATE product_variants
        await db.execute('''
          CREATE TRIGGER fail_variant_update
          BEFORE UPDATE ON product_variants
          BEGIN
            SELECT RAISE(ABORT, 'simulated_variant_update_failure');
          END;
        ''');

        await expectLater(
          purchaseRepo.addPurchase(
            Purchase(
              supplierId: supId,
              supplierName: 'Power Corp',
              invoiceNo: 'PO-FAIL-2',
              totalAmount: 6000,
              paidAmount: 0,
              dueAmount: 6000,
              items: [
                PurchaseItem(
                  productId: pid,
                  variantId: vId,
                  productName: 'GaN Charger',
                  quantity: 5,
                  costPrice: 1200,
                  subtotal: 6000,
                ),
              ],
            ),
          ),
          throwsA(isA<DatabaseException>()),
        );

        expect(await purchaseRepo.getAllPurchases(), isEmpty);
        expect((await productRepo.getProductById(pid))!.currentQuantity, 5);
        expect((await supplierRepo.getSupplierById(supId))!.balance, 400.0);
        await db.execute('DROP TRIGGER fail_variant_update');

        // 3. Outer transaction executor executes without opening nested transaction
        await db.transaction((outerTxn) async {
          await purchaseRepo.addPurchase(
            Purchase(
              supplierId: supId,
              supplierName: 'Power Corp',
              invoiceNo: 'PO-OUTER-TXN',
              totalAmount: 6000,
              paidAmount: 1000,
              dueAmount: 5000,
              items: [
                PurchaseItem(
                  productId: pid,
                  variantId: vId,
                  productName: 'GaN Charger',
                  quantity: 5,
                  costPrice: 1200,
                  subtotal: 6000,
                ),
              ],
            ),
            executor: outerTxn,
          );
        });

        final vAfterOuter = (await compatRepo.getVariantsForProduct(pid)).first;
        expect(vAfterOuter.stockQuantity, 10);
        expect(vAfterOuter.buyingPrice, closeTo(1100.0, 1e-9));
        expect((await supplierRepo.getSupplierById(supId))!.balance, 5400.0);
      },
    );
  });

  // ===========================================================================
  // 5. Purchase Return & Supplier Payable Protection Tests
  // ===========================================================================
  group('Stage C — Variant-Aware Purchase Returns & Supplier Payable Safety', () {
    test(
      'Cash-paid purchase return protects unrelated supplier payable, records pending refund/credit, deducts variant stock, keeps WAC unchanged, and blocks duplicate returns',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final supplierRepo = SupplierRepository();
        final purchaseRepo = PurchaseRepository();

        // Supplier already has 10,000 unrelated payable from an earlier credit order
        final supId = await supplierRepo.addSupplier(
          Supplier(name: 'Alpha Distributors', balance: 10000.0),
        );

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Earbuds Pro',
            buyingPrice: 1500.0,
            sellingPrice: 2800.0,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: 'Matte Black',
              stockQuantity: 10,
              buyingPrice: 1500.0,
            ),
          ],
        );
        final vId = (await compatRepo.getVariantsForProduct(pid)).first.id!;

        // Cash-paid PO for 10 units @ 2000 (total 20,000, paid 20,000, due 0)
        // New WAC = (10*1500 + 10*2000)/20 = 1750.0; supplier balance stays 10,000
        final item = PurchaseItem(
          productId: pid,
          variantId: vId,
          variantLabel: 'Matte Black',
          productName: 'Earbuds Pro',
          quantity: 10,
          grossUnitCost: 2000,
          costPrice: 2000,
          subtotal: 20000,
        );
        final poId = await purchaseRepo.addPurchase(
          Purchase(
            supplierId: supId,
            supplierName: 'Alpha Distributors',
            invoiceNo: 'PO-CASH-1',
            totalAmount: 20000,
            paidAmount: 20000,
            dueAmount: 0,
            paymentStatus: 'Paid',
            paymentMethod: 'Cash',
            items: [item],
          ),
        );

        expect((await supplierRepo.getSupplierById(supId))!.balance, 10000.0);
        expect(
          (await compatRepo.getVariantsForProduct(pid)).first.buyingPrice,
          closeTo(1750.0, 1e-9),
        );

        // Return full Cash-paid PO
        final ret = PurchaseReturn(
          purchaseId: poId,
          supplierId: supId,
          supplierName: 'Alpha Distributors',
          totalAmount: 20000,
          reason: 'Defective batch',
        );
        await purchaseRepo.addPurchaseReturn(ret, [item]);

        // 1. Unrelated supplier payable MUST remain 10,000 (NOT reduced!)
        expect((await supplierRepo.getSupplierById(supId))!.balance, 10000.0);

        // 2. Variant stock deducted to 10, parent stock deducted to 10, WAC UNCHANGED at 1750.0
        final vAfter = (await compatRepo.getVariantsForProduct(pid)).first;
        expect(vAfter.stockQuantity, 10);
        expect(vAfter.buyingPrice, closeTo(1750.0, 1e-9));
        expect((await productRepo.getProductById(pid))!.currentQuantity, 10);

        // 3. Return record stores items_json, payableReduced=0, pendingRefundAmount=20000
        final savedReturns = await purchaseRepo.getAllPurchaseReturns();
        expect(savedReturns, hasLength(1));
        expect(savedReturns.first.payableReduced, closeTo(0.0, 1e-9));
        expect(savedReturns.first.pendingRefundAmount, closeTo(20000.0, 1e-9));
        expect(savedReturns.first.returnedItems, hasLength(1));
        expect(savedReturns.first.returnedItems.first.variantId, vId);
        expect(savedReturns.first.returnedItems.first.quantity, 10);

        // 4. Duplicate return MUST be blocked
        await expectLater(
          purchaseRepo.addPurchaseReturn(
            PurchaseReturn(
              purchaseId: poId,
              supplierId: supId,
              supplierName: 'Alpha Distributors',
              totalAmount: 20000,
              reason: 'Duplicate attempt',
            ),
            [item],
          ),
          throwsArgumentError,
        );
      },
    );

    test(
      'Partial-paid purchase return caps payable reduction at attributable due, records paid portion as pending refund, and blocks over-return or insufficient-stock return',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final supplierRepo = SupplierRepository();
        final purchaseRepo = PurchaseRepository();

        final supId = await supplierRepo.addSupplier(
          Supplier(name: 'Beta Supply', balance: 500.0), // unrelated opening due
        );
        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'HDMI Hub',
            buyingPrice: 1000.0,
            sellingPrice: 1600.0,
            currentQuantity: 0,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: '7-in-1',
              stockQuantity: 0,
              buyingPrice: 1000.0,
            ),
          ],
        );
        final vId = (await compatRepo.getVariantsForProduct(pid)).first.id!;

        final item = PurchaseItem(
          productId: pid,
          variantId: vId,
          variantLabel: '7-in-1',
          productName: 'HDMI Hub',
          quantity: 10,
          costPrice: 1000,
          subtotal: 10000,
        );
        // Total 10,000: Paid 4,000, Due 6,000 -> supplier balance becomes 6,500
        final poId = await purchaseRepo.addPurchase(
          Purchase(
            supplierId: supId,
            supplierName: 'Beta Supply',
            invoiceNo: 'PO-PART-1',
            totalAmount: 10000,
            paidAmount: 4000,
            dueAmount: 6000,
            paymentStatus: 'Partial',
            items: [item],
          ),
        );
        expect((await supplierRepo.getSupplierById(supId))!.balance, 6500.0);

        // Attempt to return 11 units (exceeds purchased 10) -> rejected
        await expectLater(
          purchaseRepo.addPurchaseReturn(
            PurchaseReturn(
              purchaseId: poId,
              supplierId: supId,
              supplierName: 'Beta Supply',
              totalAmount: 10000,
            ),
            [item.copyWith(quantity: 11)],
          ),
          throwsArgumentError,
        );

        // Return full 10 units -> payableReduced=6000 (supplier balance returns
        // to exact opening 500!), pendingRefundAmount=4000
        await purchaseRepo.addPurchaseReturn(
          PurchaseReturn(
            purchaseId: poId,
            supplierId: supId,
            supplierName: 'Beta Supply',
            totalAmount: 10000,
          ),
          [item],
        );

        expect((await supplierRepo.getSupplierById(supId))!.balance, 500.0);
        final returns = await purchaseRepo.getAllPurchaseReturns();
        expect(returns.first.payableReduced, closeTo(6000.0, 1e-9));
        expect(returns.first.pendingRefundAmount, closeTo(4000.0, 1e-9));
        expect(
          (await compatRepo.getVariantsForProduct(pid)).first.stockQuantity,
          0,
        );

        // Test insufficient-stock return: buy 5, sell 3 via SaleRepository, then
        // try returning all 5 -> MUST throw StateError & roll back cleanly!
        final po2Item = item.copyWith(quantity: 5, subtotal: 5000);
        final po2Id = await purchaseRepo.addPurchase(
          Purchase(
            supplierId: supId,
            supplierName: 'Beta Supply',
            invoiceNo: 'PO-PART-2',
            totalAmount: 5000,
            paidAmount: 0,
            dueAmount: 5000,
            paymentStatus: 'Due',
            items: [po2Item],
          ),
        );
        await SaleRepository().addSale(
          Sale(
            invoiceNo: 'INV-SELL-3',
            productId: pid,
            productName: 'HDMI Hub (7-in-1)',
            quantity: 3,
            unitPrice: 1600,
            buyingPrice: 1000,
            totalAmount: 4800,
            paidAmount: 4800,
            dueAmount: 0,
            profit: 1800,
            itemsJson: CartItem.encodeList([
              CartItem(
                productId: pid,
                variantId: vId,
                variantLabel: '7-in-1',
                productName: 'HDMI Hub',
                unitPrice: 1600,
                buyingPrice: 1000,
                quantity: 3,
                maxStock: 5,
              ),
            ]),
          ),
        );

        await expectLater(
          purchaseRepo.addPurchaseReturn(
            PurchaseReturn(
              purchaseId: po2Id,
              supplierId: supId,
              supplierName: 'Beta Supply',
              totalAmount: 5000,
            ),
            [po2Item],
          ),
          throwsStateError,
        );
        // Stock remains 2 and supplier balance remains 5,500
        expect(
          (await compatRepo.getVariantsForProduct(pid)).first.stockQuantity,
          2,
        );
        expect((await supplierRepo.getSupplierById(supId))!.balance, 5500.0);
      },
    );
  });

  // ===========================================================================
  // 6. Inventory Valuation & Historical Sales Snapshot Tests
  // ===========================================================================
  group('Stage D — Inventory Valuation & Historical Sale Immutability', () {
    test(
      'Inventory valuation sums variant WACs + simple product costs without double-counting and historical sales snapshots stay unchanged',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final purchaseRepo = PurchaseRepository();
        final saleRepo = SaleRepository();

        // Variant product: parent base cost 100, parent qty 15,
        // Variant A: 10 @ 150 (= 1500), Variant B: 5 @ 400 (= 2000) -> total 3500
        final varProdId = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Smart Cable',
            category: 'USB Cables',
            brand: 'Anker',
            buyingPrice: 100.0,
            sellingPrice: 500.0,
            currentQuantity: 15,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: '1m',
              stockQuantity: 10,
              buyingPrice: 150.0,
            ),
            SellableProductVariant(
              variantLabel: '3m',
              stockQuantity: 5,
              buyingPrice: 400.0,
              priceAdjustment: 200.0,
            ),
          ],
        );

        // Simple product: 8 @ 75 (= 600)
        await productRepo.addProduct(
          Product(
            name: 'Lens Cloth',
            category: 'Accessories',
            brand: 'Generic',
            buyingPrice: 75.0,
            sellingPrice: 150.0,
            currentQuantity: 8,
          ),
        );

        // Expected total inventory cost = 1500 + 2000 + 600 = 4100
        // (NOT double-counting parent 15*100 = 1500!)
        final sqlValuation = await productRepo.getTotalStockValue();
        expect(sqlValuation, closeTo(4100.0, 1e-9));

        final products = await productRepo.getAllProducts();
        final variantsMap = await compatRepo.getVariantsMapForAllProducts();
        final analytics = DashboardAnalytics.compute(
          preset: DashboardDatePreset.last30Days,
          products: products,
          lowStockProducts: const [],
          managedCategories: const [],
          sales: const [],
          purchases: const [],
          purchaseReturns: const [],
          udhaarCustomers: const [],
          suppliers: const [],
          inventoryCostValue: sqlValuation,
          inventoryRetailValue: 0,
          totalReceivables: 0,
          totalPayables: 0,
          variantsMap: variantsMap,
        );
        final cableCat = analytics.categoryStock.firstWhere(
          (c) => c.categoryName == 'USB Cables',
        );
        expect(cableCat.costValue, closeTo(3500.0, 1e-9));
        final ankerBrand = analytics.brandPerformance.firstWhere(
          (b) => b.brand == 'Anker',
        );
        expect(ankerBrand.stockValue, closeTo(3500.0, 1e-9));

        // Record a historical sale of Variant B (buyingPrice = 400, unitPrice = 700, qty = 2)
        final vB = variantsMap[varProdId]!.firstWhere(
          (v) => v.variantLabel == '3m',
        );
        await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-HIST-1',
            productId: varProdId,
            productName: 'Smart Cable (3m)',
            quantity: 2,
            unitPrice: 700,
            buyingPrice: 400,
            totalAmount: 1400,
            paidAmount: 1400,
            dueAmount: 0,
            profit: 600,
            itemsJson: CartItem.encodeList([
              CartItem(
                productId: varProdId,
                variantId: vB.id,
                variantLabel: '3m',
                productName: 'Smart Cable',
                unitPrice: 700,
                buyingPrice: 400,
                quantity: 2,
                maxStock: 5,
              ),
            ]),
          ),
        );

        // Subsequent purchase changes Variant B's WAC: (3*400 + 7*600)/10 = 540
        await purchaseRepo.addPurchase(
          Purchase(
            supplierName: 'Vendor',
            invoiceNo: 'PO-LATER-1',
            totalAmount: 4200,
            paidAmount: 4200,
            dueAmount: 0,
            items: [
              PurchaseItem(
                productId: varProdId,
                variantId: vB.id,
                variantLabel: '3m',
                productName: 'Smart Cable',
                quantity: 7,
                costPrice: 600,
                subtotal: 4200,
              ),
            ],
          ),
        );

        // Verify historical sale still retains buyingPrice=400 & profit=600
        final sales = await saleRepo.getAllSales();
        expect(sales, hasLength(1));
        expect(sales.first.buyingPrice, closeTo(400.0, 1e-9));
        expect(sales.first.profit, closeTo(600.0, 1e-9));
        expect(sales.first.cartItems.first.buyingPrice, closeTo(400.0, 1e-9));
      },
    );
  });

  // ===========================================================================
  // 7. Widget Tests — PurchasesScreen Dialog & PosScreen Variant Costing
  // ===========================================================================
  group('Stage B/D — Widget Tests (PurchasesScreen & PosScreen)', () {
    testWidgets(
      'PurchasesScreen requires variant selection for variant products, preserves decimal cost, and computes WAC atomically',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();

        final pid = (await tester.runAsync(
          () => productRepo.saveProductWithDetails(
            product: Product(
              name: 'Fast Cable',
              category: 'USB Cables',
              buyingPrice: 100.5,
              sellingPrice: 300.0,
              currentQuantity: 10,
            ),
            deviceModelIds: const [],
            variants: const [
              SellableProductVariant(
                variantLabel: '1m Black',
                stockQuantity: 6,
                buyingPrice: 100.5,
              ),
              SellableProductVariant(
                variantLabel: '2m White',
                stockQuantity: 4,
                buyingPrice: 180.25,
              ),
            ],
          ),
        ))!;
        final variants = (await tester.runAsync(
          () => compatRepo.getVariantsForProduct(pid),
        ))!;
        final v2m = variants.firstWhere((v) => v.variantLabel == '2m White');

        await tester.pumpWidget(const MaterialApp(home: PurchasesScreen()));
        await _pumpUntil(
          tester,
          () => find.text('New Purchase').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Open New Purchase dialog
        await tester.tap(find.text('New Purchase').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Variant dropdown MUST appear for variant product
        expect(find.text('Variant *'), findsOneWidget);

        // Trying to save without choosing variant shows validation error
        await tester.tap(find.text('Save Purchase'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.text('Please select a product variant to purchase.'),
          findsOneWidget,
        );

        // Select '2m White' variant
        final variantDropdown = find.byType(
          DropdownButtonFormField<SellableProductVariant?>,
        );
        await tester.ensureVisible(variantDropdown);
        await tester.pump();
        await tester.tap(variantDropdown);
        await tester.pump(const Duration(milliseconds: 350));
        final v2mOption = find.textContaining('2m White').last;
        await tester.ensureVisible(v2mOption);
        await tester.pump();
        await tester.tap(v2mOption);
        await tester.pump(const Duration(milliseconds: 350));

        // Cost price field MUST prefill '180.25' (NOT truncated to '180'!)
        final qtyField = find.widgetWithText(TextField, 'Quantity *');
        final priceField = find.widgetWithText(TextField, 'Purchase Price *');
        final discField = find.widgetWithText(TextField, 'Discount (Optional)');
        expect(tester.widget<TextField>(priceField).controller?.text, '180.25');

        // Enter qty=4, price=220.25, discount=80 -> net unit cost = (4*220.25 - 80)/4 = 200.25
        await tester.enterText(qtyField, '4');
        await tester.enterText(priceField, '220.25');
        await tester.enterText(discField, '80');
        await tester.pump();

        // Save purchase and wait until dialog closes and _loadData refreshes
        await tester.tap(find.text('Save Purchase'));
        await _pumpUntil(
          tester,
          () =>
              find.byType(AlertDialog).evaluate().isEmpty &&
              find.text('No Purchases Recorded Yet').evaluate().isEmpty,
        );
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();

        // Verify DB: 2m White had 4 @ 180.25, bought 4 @ 200.25 -> 8 @ 190.25
        final afterVars = (await tester.runAsync(
          () => compatRepo.getVariantsForProduct(pid),
        ))!;
        final afterV2m = afterVars.firstWhere((v) => v.id == v2m.id);
        final afterV1m = afterVars.firstWhere((v) => v.id != v2m.id);
        expect(afterV2m.stockQuantity, 8);
        expect(afterV2m.buyingPrice, closeTo(190.25, 1e-9));
        // Unrelated variant untouched
        expect(afterV1m.stockQuantity, 6);
        expect(afterV1m.buyingPrice, closeTo(100.5, 1e-9));
      },
    );

    testWidgets(
      'PosScreen uses variant WAC for cart costing, profit, and COGS snapshot when completing a sale',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final productRepo = ProductRepository();
        final saleRepo = SaleRepository();

        // Parent buyingPrice = 100, but 2m variant WAC = 420, selling = 500 + 200 = 700
        await tester.runAsync(
          () => productRepo.saveProductWithDetails(
            product: Product(
              name: 'Pro Cable',
              category: 'USB Cables',
              buyingPrice: 100.0,
              sellingPrice: 500.0,
              currentQuantity: 10,
            ),
            deviceModelIds: const [],
            variants: const [
              SellableProductVariant(
                variantLabel: '1m Basic',
                stockQuantity: 5,
                buyingPrice: 120.0,
                priceAdjustment: 0.0,
              ),
              SellableProductVariant(
                variantLabel: '2m Heavy',
                barcode: 'BC-2M-HEAVY',
                stockQuantity: 5,
                buyingPrice: 420.0,
                priceAdjustment: 200.0,
              ),
            ],
          ),
        );

        await tester.pumpWidget(const MaterialApp(home: PosScreen()));
        await _pumpUntil(
          tester,
          () => find.text('Pro Cable').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Scan exact variant barcode so 2m Heavy is added directly to cart
        final scanField = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.hintText?.toLowerCase().contains('barcode') ??
                  false),
        );
        expect(scanField, findsOneWidget);
        await tester.enterText(scanField, 'BC-2M-HEAVY');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _pumpUntil(
          tester,
          () =>
              find.text('Clear').evaluate().isNotEmpty &&
              find.textContaining('2m Heavy').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Trigger checkout via F9 shortcut
        await tester.sendKeyEvent(LogicalKeyboardKey.f9);
        await tester.pump();

        // Poll SQLite via runAsync until sale record is persisted
        List<Sale> sales = [];
        for (int i = 0; i < 80; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          sales = (await tester.runAsync(() => saleRepo.getAllSales())) ?? [];
          if (sales.isNotEmpty) break;
        }

        // Wait briefly for checkout success dialog and dismiss cleanly if displayed
        await _pumpUntil(
          tester,
          () => find.text('New Sale').evaluate().isNotEmpty,
          maxAttempts: 20,
        );
        if (find.text('New Sale').evaluate().isNotEmpty) {
          await tester.tap(find.text('New Sale'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          await tester.pump();
        }

        expect(sales, hasLength(1));
        final sale = sales.first;
        // Variant selling price = 700, variant WAC = 420 -> profit = 280 (NOT 600!)
        expect(sale.unitPrice, closeTo(700.0, 1e-9));
        expect(sale.buyingPrice, closeTo(420.0, 1e-9));
        expect(sale.profit, closeTo(280.0, 1e-9));
        expect(sale.cartItems, hasLength(1));
        expect(sale.cartItems.first.buyingPrice, closeTo(420.0, 1e-9));
        expect(sale.cartItems.first.profit, closeTo(280.0, 1e-9));
      },
    );

    testWidgets(
      'PosScreen uses parent buyingPrice for simple products (no variants)',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final productRepo = ProductRepository();
        final saleRepo = SaleRepository();

        await tester.runAsync(
          () => productRepo.addProduct(
            Product(
              name: 'Simple Stand',
              barcode: 'BC-SIMPLE-1',
              category: 'Mobile Stands',
              buyingPrice: 240.5,
              sellingPrice: 500.0,
              currentQuantity: 8,
            ),
          ),
        );

        await tester.pumpWidget(const MaterialApp(home: PosScreen()));
        await _pumpUntil(
          tester,
          () => find.text('Simple Stand').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 200));

        final scanField = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.hintText?.toLowerCase().contains('barcode') ??
                  false),
        );
        await tester.enterText(scanField, 'BC-SIMPLE-1');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _pumpUntil(
          tester,
          () => find.text('Clear').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 200));

        await tester.sendKeyEvent(LogicalKeyboardKey.f9);
        await tester.pump();

        List<Sale> sales = [];
        for (int i = 0; i < 80; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          sales = (await tester.runAsync(() => saleRepo.getAllSales())) ?? [];
          if (sales.isNotEmpty) break;
        }

        await _pumpUntil(
          tester,
          () => find.text('New Sale').evaluate().isNotEmpty,
          maxAttempts: 20,
        );
        if (find.text('New Sale').evaluate().isNotEmpty) {
          await tester.tap(find.text('New Sale'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          await tester.pump();
        }

        expect(sales, hasLength(1));
        expect(sales.first.buyingPrice, closeTo(240.5, 1e-9));
        expect(sales.first.profit, closeTo(259.5, 1e-9));
      },
    );
  });
}
