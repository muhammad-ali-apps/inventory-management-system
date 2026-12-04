import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory/database/compatibility_repository.dart';
import 'package:inventory/database/customer_repository.dart';
import 'package:inventory/database/database_helper.dart';
import 'package:inventory/database/product_repository.dart';
import 'package:inventory/database/purchase_repository.dart';
import 'package:inventory/database/sale_repository.dart';
import 'package:inventory/database/supplier_repository.dart';
import 'package:inventory/models/cart_item_model.dart';
import 'package:inventory/models/compatibility_models.dart';
import 'package:inventory/models/customer_model.dart';
import 'package:inventory/models/product_model.dart';
import 'package:inventory/models/purchase_model.dart';
import 'package:inventory/models/sale_model.dart';
import 'package:inventory/models/sale_return_model.dart';
import 'package:inventory/models/supplier_model.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    await DatabaseHelper.closeAndResetForTesting();
  });

  group('Phase 1 — Database Integrity Foundation', () {
    test(
      'AUD-012: Concurrent DatabaseHelper().database calls share one init Future',
      () async {
        await DatabaseHelper.configureForTesting(
          databasePath: inMemoryDatabasePath,
        );

        final helper = DatabaseHelper();
        final dbs = await Future.wait(
          List.generate(15, (_) => helper.database),
        );

        final first = dbs.first;
        for (final db in dbs) {
          expect(identical(db, first), isTrue);
          expect(db.isOpen, isTrue);
        }

        // Default reference data seeded exactly once
        final catRows = await first.rawQuery(
          'SELECT COUNT(*) AS cnt FROM accessory_categories',
        );
        final brandRows = await first.rawQuery(
          'SELECT COUNT(*) AS cnt FROM device_brands',
        );
        final catCount = (catRows.first['cnt'] as num?)?.toInt();
        final brandCount = (brandRows.first['cnt'] as num?)?.toInt();
        expect(catCount, 16);
        expect(brandCount, 15);
      },
    );

    test(
      'AUD-008 & AUD-036: PRAGMA foreign_keys is ON, FKs enforced, indexes created, no supplier_payments table',
      () async {
        await DatabaseHelper.configureForTesting(
          databasePath: inMemoryDatabasePath,
        );
        final helper = DatabaseHelper();
        final db = await helper.database;

        // 1. Foreign keys enabled & clean
        expect(await helper.isForeignKeysEnabled(), isTrue);
        expect(await helper.runForeignKeyCheck(), isEmpty);

        // 2. supplier_payments must NOT exist in Phase 1
        final supPayTable = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='supplier_payments'",
        );
        expect(supPayTable, isEmpty);

        // 3. Verify custom indexes exist
        final indexRows = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='index' AND name LIKE 'idx_%'",
        );
        final indexNames = indexRows.map((r) => r['name'] as String).toSet();
        expect(
          indexNames,
          containsAll(<String>[
            'idx_products_barcode',
            'idx_products_sku',
            'idx_product_variants_product_id',
            'idx_product_variants_barcode',
            'idx_sales_sale_date',
            'idx_sales_customer_id',
            'idx_sales_product_id',
            'idx_sales_is_returned',
            'idx_sale_returns_sale_id',
            'idx_customer_payments_customer_id',
            'idx_purchases_supplier_id',
            'idx_purchases_date',
            'idx_purchase_returns_purchase_id',
            'idx_investments_date',
            'idx_investments_type',
          ]),
        );

        // 4. Invalid FK inserts must fail
        await expectLater(
          db.insert('customer_payments', {
            'customer_id': 99999,
            'amount': 500.0,
            'payment_method': 'Cash',
            'payment_date': DateTime.now().toIso8601String(),
          }),
          throwsA(isA<DatabaseException>()),
        );

        await expectLater(
          db.insert('sales', {
            'product_id': 99999,
            'product_name': 'Ghost',
            'quantity': 1,
            'unit_price': 100.0,
            'total_amount': 100.0,
            'sale_date': DateTime.now().toIso8601String(),
          }),
          throwsA(isA<DatabaseException>()),
        );

        await expectLater(
          db.insert('sale_returns', {
            'sale_id': 99999,
            'total_refund': 100.0,
            'return_date': DateTime.now().toIso8601String(),
          }),
          throwsA(isA<DatabaseException>()),
        );

        await expectLater(
          db.insert('purchase_returns', {
            'purchase_id': 99999,
            'supplier_id': 99999,
            'total_amount': 200.0,
            'return_date': DateTime.now().toIso8601String(),
          }),
          throwsA(isA<DatabaseException>()),
        );
      },
    );

    test(
      'AUD-007: SaleRepository.addSale rolls back completely if stock update fails',
      () async {
        await DatabaseHelper.configureForTesting(
          databasePath: inMemoryDatabasePath,
        );
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final customerRepo = CustomerRepository();
        final compatRepo = CompatibilityRepository();
        final saleRepo = SaleRepository();

        final productId = await productRepo.addProduct(
          Product(
            name: 'USB-C Charger',
            buyingPrice: 500,
            sellingPrice: 800,
            currentQuantity: 10,
          ),
        );
        await compatRepo.saveProductVariants(productId, [
          SellableProductVariant(
            productId: productId,
            variantLabel: '20W Black',
            stockQuantity: 10,
          ),
        ]);
        final variants = await compatRepo.getVariantsForProduct(productId);
        final variantId = variants.first.id!;

        final customerId = await customerRepo.addCustomer(
          Customer(name: 'Ali', outstandingBalance: 100, totalSpent: 200),
        );

        // Simulate failure during step 3 (product stock update)
        await db.execute('''
          CREATE TRIGGER fail_product_update
          BEFORE UPDATE ON products
          BEGIN
            SELECT RAISE(ABORT, 'simulated_product_update_failure');
          END;
        ''');

        final sale = Sale(
          invoiceNo: 'INV-TEST-001',
          customerId: customerId,
          productId: productId,
          productName: 'USB-C Charger',
          quantity: 2,
          unitPrice: 800,
          buyingPrice: 500,
          totalAmount: 1600,
          paidAmount: 600,
          dueAmount: 1000,
          profit: 600,
          paymentStatus: 'Partial',
          itemsJson: CartItem.encodeList([
            CartItem(
              productId: productId,
              variantId: variantId,
              variantLabel: '20W Black',
              productName: 'USB-C Charger',
              unitPrice: 800,
              buyingPrice: 500,
              quantity: 2,
              maxStock: 10,
            ),
          ]),
        );

        await expectLater(
          saleRepo.addSale(sale),
          throwsA(isA<DatabaseException>()),
        );

        // Verify ALL steps rolled back cleanly
        expect(await saleRepo.getAllSales(), isEmpty);
        final customerAfter = await customerRepo.getCustomerById(customerId);
        expect(customerAfter!.outstandingBalance, 100);
        expect(customerAfter.totalSpent, 200);
        final variantsAfter = await compatRepo.getVariantsForProduct(productId);
        expect(variantsAfter.first.stockQuantity, 10);
        final productAfter = await productRepo.getProductById(productId);
        expect(productAfter!.currentQuantity, 10);
      },
    );

    test(
      'AUD-007: SaleRepository.addSaleReturn rolls back completely on failure',
      () async {
        await DatabaseHelper.configureForTesting(
          databasePath: inMemoryDatabasePath,
        );
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final customerRepo = CustomerRepository();
        final saleRepo = SaleRepository();

        final productId = await productRepo.addProduct(
          Product(
            name: 'Cable',
            buyingPrice: 100,
            sellingPrice: 200,
            currentQuantity: 10,
          ),
        );
        final customerId = await customerRepo.addCustomer(
          Customer(name: 'Sara', outstandingBalance: 0, totalSpent: 0),
        );
        final cartItem = CartItem(
          productId: productId,
          productName: 'Cable',
          unitPrice: 200,
          buyingPrice: 100,
          quantity: 3,
          maxStock: 10,
        );
        final saleId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-RET-1',
            customerId: customerId,
            productId: productId,
            productName: 'Cable',
            quantity: 3,
            unitPrice: 200,
            buyingPrice: 100,
            totalAmount: 600,
            paidAmount: 0,
            dueAmount: 600,
            profit: 300,
            paymentStatus: 'Udhaar',
            itemsJson: CartItem.encodeList([cartItem]),
          ),
        );

        // Fail on customer balance adjustment (last step of addSaleReturn)
        await db.execute('''
          CREATE TRIGGER fail_customer_update
          BEFORE UPDATE ON customers
          BEGIN
            SELECT RAISE(ABORT, 'simulated_customer_failure');
          END;
        ''');

        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleId,
              invoiceNo: 'INV-RET-1',
              customerName: 'Sara',
              totalRefund: 600,
            ),
            [cartItem],
            customerBalanceDeduct: 600,
          ),
          throwsA(isA<DatabaseException>()),
        );

        // Verify full rollback: no return row, sale not marked returned, stock still 7
        expect(await saleRepo.getAllSaleReturns(), isEmpty);
        final sales = await saleRepo.getAllSales();
        expect(sales.first.isReturned, 0);
        final prod = await productRepo.getProductById(productId);
        expect(prod!.currentQuantity, 7);
        final cust = await customerRepo.getCustomerById(customerId);
        expect(cust!.outstandingBalance, 600);
      },
    );

    test(
      'AUD-007: PurchaseRepository.addPurchase & addPurchaseReturn roll back on failure',
      () async {
        await DatabaseHelper.configureForTesting(
          databasePath: inMemoryDatabasePath,
        );
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final supplierRepo = SupplierRepository();
        final purchaseRepo = PurchaseRepository();

        final productId = await productRepo.addProduct(
          Product(
            name: 'Power Bank',
            buyingPrice: 1000,
            sellingPrice: 1500,
            currentQuantity: 5,
          ),
        );
        final supplierId = await supplierRepo.addSupplier(
          Supplier(name: 'Tech Distributors', balance: 500),
        );

        // Fail supplier balance update during addPurchase
        await db.execute('''
          CREATE TRIGGER fail_supplier_update
          BEFORE UPDATE ON suppliers
          BEGIN
            SELECT RAISE(ABORT, 'simulated_supplier_failure');
          END;
        ''');

        final poItem = PurchaseItem(
          productId: productId,
          productName: 'Power Bank',
          quantity: 10,
          costPrice: 1100,
          subtotal: 11000,
        );

        await expectLater(
          purchaseRepo.addPurchase(
            Purchase(
              supplierId: supplierId,
              supplierName: 'Tech Distributors',
              invoiceNo: 'PO-001',
              totalAmount: 11000,
              paidAmount: 1000,
              dueAmount: 10000,
              paymentStatus: 'Partial',
              items: [poItem],
            ),
          ),
          throwsA(isA<DatabaseException>()),
        );

        expect(await purchaseRepo.getAllPurchases(), isEmpty);
        final prodAfterFailedPo = await productRepo.getProductById(productId);
        expect(prodAfterFailedPo!.currentQuantity, 5);
        expect(prodAfterFailedPo.buyingPrice, 1000);
        final supAfterFailedPo = await supplierRepo.getSupplierById(supplierId);
        expect(supAfterFailedPo!.balance, 500);

        // Now remove trigger, commit purchase, then test addPurchaseReturn rollback
        await db.execute('DROP TRIGGER fail_supplier_update');
        final poId = await purchaseRepo.addPurchase(
          Purchase(
            supplierId: supplierId,
            supplierName: 'Tech Distributors',
            invoiceNo: 'PO-001',
            totalAmount: 11000,
            paidAmount: 1000,
            dueAmount: 10000,
            paymentStatus: 'Partial',
            items: [poItem],
          ),
        );
        expect((await productRepo.getProductById(productId))!.currentQuantity, 15);
        expect((await supplierRepo.getSupplierById(supplierId))!.balance, 10500);

        await db.execute('''
          CREATE TRIGGER fail_supplier_return_update
          BEFORE UPDATE ON suppliers
          BEGIN
            SELECT RAISE(ABORT, 'simulated_supplier_return_failure');
          END;
        ''');

        await expectLater(
          purchaseRepo.addPurchaseReturn(
            PurchaseReturn(
              purchaseId: poId,
              supplierId: supplierId,
              supplierName: 'Tech Distributors',
              totalAmount: 11000,
            ),
            [poItem],
          ),
          throwsA(isA<DatabaseException>()),
        );

        expect(await purchaseRepo.getAllPurchaseReturns(), isEmpty);
        expect((await productRepo.getProductById(productId))!.currentQuantity, 15);
        expect((await supplierRepo.getSupplierById(supplierId))!.balance, 10500);
      },
    );

    test(
      'AUD-007: CustomerRepository.recordPayment & ProductRepository.deleteProduct roll back on failure',
      () async {
        await DatabaseHelper.configureForTesting(
          databasePath: inMemoryDatabasePath,
        );
        final db = await DatabaseHelper().database;
        final customerRepo = CustomerRepository();
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final saleRepo = SaleRepository();

        // 1. CustomerRepository.recordPayment rollback
        final customerId = await customerRepo.addCustomer(
          Customer(name: 'Bilal', outstandingBalance: 1000),
        );
        await db.execute('''
          CREATE TRIGGER fail_cust_pay_update
          BEFORE UPDATE ON customers
          BEGIN
            SELECT RAISE(ABORT, 'simulated_payment_failure');
          END;
        ''');

        await expectLater(
          customerRepo.recordPayment(
            CustomerPayment(customerId: customerId, amount: 400),
          ),
          throwsA(isA<DatabaseException>()),
        );

        expect(await customerRepo.getCustomerPayments(customerId), isEmpty);
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          1000,
        );
        await db.execute('DROP TRIGGER fail_cust_pay_update');

        // 2. ProductRepository.deleteProduct rollback when FK prevents deleting product
        final productId = await productRepo.addProduct(
          Product(
            name: 'Headset',
            buyingPrice: 400,
            sellingPrice: 700,
            currentQuantity: 5,
          ),
        );
        await compatRepo.saveProductVariants(productId, [
          SellableProductVariant(
            productId: productId,
            variantLabel: 'White',
            stockQuantity: 5,
          ),
        ]);
        final models = await compatRepo.getDeviceModels();
        await compatRepo.setProductCompatibility(productId, [models.first.id!]);

        // Reference product in sales so DELETE FROM products violates FK
        await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-LOCK-1',
            productId: productId,
            productName: 'Headset',
            quantity: 1,
            unitPrice: 700,
            buyingPrice: 400,
            totalAmount: 700,
            profit: 300,
            itemsJson: CartItem.encodeList([
              CartItem(
                productId: productId,
                productName: 'Headset',
                unitPrice: 700,
                buyingPrice: 400,
                quantity: 1,
                maxStock: 5,
              ),
            ]),
          ),
        );

        await expectLater(
          productRepo.deleteProduct(productId),
          throwsA(isA<DatabaseException>()),
        );

        // Variants & compatibility MUST still exist because deleteProduct rolled back
        expect(await productRepo.getProductById(productId), isNotNull);
        expect(await compatRepo.getVariantsForProduct(productId), hasLength(1));
        expect(await compatRepo.getModelsForProduct(productId), hasLength(1));
      },
    );

    test(
      'AUD-007: CompatibilityRepository.renameProductBrand & deleteProductBrandSafely roll back on failure',
      () async {
        await DatabaseHelper.configureForTesting(
          databasePath: inMemoryDatabasePath,
        );
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();

        await compatRepo.addProductBrand('Anker');
        final productId = await productRepo.addProduct(
          Product(
            name: 'Anker Cable',
            brand: 'Anker',
            buyingPrice: 200,
            sellingPrice: 400,
            currentQuantity: 4,
          ),
        );

        await db.execute('''
          CREATE TRIGGER fail_settings_write
          BEFORE INSERT ON app_settings
          BEGIN
            SELECT RAISE(ABORT, 'simulated_settings_failure');
          END;
        ''');

        await expectLater(
          compatRepo.renameProductBrand(oldName: 'Anker', newName: 'Anker Pro'),
          throwsA(isA<DatabaseException>()),
        );
        expect((await productRepo.getProductById(productId))!.brand, 'Anker');

        await expectLater(
          compatRepo.deleteProductBrandSafely(brandName: 'Anker'),
          throwsA(isA<DatabaseException>()),
        );
        expect((await productRepo.getProductById(productId))!.brand, 'Anker');
      },
    );

    test(
      'AUD-024: Incremental migration from v5/v6 to v7 preserves all existing data, adds missing columns & indexes safely',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'ims_migration_test_',
        );
        final tempDbPath = p.join(tempDir.path, 'legacy_v6.db');

        try {
          // Create a legacy v5 database missing several columns & all custom indexes
          final legacyDb = await databaseFactory.openDatabase(
            tempDbPath,
            options: OpenDatabaseOptions(
              version: 5,
              singleInstance: false,
              onCreate: (db, version) async {
                await db.execute('''
                  CREATE TABLE products(
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    name TEXT NOT NULL,
                    barcode TEXT,
                    category TEXT,
                    current_quantity INTEGER DEFAULT 0,
                    min_stock_level INTEGER DEFAULT 5,
                    max_stock_level INTEGER DEFAULT 100,
                    buying_price REAL NOT NULL,
                    selling_price REAL NOT NULL,
                    description TEXT,
                    created_at TEXT,
                    updated_at TEXT
                  )
                ''');
                await db.execute('''
                  CREATE TABLE sales(
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    product_id INTEGER,
                    product_name TEXT,
                    quantity INTEGER,
                    unit_price REAL,
                    total_amount REAL,
                    profit REAL DEFAULT 0,
                    sale_date TEXT,
                    customer_name TEXT
                  )
                ''');
                await db.execute('''
                  CREATE TABLE customers(
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    name TEXT NOT NULL,
                    phone TEXT,
                    email TEXT,
                    address TEXT,
                    outstanding_balance REAL DEFAULT 0,
                    total_spent REAL DEFAULT 0,
                    created_at TEXT
                  )
                ''');

                await db.insert('products', {
                  'name': 'Legacy Cover',
                  'category': 'Mobile Covers',
                  'current_quantity': 12,
                  'buying_price': 150.0,
                  'selling_price': 350.0,
                });
                await db.insert('customers', {
                  'name': 'Legacy Buyer',
                  'outstanding_balance': 350.0,
                  'total_spent': 700.0,
                });
                await db.insert('sales', {
                  'product_id': 1,
                  'product_name': 'Legacy Cover',
                  'quantity': 2,
                  'unit_price': 350.0,
                  'total_amount': 700.0,
                  'profit': 400.0,
                  'sale_date': '2026-01-15T10:00:00.000',
                  'customer_name': 'Legacy Buyer',
                });
              },
            ),
          );
          await legacyDb.close();

          // Open through DatabaseHelper (triggers safe v5 -> v7 upgrade)
          await DatabaseHelper.configureForTesting(databasePath: tempDbPath);
          final helper = DatabaseHelper();
          final upgradedDb = await helper.database;

          // Verify schema version upgraded to 7 and FKs active
          final verRows = await upgradedDb.rawQuery('PRAGMA user_version');
          expect(verRows.first.values.first, DatabaseHelper.schemaVersion);
          expect(await helper.isForeignKeysEnabled(), isTrue);
          expect(await helper.runForeignKeyCheck(), isEmpty);

          // Verify ALL legacy records preserved unmodified
          final products = await upgradedDb.query('products');
          expect(products, hasLength(1));
          expect(products.first['name'], 'Legacy Cover');
          expect(products.first['buying_price'], 150.0);
          expect(products.first['unit'], 'Pcs');
          expect(products.first['device_type'], 'universal');

          final sales = await upgradedDb.query('sales');
          expect(sales, hasLength(1));
          expect(sales.first['total_amount'], 700.0);
          expect(sales.first['profit'], 400.0);
          expect(sales.first['payment_method'], 'Cash');
          expect(sales.first['payment_status'], 'Paid');
          expect(sales.first['is_returned'], 0);

          final customers = await upgradedDb.query('customers');
          expect(customers, hasLength(1));
          expect(customers.first['outstanding_balance'], 350.0);
          expect(customers.first['total_spent'], 700.0);

          // Verify indexes were added during migration
          final idxRows = await upgradedDb.rawQuery(
            "SELECT name FROM sqlite_master WHERE type='index' AND name LIKE 'idx_%'",
          );
          expect(idxRows.length, greaterThanOrEqualTo(26));

          // Verify resetAllData works cleanly with PRAGMA foreign_keys = ON
          await helper.resetAllData();
          expect(await upgradedDb.query('sales'), isEmpty);
          expect(await upgradedDb.query('products'), isEmpty);
          expect(await upgradedDb.query('accessory_categories'), hasLength(16));
          expect(await upgradedDb.query('device_brands'), hasLength(15));
        } finally {
          await DatabaseHelper.closeAndResetForTesting();
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        }
      },
    );
  });
}
