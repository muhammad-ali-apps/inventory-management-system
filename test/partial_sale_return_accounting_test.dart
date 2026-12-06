import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory/database/compatibility_repository.dart';
import 'package:inventory/database/customer_repository.dart';
import 'package:inventory/database/database_helper.dart';
import 'package:inventory/database/product_repository.dart';
import 'package:inventory/database/purchase_repository.dart';
import 'package:inventory/database/sale_repository.dart';
import 'package:inventory/models/cart_item_model.dart';
import 'package:inventory/models/compatibility_models.dart';
import 'package:inventory/models/customer_model.dart';
import 'package:inventory/models/product_model.dart';
import 'package:inventory/models/purchase_model.dart';
import 'package:inventory/models/sale_model.dart';
import 'package:inventory/models/sale_return_model.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ims_schema_v9_test_');
    final tempDbPath = p.join(tempDir.path, 'v9_isolated.db');
    await DatabaseHelper.configureForTesting(databasePath: tempDbPath);
  });

  tearDown(() async {
    await DatabaseHelper.closeAndResetForTesting();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Schema v8 -> v9 Migration & Legacy NULL Semantics', () {
    test(
      'Upgrades v8 database to v9 additively, preserves legacy NULL values without fabrication, and is idempotent',
      () async {
        await DatabaseHelper.closeAndResetForTesting();
        final v8Path = p.join(tempDir.path, 'legacy_v8.db');

        // Build an authentic schema v8 database with legacy sale & return rows
        final v8Db = await databaseFactory.openDatabase(
          v8Path,
          options: OpenDatabaseOptions(
            version: 8,
            singleInstance: false,
            onCreate: (db, version) async {
              await db.execute('''
                CREATE TABLE products(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  name TEXT NOT NULL,
                  sku TEXT, barcode TEXT, category TEXT, brand TEXT,
                  unit TEXT DEFAULT 'Pcs',
                  current_quantity INTEGER DEFAULT 0,
                  min_stock_level INTEGER DEFAULT 5,
                  max_stock_level INTEGER DEFAULT 100,
                  buying_price REAL NOT NULL,
                  selling_price REAL NOT NULL,
                  image_path TEXT, variants_json TEXT, description TEXT,
                  device_type TEXT DEFAULT 'universal',
                  specifications_json TEXT, created_at TEXT, updated_at TEXT
                )
              ''');
              await db.execute('''
                CREATE TABLE product_variants(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  product_id INTEGER NOT NULL,
                  variant_label TEXT NOT NULL,
                  color TEXT, connector_type TEXT, cable_length TEXT,
                  wattage TEXT, other_option TEXT, sku TEXT, barcode TEXT,
                  stock_quantity INTEGER DEFAULT 0,
                  price_adjustment REAL DEFAULT 0,
                  buying_price REAL NOT NULL DEFAULT 0,
                  FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
                )
              ''');
              await db.execute('''
                CREATE TABLE customers(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  name TEXT NOT NULL, phone TEXT, email TEXT, address TEXT,
                  outstanding_balance REAL DEFAULT 0,
                  total_spent REAL DEFAULT 0,
                  created_at TEXT
                )
              ''');
              await db.execute('''
                CREATE TABLE sales(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  invoice_no TEXT, customer_id INTEGER, product_id INTEGER,
                  product_name TEXT, quantity INTEGER, unit_price REAL,
                  buying_price REAL DEFAULT 0, subtotal REAL DEFAULT 0,
                  discount REAL DEFAULT 0, tax REAL DEFAULT 0,
                  total_amount REAL, paid_amount REAL DEFAULT 0,
                  due_amount REAL DEFAULT 0, profit REAL DEFAULT 0,
                  payment_method TEXT DEFAULT 'Cash',
                  payment_status TEXT DEFAULT 'Paid',
                  sale_date TEXT, customer_name TEXT, customer_phone TEXT,
                  customer_address TEXT, items_json TEXT,
                  is_returned INTEGER DEFAULT 0,
                  FOREIGN KEY (product_id) REFERENCES products(id),
                  FOREIGN KEY (customer_id) REFERENCES customers(id)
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
              await db.execute('''
                CREATE TABLE customer_payments(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  customer_id INTEGER NOT NULL,
                  amount REAL NOT NULL,
                  payment_method TEXT DEFAULT 'Cash',
                  payment_date TEXT NOT NULL,
                  notes TEXT, created_at TEXT,
                  FOREIGN KEY (customer_id) REFERENCES customers(id)
                )
              ''');
              await db.execute('''
                CREATE TABLE purchase_returns(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  purchase_id INTEGER, supplier_id INTEGER, supplier_name TEXT,
                  total_amount REAL NOT NULL,
                  payable_reduced REAL NOT NULL DEFAULT 0,
                  pending_refund_amount REAL NOT NULL DEFAULT 0,
                  return_date TEXT NOT NULL, reason TEXT, items_json TEXT
                )
              ''');
              await db.execute('''
                CREATE TABLE app_settings(key TEXT PRIMARY KEY, value TEXT)
              ''');
            },
          ),
        );

        await v8Db.insert('products', {
          'id': 1,
          'name': 'Legacy Charger',
          'buying_price': 200.0,
          'selling_price': 400.0,
          'current_quantity': 10,
        });
        await v8Db.insert('customers', {
          'id': 1,
          'name': 'Legacy Customer',
          'outstanding_balance': 800.0,
          'total_spent': 1200.0,
        });
        final saleItemsJson = CartItem.encodeList([
          CartItem(
            productId: 1,
            productName: 'Legacy Charger',
            unitPrice: 400.0,
            buyingPrice: 200.0,
            quantity: 3,
            maxStock: 10,
          ),
        ]);
        await v8Db.insert('sales', {
          'id': 10,
          'invoice_no': 'INV-LEG-10',
          'customer_id': 1,
          'product_id': 1,
          'product_name': 'Legacy Charger',
          'quantity': 3,
          'unit_price': 400.0,
          'buying_price': 200.0,
          'subtotal': 1200.0,
          'total_amount': 1200.0,
          'paid_amount': 400.0,
          'due_amount': 800.0,
          'profit': 600.0,
          'payment_status': 'Partial',
          'sale_date': DateTime(2026, 1, 10).toIso8601String(),
          'customer_name': 'Legacy Customer',
          'items_json': saleItemsJson,
          'is_returned': 0,
        });
        await v8Db.insert('sale_returns', {
          'id': 20,
          'sale_id': 10,
          'invoice_no': 'INV-LEG-10',
          'customer_name': 'Legacy Customer',
          'total_refund': 0.0,
          'return_date': DateTime(2026, 1, 11).toIso8601String(),
          'reason': 'Legacy partial return',
          'items_json': CartItem.encodeList([
            CartItem(
              productId: 1,
              productName: 'Legacy Charger',
              unitPrice: 400.0,
              buyingPrice: 200.0,
              quantity: 1,
              maxStock: 10,
            ),
          ]),
        });
        await v8Db.close();

        // Open with DatabaseHelper -> upgrades v8 -> v9
        await DatabaseHelper.configureForTesting(databasePath: v8Path);
        final helper = DatabaseHelper();
        final db = await helper.database;

        final ver = (await db.rawQuery('PRAGMA user_version'))
            .first
            .values
            .first;
        expect(ver, 9);
        expect(await helper.runForeignKeyCheck(), isEmpty);

        // Verify new columns exist and legacy row retains NULL (not fabricated 0.0)
        final rawRows = await db.query(
          'sale_returns',
          where: 'id = ?',
          whereArgs: [20],
        );
        expect(rawRows, hasLength(1));
        expect(rawRows.first['balance_deducted'], isNull);
        expect(rawRows.first['returned_cogs'], isNull);

        final saleRepo = SaleRepository();
        final returns = await saleRepo.getAllSaleReturns();
        expect(returns, hasLength(1));
        expect(returns.first.balanceDeducted, isNull);
        expect(returns.first.returnedCogs, isNull);
        expect(returns.first.hasKnownBalanceDeduction, isFalse);
        expect(returns.first.hasKnownReturnedCogs, isFalse);

        // Legacy ambiguity flag MUST be true and block automatic balance deduction
        // and automatic invoice payment
        final summary = await saleRepo.getSaleReturnSummary(10);
        expect(summary.hasUnknownLegacyBalanceDeduction, isTrue);

        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: 10,
              invoiceNo: 'INV-LEG-10',
              customerName: 'Legacy Customer',
              totalRefund: 0,
            ),
            [
              CartItem(
                productId: 1,
                productName: 'Legacy Charger',
                unitPrice: 400.0,
                buyingPrice: 200.0,
                quantity: 1,
                maxStock: 10,
              ),
            ],
            customerBalanceDeduct: 400,
          ),
          throwsStateError,
        );

        final legacySale = (await saleRepo.getAllSales()).first;
        await expectLater(
          saleRepo.recordInvoicePayment(
            sale: legacySale,
            amount: 400,
            paymentMethod: 'Cash',
          ),
          throwsStateError,
        );

        // Reopen database -> idempotent, legacy NULLs preserved
        await DatabaseHelper.closeAndResetForTesting();
        await DatabaseHelper.configureForTesting(databasePath: v8Path);
        final reopened = await DatabaseHelper().database;
        final rawAgain = await reopened.query(
          'sale_returns',
          where: 'id = ?',
          whereArgs: [20],
        );
        expect(rawAgain.first['balance_deducted'], isNull);
        expect(rawAgain.first['returned_cogs'], isNull);
      },
    );
  });

  group('Cumulative Partial-Return Accounting & Policy 1 Enforcement', () {
    test(
      'Multiple partial returns track cumulative D_rem, protect unrelated customer invoice debt, and persist explicit 0.0 vs positive balance_deducted',
      () async {
        final productRepo = ProductRepository();
        final customerRepo = CustomerRepository();
        final saleRepo = SaleRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Fast Charger',
            category: 'Chargers',
            buyingPrice: 300,
            sellingPrice: 500,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [],
        );

        final customerId = await customerRepo.addCustomer(
          Customer(name: 'Tariq', outstandingBalance: 0, totalSpent: 0),
        );

        // Unrelated Invoice A: Rs 500 unpaid credit
        final itemA = CartItem(
          productId: pid,
          productName: 'Fast Charger',
          unitPrice: 500,
          buyingPrice: 300,
          quantity: 1,
          maxStock: 10,
        );
        await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-A',
            customerId: customerId,
            productId: pid,
            productName: 'Fast Charger',
            quantity: 1,
            unitPrice: 500,
            buyingPrice: 300,
            totalAmount: 500,
            paidAmount: 0,
            dueAmount: 500,
            profit: 200,
            paymentStatus: 'Udhaar',
            itemsJson: CartItem.encodeList([itemA]),
          ),
        );

        // Invoice B: 2 units @ 500 = 1000 unpaid credit (customer total balance = 1500)
        final itemB = CartItem(
          productId: pid,
          productName: 'Fast Charger',
          unitPrice: 500,
          buyingPrice: 300,
          quantity: 2,
          maxStock: 9,
        );
        final saleBId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-B',
            customerId: customerId,
            productId: pid,
            productName: 'Fast Charger',
            quantity: 2,
            unitPrice: 500,
            buyingPrice: 300,
            totalAmount: 1000,
            paidAmount: 0,
            dueAmount: 1000,
            profit: 400,
            paymentStatus: 'Udhaar',
            itemsJson: CartItem.encodeList([itemB]),
          ),
        );
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(1500, 1e-6),
        );

        // Partial Return #1 on Invoice B: 1 unit, balance_deducted = 500, cash = 0
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleBId,
            invoiceNo: 'INV-B',
            customerName: 'Tariq',
            totalRefund: 0,
            reason: 'First partial return',
          ),
          [itemB.copyWith(quantity: 1)],
          customerBalanceDeduct: 500,
        );

        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(1000, 1e-6),
        );
        final sum1 = await saleRepo.getSaleReturnSummary(saleBId);
        expect(sum1.priorBalanceDeducted, closeTo(500, 1e-6));
        expect(sum1.remainingAttributableDue, closeTo(500, 1e-6));
        expect(sum1.remainingPaidRefundable, closeTo(0, 1e-6));
        expect(sum1.remainingReturnableValue, closeTo(500, 1e-6));

        // Partial Return #2 attempting to deduct 1000 (full original due) MUST FAIL
        // so unrelated Invoice A (500) can NEVER be erased!
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleBId,
              invoiceNo: 'INV-B',
              customerName: 'Tariq',
              totalRefund: 0,
            ),
            [itemB.copyWith(quantity: 1)],
            customerBalanceDeduct: 1000,
          ),
          throwsArgumentError,
        );
        // Rollback verified: balance still 1000, stock still 8, only 1 return row
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(1000, 1e-6),
        );
        expect((await productRepo.getProductById(pid))!.currentQuantity, 8);
        expect(await saleRepo.getAllSaleReturns(), hasLength(1));

        // Valid Partial Return #2: deduct remaining 500 attributable due
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleBId,
            invoiceNo: 'INV-B',
            customerName: 'Tariq',
            totalRefund: 0,
            reason: 'Second partial return',
          ),
          [itemB.copyWith(quantity: 1)],
          customerBalanceDeduct: 500,
        );

        // Unrelated Invoice A balance (500) is preserved to the exact rupee!
        final custAfter = (await customerRepo.getCustomerById(customerId))!;
        expect(custAfter.outstandingBalance, closeTo(500, 1e-6));
        expect(custAfter.totalSpent, closeTo(500, 1e-6));

        final returns = await saleRepo.getAllSaleReturns();
        expect(returns, hasLength(2));
        for (final r in returns) {
          expect(r.balanceDeducted, closeTo(500, 1e-6));
          expect(r.returnedCogs, closeTo(300, 1e-6));
        }
      },
    );

    test(
      'Policy 1: Cash refund ceiling C_max = P_rem is enforced strictly and unaffected by unrelated Khata payments',
      () async {
        final productRepo = ProductRepository();
        final customerRepo = CustomerRepository();
        final saleRepo = SaleRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'USB Hub',
            category: 'Hubs',
            buyingPrice: 400,
            sellingPrice: 1000,
            currentQuantity: 5,
          ),
          deviceModelIds: const [],
          variants: const [],
        );
        final customerId = await customerRepo.addCustomer(
          Customer(name: 'Hina', outstandingBalance: 0, totalSpent: 0),
        );

        // Partial sale: total 1000, paid 400, due 600
        final item = CartItem(
          productId: pid,
          productName: 'USB Hub',
          unitPrice: 1000,
          buyingPrice: 400,
          quantity: 1,
          maxStock: 5,
        );
        final saleId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-POL1',
            customerId: customerId,
            productId: pid,
            productName: 'USB Hub',
            quantity: 1,
            unitPrice: 1000,
            buyingPrice: 400,
            totalAmount: 1000,
            paidAmount: 400,
            dueAmount: 600,
            profit: 600,
            paymentStatus: 'Partial',
            itemsJson: CartItem.encodeList([item]),
          ),
        );

        // Invoice-independent Khata payment of 300 reduces aggregate balance
        // from 600 -> 300 WITHOUT changing invoice paid_amount (400)
        await customerRepo.recordPayment(
          CustomerPayment(
            customerId: customerId,
            amount: 300,
            paymentMethod: 'Cash',
            notes: 'General Khata payment',
          ),
        );
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(300, 1e-6),
        );

        // 1. Policy 1: Cash refund of 500 (> P_rem = 400) MUST BE REJECTED
        //    even though Khata payment was recorded!
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleId,
              invoiceNo: 'INV-POL1',
              customerName: 'Hina',
              totalRefund: 500,
            ),
            [item],
            customerBalanceDeduct: 0,
          ),
          throwsArgumentError,
        );

        // 2. Balance deduction of 600 (> live customer balance 300) MUST BE
        //    REJECTED rather than silently flooring balance to 0!
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleId,
              invoiceNo: 'INV-POL1',
              customerName: 'Hina',
              totalRefund: 400,
            ),
            [item],
            customerBalanceDeduct: 600,
          ),
          throwsStateError,
        );

        // 3. Valid return within P_rem (400) and liveBalance (300) succeeds
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleId,
            invoiceNo: 'INV-POL1',
            customerName: 'Hina',
            totalRefund: 400,
          ),
          [item],
          customerBalanceDeduct: 300,
        );
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(0, 1e-6),
        );
      },
    );

    test(
      'Enforces combined economic limit (cash + balance <= V_rem + 0.01) and persists explicit 0.0 balance_deducted on cash returns',
      () async {
        final productRepo = ProductRepository();
        final customerRepo = CustomerRepository();
        final saleRepo = SaleRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Power Cable',
            category: 'Cables',
            buyingPrice: 100,
            sellingPrice: 250,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [],
        );
        final customerId = await customerRepo.addCustomer(
          Customer(name: 'Sana', outstandingBalance: 0, totalSpent: 0),
        );

        // Paid 300, Due 200, Total 500 (2 units @ 250)
        final item = CartItem(
          productId: pid,
          productName: 'Power Cable',
          unitPrice: 250,
          buyingPrice: 100,
          quantity: 2,
          maxStock: 10,
        );
        final saleId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-COMB',
            customerId: customerId,
            productId: pid,
            productName: 'Power Cable',
            quantity: 2,
            unitPrice: 250,
            buyingPrice: 100,
            totalAmount: 500,
            paidAmount: 300,
            dueAmount: 200,
            profit: 300,
            paymentStatus: 'Partial',
            itemsJson: CartItem.encodeList([item]),
          ),
        );

        // Return #1: cash = 200, balance = 0 (persisted as explicit 0.0, NOT null)
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleId,
            invoiceNo: 'INV-COMB',
            customerName: 'Sana',
            totalRefund: 200,
          ),
          [item.copyWith(quantity: 1)],
          customerBalanceDeduct: 0,
        );

        final ret1 = (await saleRepo.getAllSaleReturns()).first;
        expect(ret1.balanceDeducted, isNotNull);
        expect(ret1.balanceDeducted, 0.0);
        expect(ret1.hasKnownBalanceDeduction, isTrue);

        // Remaining: V_rem = 300, P_rem = 100, D_rem = 200
        // Attempting combined 100 + 201 = 301 (> V_rem + 0.01) MUST FAIL
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleId,
              invoiceNo: 'INV-COMB',
              customerName: 'Sana',
              totalRefund: 100,
            ),
            [item.copyWith(quantity: 1)],
            customerBalanceDeduct: 201,
          ),
          throwsArgumentError,
        );

        // Walk-in sale rejects non-zero balance deduction
        final walkInId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-WALKIN',
            productId: pid,
            productName: 'Power Cable',
            quantity: 1,
            unitPrice: 250,
            buyingPrice: 100,
            totalAmount: 250,
            paidAmount: 250,
            dueAmount: 0,
            profit: 150,
            itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
          ),
        );
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: walkInId,
              invoiceNo: 'INV-WALKIN',
              customerName: 'Walk-in Customer',
              totalRefund: 0,
            ),
            [item.copyWith(quantity: 1)],
            customerBalanceDeduct: 50,
          ),
          throwsArgumentError,
        );
      },
    );
  });

  group('Invoice Payment Reconciliation After Partial Returns', () {
    test(
      'recordInvoicePayment accounts for prior partial-return balance deductions, prevents overpayment, and blocks payments after due is cleared',
      () async {
        final productRepo = ProductRepository();
        final customerRepo = CustomerRepository();
        final saleRepo = SaleRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'BT Speaker',
            category: 'Audio',
            buyingPrice: 600,
            sellingPrice: 1000,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [],
        );
        final customerId = await customerRepo.addCustomer(
          Customer(name: 'Zain', outstandingBalance: 0, totalSpent: 0),
        );

        // Unrelated Invoice A (300 due) + Invoice B (2000 due, 2 units)
        final itemA = CartItem(
          productId: pid,
          productName: 'BT Speaker',
          unitPrice: 300,
          buyingPrice: 200,
          quantity: 1,
          maxStock: 10,
        );
        await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-PAY-A',
            customerId: customerId,
            productId: pid,
            productName: 'BT Speaker',
            quantity: 1,
            unitPrice: 300,
            buyingPrice: 200,
            totalAmount: 300,
            paidAmount: 0,
            dueAmount: 300,
            profit: 100,
            paymentStatus: 'Udhaar',
            itemsJson: CartItem.encodeList([itemA]),
          ),
        );

        final itemB = CartItem(
          productId: pid,
          productName: 'BT Speaker',
          unitPrice: 1000,
          buyingPrice: 600,
          quantity: 2,
          maxStock: 9,
        );
        final saleBId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-PAY-B',
            customerId: customerId,
            productId: pid,
            productName: 'BT Speaker',
            quantity: 2,
            unitPrice: 1000,
            buyingPrice: 600,
            totalAmount: 2000,
            paidAmount: 0,
            dueAmount: 2000,
            profit: 800,
            paymentStatus: 'Udhaar',
            itemsJson: CartItem.encodeList([itemB]),
          ),
        );
        // Customer balance = 2300

        // Partial return of 1 unit offsets 1000 of Invoice B's due -> D_rem = 1000, balance = 1300
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleBId,
            invoiceNo: 'INV-PAY-B',
            customerName: 'Zain',
            totalRefund: 0,
          ),
          [itemB.copyWith(quantity: 1)],
          customerBalanceDeduct: 1000,
        );

        final saleB = (await saleRepo.getAllSales()).firstWhere(
          (s) => s.id == saleBId,
        );

        // Attempting to pay 1200 (> remaining attributable due 1000) MUST FAIL
        await expectLater(
          saleRepo.recordInvoicePayment(
            sale: saleB,
            amount: 1200,
            paymentMethod: 'Cash',
          ),
          throwsArgumentError,
        );
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(1300, 1e-6),
        );

        // Pay 600 -> D_rem = 400, status = Partial, customer balance = 700
        await saleRepo.recordInvoicePayment(
          sale: saleB,
          amount: 600,
          paymentMethod: 'Cash',
        );
        final afterFirstPay = (await saleRepo.getAllSales()).firstWhere(
          (s) => s.id == saleBId,
        );
        expect(afterFirstPay.paidAmount, closeTo(600, 1e-6));
        expect(afterFirstPay.paymentStatus, 'Partial');
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(700, 1e-6),
        );

        // Pay final remaining 400 -> D_rem = 0, status = Paid, customer balance = 300 (Invoice A intact!)
        await saleRepo.recordInvoicePayment(
          sale: afterFirstPay,
          amount: 400,
          paymentMethod: 'Bank',
        );
        final afterFullPay = (await saleRepo.getAllSales()).firstWhere(
          (s) => s.id == saleBId,
        );
        expect(afterFullPay.paidAmount, closeTo(1000, 1e-6));
        expect(afterFullPay.paymentStatus, 'Paid');
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(300, 1e-6),
        );

        // Paying again after remaining attributable due is cleared MUST FAIL
        await expectLater(
          saleRepo.recordInvoicePayment(
            sale: afterFullPay,
            amount: 50,
            paymentMethod: 'Cash',
          ),
          throwsStateError,
        );

        // Subsequent return of the remaining 1 unit can refund up to P_rem = 1000 cash,
        // and D_rem = 0 (so balance deduction is strictly 0!)
        final finalSummary = await saleRepo.getSaleReturnSummary(saleBId);
        expect(finalSummary.remainingAttributableDue, closeTo(0, 1e-6));
        expect(finalSummary.remainingPaidRefundable, closeTo(1000, 1e-6));
        expect(finalSummary.remainingReturnableValue, closeTo(1000, 1e-6));
      },
    );
  });

  group('Returned COGS Historical WAC Snapshots & Unknown Cost Handling', () {
    test(
      'Persists returned_cogs strictly from original sale WAC snapshot even after live variant WAC changes',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final purchaseRepo = PurchaseRepository();
        final saleRepo = SaleRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'PD Cable',
            category: 'Cables',
            buyingPrice: 100,
            sellingPrice: 600,
            currentQuantity: 5,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: '2m 100W',
              stockQuantity: 5,
              buyingPrice: 350.0,
            ),
          ],
        );
        final variant = (await compatRepo.getVariantsForProduct(pid)).first;

        final soldItem = CartItem(
          productId: pid,
          variantId: variant.id,
          variantLabel: variant.displaySummary,
          productName: 'PD Cable',
          unitPrice: 600,
          buyingPrice: 350.0,
          quantity: 3,
          maxStock: 5,
        );
        final saleId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-WAC-COGS',
            productId: pid,
            productName: 'PD Cable (2m 100W)',
            quantity: 3,
            unitPrice: 600,
            buyingPrice: 350.0,
            totalAmount: 1800,
            paidAmount: 1800,
            dueAmount: 0,
            profit: 750,
            itemsJson: CartItem.encodeList([soldItem]),
          ),
          requireVariantForVariantProducts: true,
        );

        // New purchase raises live variant WAC far above 350.0
        await purchaseRepo.addPurchase(
          Purchase(
            supplierName: 'Supplier X',
            invoiceNo: 'PO-HIKE',
            totalAmount: 9000,
            paidAmount: 9000,
            dueAmount: 0,
            items: [
              PurchaseItem(
                productId: pid,
                variantId: variant.id,
                productName: 'PD Cable',
                quantity: 10,
                grossUnitCost: 900,
                costPrice: 900,
                subtotal: 9000,
              ),
            ],
          ),
        );
        final liveVariantAfter = (await compatRepo.getVariantsForProduct(pid))
            .first;
        expect(liveVariantAfter.buyingPrice, greaterThan(800.0));

        // Return 2 units passing a tampered buyingPrice (999) in caller CartItem:
        // repository MUST use original sale WAC snapshot (350.0 * 2 = 700.0)!
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleId,
            invoiceNo: 'INV-WAC-COGS',
            customerName: 'Walk-in Customer',
            totalRefund: 1200,
          ),
          [soldItem.copyWith(quantity: 2, buyingPrice: 999.0)],
          customerBalanceDeduct: 0,
        );

        final ret = (await saleRepo.getAllSaleReturns()).first;
        expect(ret.returnedCogs, closeTo(700.0, 1e-6));
        expect(ret.balanceDeducted, 0.0);
        expect(ret.returnedItems.first.buyingPrice, closeTo(350.0, 1e-6));
        final resolved = ret.resolveReturnedCogs();
        expect(resolved.source, ReturnedCogsSource.persistedSnapshot);
        expect(resolved.value, closeTo(700.0, 1e-6));
      },
    );

    test(
      'Preserves returned_cogs as NULL when original sale lacks valid historical buying_price snapshot rather than fabricating 0.0',
      () async {
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final saleRepo = SaleRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Legacy Cost Item',
            category: 'Misc',
            buyingPrice: 250,
            sellingPrice: 500,
            currentQuantity: 5,
          ),
          deviceModelIds: const [],
          variants: const [],
        );

        // Insert a legacy sale row whose items_json omits 'buying_price'
        // and whose sales.buying_price column is NULL (unavailable)
        final saleId = await db.insert('sales', {
          'invoice_no': 'INV-NOCOST',
          'product_id': pid,
          'product_name': 'Legacy Cost Item',
          'quantity': 2,
          'unit_price': 500.0,
          'buying_price': null,
          'subtotal': 1000.0,
          'total_amount': 1000.0,
          'paid_amount': 1000.0,
          'due_amount': 0.0,
          'profit': 1000.0,
          'sale_date': DateTime.now().toIso8601String(),
          'items_json': jsonEncode([
            {
              'product_id': pid,
              'product_name': 'Legacy Cost Item',
              'unit_price': 500.0,
              'quantity': 2,
            },
          ]),
          'is_returned': 0,
        });

        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleId,
            invoiceNo: 'INV-NOCOST',
            customerName: 'Walk-in Customer',
            totalRefund: 500,
          ),
          [
            CartItem(
              productId: pid,
              productName: 'Legacy Cost Item',
              unitPrice: 500,
              buyingPrice: 0,
              quantity: 1,
              maxStock: 5,
            ),
          ],
          customerBalanceDeduct: 0,
        );

        final rawRows = await db.query(
          'sale_returns',
          where: 'sale_id = ?',
          whereArgs: [saleId],
        );
        expect(rawRows, hasLength(1));
        expect(rawRows.first['returned_cogs'], isNull);
        expect(rawRows.first['balance_deducted'], 0.0);

        // Serialized return items_json must not fabricate a buying_price key
        final serializedItems =
            jsonDecode(rawRows.first['items_json'] as String) as List;
        expect(serializedItems, hasLength(1));
        final serializedFirst = Map<String, dynamic>.from(
          serializedItems.first as Map,
        );
        expect(serializedFirst.containsKey('buying_price'), isFalse);

        // Fetch persisted SaleReturn & original Sale -> resolveReturnedCogs MUST remain unknown
        final persistedReturn = (await saleRepo.getAllSaleReturns()).firstWhere(
          (r) => r.saleId == saleId,
        );
        final originalSale = (await saleRepo.getAllSales()).firstWhere(
          (s) => s.id == saleId,
        );
        final resolvedPersisted = persistedReturn.resolveReturnedCogs(
          originalSale: originalSale,
        );
        expect(resolvedPersisted.isKnown, isFalse);
        expect(resolvedPersisted.value, isNull);
        expect(resolvedPersisted.source, ReturnedCogsSource.unknownLegacy);
        expect(
          resolvedPersisted.source,
          isNot(ReturnedCogsSource.verifiedItemsJson),
        );

        // Even if a v9 record (balanceDeducted != null, returnedCogs == null)
        // contains a fallback buying_price in items_json, it MUST stay unknown
        final v9NullWithFallbackJson = SaleReturn(
          saleId: saleId,
          invoiceNo: 'INV-V9-UNKNOWN',
          customerName: 'Walk-in Customer',
          totalRefund: 500,
          balanceDeducted: 0.0,
          returnedCogs: null,
          itemsJson: jsonEncode([
            {
              'product_id': pid,
              'product_name': 'Legacy Cost Item',
              'unit_price': 500.0,
              'buying_price': 0.0,
              'quantity': 1,
            },
          ]),
        );
        final resV9Null = v9NullWithFallbackJson.resolveReturnedCogs(
          originalSale: originalSale,
        );
        expect(resV9Null.isKnown, isFalse);
        expect(resV9Null.value, isNull);
        expect(resV9Null.source, ReturnedCogsSource.unknownLegacy);

        // Control: valid historical cost snapshot resolves via persistedSnapshot
        final validSaleId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-VALID-COST',
            productId: pid,
            productName: 'Legacy Cost Item',
            quantity: 2,
            unitPrice: 500,
            buyingPrice: 250,
            totalAmount: 1000,
            paidAmount: 1000,
            dueAmount: 0,
            profit: 500,
            itemsJson: CartItem.encodeList([
              CartItem(
                productId: pid,
                productName: 'Legacy Cost Item',
                unitPrice: 500,
                buyingPrice: 250,
                quantity: 2,
                maxStock: 5,
              ),
            ]),
          ),
        );
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: validSaleId,
            invoiceNo: 'INV-VALID-COST',
            customerName: 'Walk-in Customer',
            totalRefund: 500,
          ),
          [
            CartItem(
              productId: pid,
              productName: 'Legacy Cost Item',
              unitPrice: 500,
              buyingPrice: 250,
              quantity: 1,
              maxStock: 5,
            ),
          ],
          customerBalanceDeduct: 0,
        );
        final validReturn = (await saleRepo.getAllSaleReturns()).firstWhere(
          (r) => r.saleId == validSaleId,
        );
        final validOrigSale = (await saleRepo.getAllSales()).firstWhere(
          (s) => s.id == validSaleId,
        );
        final resValid = validReturn.resolveReturnedCogs(
          originalSale: validOrigSale,
        );
        expect(resValid.isKnown, isTrue);
        expect(resValid.value, closeTo(250.0, 1e-6));
        expect(resValid.source, ReturnedCogsSource.persistedSnapshot);

        // Pre-v9 legacy records (balanceDeducted == null, returnedCogs == null)
        // preserve verified items_json fallback while rejecting missing/0.0-mismatch
        final legacyVerified = SaleReturn(
          saleId: validSaleId,
          invoiceNo: 'INV-LEGACY-VERIFIED',
          customerName: 'Walk-in Customer',
          totalRefund: 1000,
          balanceDeducted: null,
          returnedCogs: null,
          itemsJson: jsonEncode([
            {
              'product_id': pid,
              'product_name': 'Legacy Cost Item',
              'unit_price': 500.0,
              'buying_price': 250.0,
              'quantity': 2,
            },
          ]),
        );
        final resLegacyVerified = legacyVerified.resolveReturnedCogs(
          originalSale: validOrigSale,
        );
        expect(resLegacyVerified.isKnown, isTrue);
        expect(resLegacyVerified.value, closeTo(500.0, 1e-6));
        expect(resLegacyVerified.source, ReturnedCogsSource.verifiedItemsJson);

        final legacyMissingCost = SaleReturn(
          saleId: saleId,
          invoiceNo: 'INV-NOCOST',
          customerName: 'Walk-in Customer',
          totalRefund: 500,
          balanceDeducted: null,
          returnedCogs: null,
          itemsJson: jsonEncode([
            {
              'product_id': pid,
              'product_name': 'Legacy Cost Item',
              'unit_price': 500.0,
              'quantity': 1,
            },
          ]),
        );
        final resMissing = legacyMissingCost.resolveReturnedCogs();
        expect(resMissing.isKnown, isFalse);
        expect(resMissing.source, ReturnedCogsSource.unknownLegacy);

        final legacyZeroMismatch = SaleReturn(
          saleId: saleId,
          invoiceNo: 'INV-MISMATCH',
          customerName: 'Walk-in Customer',
          totalRefund: 500,
          balanceDeducted: null,
          returnedCogs: null,
          itemsJson: jsonEncode([
            {
              'product_id': pid,
              'product_name': 'Legacy Cost Item',
              'unit_price': 500.0,
              'buying_price': 0.0,
              'quantity': 1,
            },
          ]),
        );
        final saleWithPositiveCost = Sale(
          id: saleId,
          productId: pid,
          productName: 'Legacy Cost Item',
          quantity: 2,
          unitPrice: 500,
          buyingPrice: 250,
          totalAmount: 1000,
          profit: 500,
        );
        final resMismatch = legacyZeroMismatch.resolveReturnedCogs(
          originalSale: saleWithPositiveCost,
        );
        expect(resMismatch.isKnown, isFalse);
        expect(resMismatch.source, ReturnedCogsSource.unknownLegacy);
      },
    );
  });

  group('L1 & L2 — Sub-Cent Guards and Tolerance Clamping Parity', () {
    test(
      'L1: Rejects sub-cent positive balance deductions on walk-in, zero-due, and legacy-NULL invoices while preserving exact 0.0 cash returns',
      () async {
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final customerRepo = CustomerRepository();
        final saleRepo = SaleRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Adapter',
            category: 'Chargers',
            buyingPrice: 100,
            sellingPrice: 250,
            currentQuantity: 20,
          ),
          deviceModelIds: const [],
          variants: const [],
        );
        final customerId = await customerRepo.addCustomer(
          Customer(name: 'Bilal', outstandingBalance: 0, totalSpent: 0),
        );

        // 1. Walk-in sale: reject 0.005 and 0.01, accept exact 0.0
        final walkInItem = CartItem(
          productId: pid,
          productName: 'Adapter',
          unitPrice: 250,
          buyingPrice: 100,
          quantity: 2,
          maxStock: 20,
        );
        final walkInId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-L1-WALKIN',
            productId: pid,
            productName: 'Adapter',
            quantity: 2,
            unitPrice: 250,
            buyingPrice: 100,
            totalAmount: 500,
            paidAmount: 500,
            dueAmount: 0,
            profit: 300,
            itemsJson: CartItem.encodeList([walkInItem]),
          ),
        );

        for (final tiny in [0.005, 0.01]) {
          await expectLater(
            saleRepo.addSaleReturn(
              SaleReturn(
                saleId: walkInId,
                invoiceNo: 'INV-L1-WALKIN',
                customerName: 'Walk-in Customer',
                totalRefund: 250,
              ),
              [walkInItem.copyWith(quantity: 1)],
              customerBalanceDeduct: tiny,
            ),
            throwsArgumentError,
          );
        }
        expect(await saleRepo.getAllSaleReturns(), isEmpty);

        // Exact 0.0 cash return succeeds
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: walkInId,
            invoiceNo: 'INV-L1-WALKIN',
            customerName: 'Walk-in Customer',
            totalRefund: 250,
          ),
          [walkInItem.copyWith(quantity: 1)],
          customerBalanceDeduct: 0.0,
        );
        final walkInRet = (await saleRepo.getAllSaleReturns()).firstWhere(
          (r) => r.saleId == walkInId,
        );
        expect(walkInRet.balanceDeducted, 0.0);
        expect(walkInRet.totalRefund, 250.0);

        // 2. Fully paid customer invoice (D_rem == 0) with unrelated customer debt
        //    still rejects tiny positive balance deduction (0.005)
        await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-L1-DEBT',
            customerId: customerId,
            productId: pid,
            productName: 'Adapter',
            quantity: 1,
            unitPrice: 250,
            buyingPrice: 100,
            totalAmount: 250,
            paidAmount: 0,
            dueAmount: 250,
            profit: 150,
            paymentStatus: 'Udhaar',
            itemsJson: CartItem.encodeList([walkInItem.copyWith(quantity: 1)]),
          ),
        );
        final paidCustSaleId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-L1-PAID',
            customerId: customerId,
            productId: pid,
            productName: 'Adapter',
            quantity: 1,
            unitPrice: 250,
            buyingPrice: 100,
            totalAmount: 250,
            paidAmount: 250,
            dueAmount: 0,
            profit: 150,
            paymentStatus: 'Paid',
            itemsJson: CartItem.encodeList([walkInItem.copyWith(quantity: 1)]),
          ),
        );
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: paidCustSaleId,
              invoiceNo: 'INV-L1-PAID',
              customerName: 'Bilal',
              totalRefund: 250,
            ),
            [walkInItem.copyWith(quantity: 1)],
            customerBalanceDeduct: 0.005,
          ),
          throwsArgumentError,
        );
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(250.0, 1e-9),
        );

        // 3. Legacy-NULL customer invoice rejects 0.005 / 0.01 balance deduction
        //    but still allows an exact 0.0 cash-only return (<= P_rem)
        final legacySaleId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-L1-LEG',
            customerId: customerId,
            productId: pid,
            productName: 'Adapter',
            quantity: 3,
            unitPrice: 250,
            buyingPrice: 100,
            totalAmount: 750,
            paidAmount: 350,
            dueAmount: 400,
            profit: 450,
            paymentStatus: 'Partial',
            itemsJson: CartItem.encodeList([walkInItem.copyWith(quantity: 3)]),
          ),
        );
        // Simulate pre-v9 return row with balance_deducted = NULL
        await db.insert('sale_returns', {
          'sale_id': legacySaleId,
          'invoice_no': 'INV-L1-LEG',
          'customer_name': 'Bilal',
          'total_refund': 100.0,
          'balance_deducted': null,
          'returned_cogs': null,
          'return_date': DateTime(2026, 1, 15).toIso8601String(),
          'reason': 'Pre-v9 partial return',
          'items_json': CartItem.encodeList([walkInItem.copyWith(quantity: 1)]),
        });

        final balanceBeforeLegacyReturn =
            (await customerRepo.getCustomerById(customerId))!
                .outstandingBalance;
        for (final tiny in [0.005, 0.01]) {
          await expectLater(
            saleRepo.addSaleReturn(
              SaleReturn(
                saleId: legacySaleId,
                invoiceNo: 'INV-L1-LEG',
                customerName: 'Bilal',
                totalRefund: 200,
              ),
              [walkInItem.copyWith(quantity: 1)],
              customerBalanceDeduct: tiny,
            ),
            throwsStateError,
          );
        }
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(balanceBeforeLegacyReturn, 1e-9),
        );

        // Valid exact 0.0 cash-only return (200 <= P_rem = 350 - 100 = 250) succeeds
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: legacySaleId,
            invoiceNo: 'INV-L1-LEG',
            customerName: 'Bilal',
            totalRefund: 200,
          ),
          [walkInItem.copyWith(quantity: 1)],
          customerBalanceDeduct: 0.0,
        );
        final newLegacyCashRet = (await saleRepo.getAllSaleReturns())
            .firstWhere(
              (r) => r.saleId == legacySaleId && r.balanceDeducted != null,
            );
        expect(newLegacyCashRet.balanceDeducted, 0.0);
        expect(newLegacyCashRet.totalRefund, 200.0);
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(balanceBeforeLegacyReturn, 1e-9),
        );
      },
    );

    test(
      'L2: Persisted balance_deducted and total_refund clamp within +0.01 tolerance to match exact applied customer balance and economic ceilings',
      () async {
        final productRepo = ProductRepository();
        final customerRepo = CustomerRepository();
        final saleRepo = SaleRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Dock',
            category: 'Hubs',
            buyingPrice: 300,
            sellingPrice: 500,
            currentQuantity: 20,
          ),
          deviceModelIds: const [],
          variants: const [],
        );
        final item = CartItem(
          productId: pid,
          productName: 'Dock',
          unitPrice: 500,
          buyingPrice: 300,
          quantity: 1,
          maxStock: 20,
        );

        // Case A: Exact remaining due (500.00) -> exact parity
        final custA = await customerRepo.addCustomer(
          Customer(name: 'CustA', outstandingBalance: 0, totalSpent: 0),
        );
        final saleA = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-L2-A',
            customerId: custA,
            productId: pid,
            productName: 'Dock',
            quantity: 1,
            unitPrice: 500,
            buyingPrice: 300,
            totalAmount: 500,
            paidAmount: 0,
            dueAmount: 500,
            profit: 200,
            paymentStatus: 'Udhaar',
            itemsJson: CartItem.encodeList([item]),
          ),
        );
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleA,
            invoiceNo: 'INV-L2-A',
            customerName: 'CustA',
            totalRefund: 0,
          ),
          [item],
          customerBalanceDeduct: 500.0,
        );
        final retA = (await saleRepo.getAllSaleReturns()).firstWhere(
          (r) => r.saleId == saleA,
        );
        expect(retA.balanceDeducted, 500.0);
        expect(
          (await customerRepo.getCustomerById(custA))!.outstandingBalance,
          0.0,
        );

        // Case B: Exceeds D_rem within +0.01 tolerance (500.008 on D_rem=500.00)
        //         while customer also has 200.00 unrelated debt -> clamps to 500.00
        //         and leaves unrelated 200.00 untouched; > +0.01 (500.02) rejects.
        final custB = await customerRepo.addCustomer(
          Customer(name: 'CustB', outstandingBalance: 200, totalSpent: 200),
        );
        final saleB = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-L2-B',
            customerId: custB,
            productId: pid,
            productName: 'Dock',
            quantity: 1,
            unitPrice: 500,
            buyingPrice: 300,
            totalAmount: 500,
            paidAmount: 0,
            dueAmount: 500,
            profit: 200,
            paymentStatus: 'Udhaar',
            itemsJson: CartItem.encodeList([item]),
          ),
        );
        // > +0.01 tolerance MUST be rejected
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleB,
              invoiceNo: 'INV-L2-B',
              customerName: 'CustB',
              totalRefund: 0,
            ),
            [item],
            customerBalanceDeduct: 500.02,
          ),
          throwsArgumentError,
        );
        expect(
          (await customerRepo.getCustomerById(custB))!.outstandingBalance,
          closeTo(700.0, 1e-9),
        );

        // Within +0.01 tolerance (500.008) clamps to exact 500.00
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleB,
            invoiceNo: 'INV-L2-B',
            customerName: 'CustB',
            totalRefund: 0,
          ),
          [item],
          customerBalanceDeduct: 500.008,
        );
        final retB = (await saleRepo.getAllSaleReturns()).firstWhere(
          (r) => r.saleId == saleB,
        );
        final balAfterB =
            (await customerRepo.getCustomerById(custB))!.outstandingBalance;
        expect(retB.balanceDeducted, closeTo(500.0, 1e-9));
        expect(balAfterB, closeTo(200.0, 1e-9));
        expect(700.0 - balAfterB, closeTo(retB.balanceDeducted!, 1e-9));

        // Case C: Exceeds liveBalance within +0.01 tolerance (300.008 on
        //         liveBalance=300.00 after Khata payment, D_rem=500.00) -> clamps
        //         to exact 300.00, balance never negative; 300.02 throws StateError.
        final custC = await customerRepo.addCustomer(
          Customer(name: 'CustC', outstandingBalance: 0, totalSpent: 0),
        );
        final saleC = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-L2-C',
            customerId: custC,
            productId: pid,
            productName: 'Dock',
            quantity: 1,
            unitPrice: 500,
            buyingPrice: 300,
            totalAmount: 500,
            paidAmount: 0,
            dueAmount: 500,
            profit: 200,
            paymentStatus: 'Udhaar',
            itemsJson: CartItem.encodeList([item]),
          ),
        );
        await customerRepo.recordPayment(
          CustomerPayment(
            customerId: custC,
            amount: 200,
            paymentMethod: 'Cash',
          ),
        );
        expect(
          (await customerRepo.getCustomerById(custC))!.outstandingBalance,
          closeTo(300.0, 1e-9),
        );

        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleC,
              invoiceNo: 'INV-L2-C',
              customerName: 'CustC',
              totalRefund: 0,
            ),
            [item],
            customerBalanceDeduct: 300.02,
          ),
          throwsStateError,
        );

        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleC,
            invoiceNo: 'INV-L2-C',
            customerName: 'CustC',
            totalRefund: 0,
          ),
          [item],
          customerBalanceDeduct: 300.008,
        );
        final retC = (await saleRepo.getAllSaleReturns()).firstWhere(
          (r) => r.saleId == saleC,
        );
        final balAfterC =
            (await customerRepo.getCustomerById(custC))!.outstandingBalance;
        expect(retC.balanceDeducted, closeTo(300.0, 1e-9));
        expect(balAfterC, 0.0);
        expect(300.0 - balAfterC, closeTo(retC.balanceDeducted!, 1e-9));

        // Case D: Combined cash + balance within +0.01 tolerance clamps both to
        //         exact ceilings (P_rem=300.00, D_rem=200.00, V_rem=500.00)
        final custD = await customerRepo.addCustomer(
          Customer(name: 'CustD', outstandingBalance: 0, totalSpent: 0),
        );
        final saleD = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-L2-D',
            customerId: custD,
            productId: pid,
            productName: 'Dock',
            quantity: 1,
            unitPrice: 500,
            buyingPrice: 300,
            totalAmount: 500,
            paidAmount: 300,
            dueAmount: 200,
            profit: 200,
            paymentStatus: 'Partial',
            itemsJson: CartItem.encodeList([item]),
          ),
        );
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleD,
            invoiceNo: 'INV-L2-D',
            customerName: 'CustD',
            totalRefund: 300.006,
          ),
          [item],
          customerBalanceDeduct: 200.004,
        );
        final retD = (await saleRepo.getAllSaleReturns()).firstWhere(
          (r) => r.saleId == saleD,
        );
        expect(retD.totalRefund, closeTo(300.0, 1e-9));
        expect(retD.balanceDeducted, closeTo(200.0, 1e-9));
        expect(retD.totalReversedRevenue, closeTo(500.0, 1e-9));
        expect(
          (await customerRepo.getCustomerById(custD))!.outstandingBalance,
          0.0,
        );
      },
    );
  });
}
