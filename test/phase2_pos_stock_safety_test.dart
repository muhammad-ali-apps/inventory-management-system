import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory/database/compatibility_repository.dart';
import 'package:inventory/database/customer_repository.dart';
import 'package:inventory/database/database_helper.dart';
import 'package:inventory/database/investment_repository.dart';
import 'package:inventory/database/product_repository.dart';
import 'package:inventory/database/purchase_repository.dart';
import 'package:inventory/database/sale_repository.dart';
import 'package:inventory/database/stock_reconciliation_repository.dart';
import 'package:inventory/database/supplier_repository.dart';
import 'package:inventory/models/cart_item_model.dart';
import 'package:inventory/models/compatibility_models.dart';
import 'package:inventory/models/customer_model.dart';
import 'package:inventory/models/dashboard_models.dart';
import 'package:inventory/models/investment_model.dart';
import 'package:inventory/models/product_model.dart';
import 'package:inventory/models/purchase_model.dart';
import 'package:inventory/models/sale_model.dart';
import 'package:inventory/models/sale_return_model.dart';
import 'package:inventory/models/supplier_model.dart';
import 'package:inventory/screens/pos_screen.dart';
import 'package:inventory/utils/inventory_exceptions.dart';
import 'package:inventory/utils/stock_utils.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxAttempts = 60,
}) async {
  for (int i = 0; i < maxAttempts; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (condition()) return;
  }
}

void main() {
  late Directory tempDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ims_phase2_final_test_');
    final tempDbPath = p.join(tempDir.path, 'phase2_isolated.db');
    await DatabaseHelper.configureForTesting(databasePath: tempDbPath);
  });

  tearDown(() async {
    await DatabaseHelper.closeAndResetForTesting();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Step 2.4 — POS Live Stock Validation & Atomic Checkout', () {
    test(
      'Prevents overselling stale cart items and rolls back atomically on insufficient stock',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final customerRepo = CustomerRepository();
        final saleRepo = SaleRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'GaN Charger 65W',
            category: 'Chargers & Adapters',
            buyingPrice: 1200,
            sellingPrice: 2000,
            currentQuantity: 5,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: 'Black UK',
              stockQuantity: 3,
              buyingPrice: 1200,
            ),
            SellableProductVariant(
              variantLabel: 'White EU',
              stockQuantity: 2,
              buyingPrice: 1250,
            ),
          ],
        );

        final variants = await compatRepo.getVariantsForProduct(pid);
        final black = variants.firstWhere((v) => v.variantLabel == 'Black UK');
        final white = variants.firstWhere((v) => v.variantLabel == 'White EU');

        final customerId = await customerRepo.addCustomer(
          Customer(name: 'Bilal', outstandingBalance: 100, totalSpent: 500),
        );

        // Multi-item cart: Black (qty 2 <= 3 OK), White (qty 3 > 2 SHORTAGE!)
        final staleItems = [
          CartItem(
            productId: pid,
            variantId: black.id,
            variantLabel: black.displaySummary,
            productName: 'GaN Charger 65W',
            unitPrice: 2000,
            buyingPrice: 1200,
            quantity: 2,
            maxStock: 3,
          ),
          CartItem(
            productId: pid,
            variantId: white.id,
            variantLabel: white.displaySummary,
            productName: 'GaN Charger 65W',
            unitPrice: 2000,
            buyingPrice: 1250,
            quantity: 3,
            maxStock: 5, // stale cache
          ),
        ];

        final shortages = await saleRepo.validateCartStockLive(staleItems);
        expect(shortages, hasLength(1));
        expect(shortages.first.variantId, white.id);
        expect(shortages.first.requestedQuantity, 3);
        expect(shortages.first.availableQuantity, 2);

        final sale = Sale(
          invoiceNo: 'INV-OVER-1',
          customerId: customerId,
          productId: pid,
          productName: 'GaN Charger 65W +1 items',
          quantity: 5,
          unitPrice: 2000,
          buyingPrice: 1200,
          totalAmount: 10000,
          paidAmount: 4000,
          dueAmount: 6000,
          profit: 3850,
          paymentStatus: 'Partial',
          itemsJson: CartItem.encodeList(staleItems),
        );

        await expectLater(
          saleRepo.addSale(sale, requireVariantForVariantProducts: true),
          throwsA(isA<InsufficientStockException>()),
        );

        // Complete rollback: no sale, Black & White stock untouched, customer balance untouched
        expect(await saleRepo.getAllSales(), isEmpty);
        final afterVariants = await compatRepo.getVariantsForProduct(pid);
        expect(
          afterVariants.firstWhere((v) => v.id == black.id).stockQuantity,
          3,
        );
        expect(
          afterVariants.firstWhere((v) => v.id == white.id).stockQuantity,
          2,
        );
        expect((await productRepo.getProductById(pid))!.currentQuantity, 5);
        final afterCustomer = await customerRepo.getCustomerById(customerId);
        expect(afterCustomer!.outstandingBalance, 100);
        expect(afterCustomer.totalSpent, 500);
      },
    );

    test(
      'Aggregates duplicate cart lines, enforces variant selection, and deducts variant & simple stock accurately',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final saleRepo = SaleRepository();

        final varPid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Braided USB-C',
            category: 'USB Cables',
            buyingPrice: 150,
            sellingPrice: 350,
            currentQuantity: 8,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: '1m Red',
              stockQuantity: 3,
              buyingPrice: 150,
            ),
            SellableProductVariant(
              variantLabel: '2m Blue',
              stockQuantity: 5,
              buyingPrice: 200,
            ),
          ],
        );
        final simplePid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Screen Wipe Kit',
            category: 'Cleaning',
            buyingPrice: 50,
            sellingPrice: 150,
            currentQuantity: 6,
          ),
          deviceModelIds: const [],
          variants: const [],
        );

        final variants = await compatRepo.getVariantsForProduct(varPid);
        final red = variants.firstWhere((v) => v.variantLabel == '1m Red');
        final blue = variants.firstWhere((v) => v.variantLabel == '2m Blue');

        // 1. Missing variantId rejected when strict flag enabled
        await expectLater(
          saleRepo.addSale(
            Sale(
              invoiceNo: 'INV-NOVAR',
              productId: varPid,
              productName: 'Braided USB-C',
              quantity: 1,
              unitPrice: 350,
              buyingPrice: 150,
              totalAmount: 350,
              profit: 200,
              itemsJson: CartItem.encodeList([
                CartItem(
                  productId: varPid,
                  productName: 'Braided USB-C',
                  unitPrice: 350,
                  buyingPrice: 150,
                  quantity: 1,
                  maxStock: 3,
                ),
              ]),
            ),
            requireVariantForVariantProducts: true,
          ),
          throwsArgumentError,
        );

        // 2. Duplicate lines summing to 4 > 3 rejected
        final duplicateLines = [
          CartItem(
            productId: varPid,
            variantId: red.id,
            variantLabel: red.displaySummary,
            productName: 'Braided USB-C',
            unitPrice: 350,
            buyingPrice: 150,
            quantity: 2,
            maxStock: 3,
          ),
          CartItem(
            productId: varPid,
            variantId: red.id,
            variantLabel: red.displaySummary,
            productName: 'Braided USB-C',
            unitPrice: 350,
            buyingPrice: 150,
            quantity: 2,
            maxStock: 3,
          ),
        ];
        await expectLater(
          saleRepo.addSale(
            Sale(
              invoiceNo: 'INV-DUP',
              productId: varPid,
              productName: 'Braided USB-C',
              quantity: 4,
              unitPrice: 350,
              buyingPrice: 150,
              totalAmount: 1400,
              profit: 800,
              itemsJson: CartItem.encodeList(duplicateLines),
            ),
            requireVariantForVariantProducts: true,
          ),
          throwsA(isA<InsufficientStockException>()),
        );

        // 3. Valid variant sale deducts only Red (3 -> 1) and parent (8 -> 6), leaving Blue at 5
        await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-OK-VAR',
            productId: varPid,
            productName: 'Braided USB-C (1m Red)',
            quantity: 2,
            unitPrice: 350,
            buyingPrice: 150,
            totalAmount: 700,
            profit: 400,
            itemsJson: CartItem.encodeList([
              CartItem(
                productId: varPid,
                variantId: red.id,
                variantLabel: red.displaySummary,
                productName: 'Braided USB-C',
                unitPrice: 350,
                buyingPrice: 150,
                quantity: 2,
                maxStock: 3,
              ),
            ]),
          ),
          requireVariantForVariantProducts: true,
        );

        final afterVar = await compatRepo.getVariantsForProduct(varPid);
        expect(afterVar.firstWhere((v) => v.id == red.id).stockQuantity, 1);
        expect(afterVar.firstWhere((v) => v.id == blue.id).stockQuantity, 5);
        expect((await productRepo.getProductById(varPid))!.currentQuantity, 6);

        // 4. Single-item fallback (itemsJson == null) still deducts simple product stock (6 -> 4)
        await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-SIMPLE-FALLBACK',
            productId: simplePid,
            productName: 'Screen Wipe Kit',
            quantity: 2,
            unitPrice: 150,
            buyingPrice: 50,
            totalAmount: 300,
            profit: 200,
            itemsJson: null,
          ),
        );
        expect(
          (await productRepo.getProductById(simplePid))!.currentQuantity,
          4,
        );
      },
    );
  });

  group('Step 2.4 — Full & Partial Sales Returns & Snapshot Preservation', () {
    test(
      'Supports multi-step partial returns, prevents over/duplicate returns, restores exact variant stock, and preserves historical sale snapshots',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final customerRepo = CustomerRepository();
        final saleRepo = SaleRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Wireless Earbuds',
            category: 'Audio',
            buyingPrice: 1000,
            sellingPrice: 1800,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: 'Matte Black',
              stockQuantity: 6,
              buyingPrice: 1100,
            ),
            SellableProductVariant(
              variantLabel: 'Pearl White',
              stockQuantity: 4,
              buyingPrice: 1200,
            ),
          ],
        );

        final variants = await compatRepo.getVariantsForProduct(pid);
        final black = variants.firstWhere(
          (v) => v.variantLabel == 'Matte Black',
        );
        final white = variants.firstWhere(
          (v) => v.variantLabel == 'Pearl White',
        );

        final customerId = await customerRepo.addCustomer(
          Customer(name: 'Usman', outstandingBalance: 500, totalSpent: 500),
        );

        final soldItem = CartItem(
          productId: pid,
          variantId: black.id,
          variantLabel: black.displaySummary,
          productName: 'Wireless Earbuds',
          unitPrice: 1800,
          buyingPrice: 1100,
          quantity: 3,
          maxStock: 6,
        );

        final saleId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-PARTIAL-1',
            customerId: customerId,
            productId: pid,
            productName: 'Wireless Earbuds (Matte Black)',
            quantity: 3,
            unitPrice: 1800,
            buyingPrice: 1100,
            totalAmount: 5400,
            paidAmount: 3600,
            dueAmount: 1800,
            profit: 2100,
            paymentStatus: 'Partial',
            itemsJson: CartItem.encodeList([soldItem]),
          ),
          requireVariantForVariantProducts: true,
        );

        // After sale: Black = 3, White = 4, Parent = 7, Customer balance = 500 + 1800 = 2300
        expect(
          (await compatRepo.getVariantsForProduct(pid))
              .firstWhere((v) => v.id == black.id)
              .stockQuantity,
          3,
        );
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          2300,
        );

        // Step 1: Partial return of 1 unit (refund 1800, balance deduct 0)
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleId,
            invoiceNo: 'INV-PARTIAL-1',
            customerName: 'Usman',
            totalRefund: 1800,
            reason: '1 defective unit',
          ),
          [soldItem.copyWith(quantity: 1)],
          customerBalanceDeduct: 0,
        );

        // Sale stays is_returned = 0 because 2 units remain; Black = 4, Parent = 8
        final afterPartialSale = (await saleRepo.getAllSales()).first;
        expect(afterPartialSale.isReturned, 0);
        expect(afterPartialSale.buyingPrice, 1100);
        expect(afterPartialSale.profit, 2100);
        expect(afterPartialSale.cartItems.first.buyingPrice, 1100);
        expect(
          (await compatRepo.getVariantsForProduct(pid))
              .firstWhere((v) => v.id == black.id)
              .stockQuantity,
          4,
        );
        expect((await productRepo.getProductById(pid))!.currentQuantity, 8);

        final summaryAfterFirst = await saleRepo.getSaleReturnSummary(saleId);
        expect(summaryAfterFirst.isFullyReturned, isFalse);
        expect(summaryAfterFirst.remainingForItem(pid, black.id), 2);
        expect(summaryAfterFirst.remainingRefundableAmount, closeTo(3600, 1e-6));

        // Attempting to over-return 3 units when only 2 remain MUST fail
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleId,
              invoiceNo: 'INV-PARTIAL-1',
              customerName: 'Usman',
              totalRefund: 3600,
            ),
            [soldItem.copyWith(quantity: 3)],
          ),
          throwsArgumentError,
        );

        // Attempting to return an unrelated variant (White) MUST fail
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleId,
              invoiceNo: 'INV-PARTIAL-1',
              customerName: 'Usman',
              totalRefund: 1800,
            ),
            [
              CartItem(
                productId: pid,
                variantId: white.id,
                variantLabel: white.displaySummary,
                productName: 'Wireless Earbuds',
                unitPrice: 1800,
                buyingPrice: 1200,
                quantity: 1,
                maxStock: 4,
              ),
            ],
          ),
          throwsArgumentError,
        );

        // Step 2: Attempting exaggerated customerBalanceDeduct (5000 > remaining due 1800)
        // MUST be rejected so unrelated customer debt (500) is protected!
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleId,
              invoiceNo: 'INV-PARTIAL-1',
              customerName: 'Usman',
              totalRefund: 1800,
              reason: 'Excessive deduction attempt',
            ),
            [soldItem.copyWith(quantity: 2)],
            customerBalanceDeduct: 5000,
          ),
          throwsArgumentError,
        );
        expect(
          (await customerRepo.getCustomerById(customerId))!.outstandingBalance,
          closeTo(2300, 1e-6),
        );

        // Valid Step 2: Return remaining 2 units with exact remaining cash (1800)
        // + exact remaining attributable due (1800) = 3600.
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleId,
            invoiceNo: 'INV-PARTIAL-1',
            customerName: 'Usman',
            totalRefund: 1800,
            reason: 'Remaining 2 units returned',
          ),
          [soldItem.copyWith(quantity: 2)],
          customerBalanceDeduct: 1800,
        );

        // Now fully returned: is_returned = 1, Black = 6, White = 4, Parent = 10
        final afterFullSale = (await saleRepo.getAllSales()).first;
        expect(afterFullSale.isReturned, 1);
        expect(afterFullSale.buyingPrice, 1100);
        expect(afterFullSale.profit, 2100);
        expect(
          (await compatRepo.getVariantsForProduct(pid))
              .firstWhere((v) => v.id == black.id)
              .stockQuantity,
          6,
        );
        expect((await productRepo.getProductById(pid))!.currentQuantity, 10);

        // Unrelated prior customer debt of 500 MUST remain intact!
        final custAfter = await customerRepo.getCustomerById(customerId);
        expect(custAfter!.outstandingBalance, closeTo(500, 1e-6));

        // Step 3: Duplicate return after full return MUST fail
        await expectLater(
          saleRepo.addSaleReturn(
            SaleReturn(
              saleId: saleId,
              invoiceNo: 'INV-PARTIAL-1',
              customerName: 'Usman',
              totalRefund: 100,
            ),
            [soldItem.copyWith(quantity: 1)],
          ),
          throwsStateError,
        );
      },
    );
  });

  group('Step 2.5 — Stock Consistency, Reconciliation & Safe Deletion', () {
    test(
      'Enforces variant-derived parent stock on save and blocks parent-only adjustments on variant products',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();

        // Even if caller passes mismatched currentQuantity = 99, saveProductWithDetails
        // derives parent stock = SUM(variants) = 7 atomically.
        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Phone Case',
            category: 'Cases & Covers',
            buyingPrice: 200,
            sellingPrice: 500,
            currentQuantity: 99,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(variantLabel: 'Clear', stockQuantity: 4),
            SellableProductVariant(variantLabel: 'Black', stockQuantity: 3),
          ],
        );

        expect((await productRepo.getProductById(pid))!.currentQuantity, 7);

        // Reject negative variant stock
        await expectLater(
          productRepo.saveProductWithDetails(
            product: Product(
              name: 'Bad Case',
              category: 'Cases & Covers',
              buyingPrice: 200,
              sellingPrice: 500,
              currentQuantity: 0,
            ),
            deviceModelIds: const [],
            variants: const [
              SellableProductVariant(variantLabel: 'Neg', stockQuantity: -2),
            ],
          ),
          throwsArgumentError,
        );

        // Direct parent-only stock adjustment on a variant product MUST be rejected
        await expectLater(productRepo.updateStock(pid, 20), throwsStateError);
        await expectLater(productRepo.adjustStock(pid, -1), throwsStateError);

        // Variant-level stock adjustment updates BOTH variant and parent atomically
        final variants = await compatRepo.getVariantsForProduct(pid);
        final clear = variants.firstWhere((v) => v.variantLabel == 'Clear');
        await productRepo.adjustVariantStock(pid, clear.id!, -2);
        expect(
          (await compatRepo.getVariantsForProduct(pid))
              .firstWhere((v) => v.id == clear.id)
              .stockQuantity,
          2,
        );
        expect((await productRepo.getProductById(pid))!.currentQuantity, 5);

        // Rejecting negative variant result
        await expectLater(
          productRepo.adjustVariantStock(pid, clear.id!, -5),
          throwsArgumentError,
        );
      },
    );

    test(
      'Consistent existing product stays consistent on variant edits, while pre-existing drifted product preserves drift offset until explicit reconciliation',
      () async {
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final reconRepo = StockReconciliationRepository();

        // 1. Consistent existing product: updating variant stock updates parent
        //    to exact new variant sum (6 + 4 = 10 -> 9 + 4 = 13).
        final consistentPid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Consistent Adapter',
            category: 'Chargers & Adapters',
            buyingPrice: 300,
            sellingPrice: 600,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(variantLabel: 'Black', stockQuantity: 6),
            SellableProductVariant(variantLabel: 'White', stockQuantity: 4),
          ],
        );
        final cVars = await compatRepo.getVariantsForProduct(consistentPid);
        final loadedConsistent = (await productRepo.getProductById(
          consistentPid,
        ))!;
        await productRepo.saveProductWithDetails(
          product: loadedConsistent,
          deviceModelIds: const [],
          variants: [cVars[0].copyWith(stockQuantity: 9), cVars[1]],
        );
        expect(
          (await productRepo.getProductById(consistentPid))!.currentQuantity,
          13,
        );

        // 2. Drifted existing product: simulate legacy parent drift (parent 25 vs variants 6 + 4 = 10, drift +15).
        final driftedPid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Legacy Drifted Cable',
            category: 'USB Cables',
            buyingPrice: 150,
            sellingPrice: 350,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(variantLabel: '1m', stockQuantity: 6),
            SellableProductVariant(variantLabel: '2m', stockQuantity: 4),
          ],
        );
        await db.rawUpdate(
          'UPDATE products SET current_quantity = 25 WHERE id = ?',
          [driftedPid],
        );

        // Ordinary name/price edit MUST NOT silently reconcile legacy drift (stays 25)
        final dVars = await compatRepo.getVariantsForProduct(driftedPid);
        final loadedDrifted = (await productRepo.getProductById(driftedPid))!;
        loadedDrifted.name = 'Legacy Drifted Cable Pro';
        loadedDrifted.sellingPrice = 400;
        await productRepo.saveProductWithDetails(
          product: loadedDrifted,
          deviceModelIds: const [],
          variants: dVars,
        );
        expect(
          (await productRepo.getProductById(driftedPid))!.currentQuantity,
          25,
        );

        // Variant stock delta (+3 on 1m: 10 -> 13) preserves exact drift offset (25 + 3 = 28)
        final loadedAfterName = (await productRepo.getProductById(driftedPid))!;
        final dVars2 = await compatRepo.getVariantsForProduct(driftedPid);
        await productRepo.saveProductWithDetails(
          product: loadedAfterName,
          deviceModelIds: const [],
          variants: [dVars2[0].copyWith(stockQuantity: 9), dVars2[1]],
        );
        expect(
          (await productRepo.getProductById(driftedPid))!.currentQuantity,
          28,
        );

        // Discrepancy remains visible to read-only inspection until explicit reconciliation
        final beforeRecon = await reconRepo.inspectStockConsistency();
        expect(
          beforeRecon.discrepancies.any(
            (d) =>
                d.productId == driftedPid &&
                d.type == StockDiscrepancyType.parentVariantMismatch &&
                d.parentQuantity == 28 &&
                d.summedVariantQuantity == 13,
          ),
          isTrue,
        );

        // Explicit audited reconciliation is the ONLY operation that removes drift (28 -> 13)
        await reconRepo.reconcileParentStockToVariantSum(
          driftedPid,
          reason: 'Approved audit reconciliation after physical count',
        );
        expect(
          (await productRepo.getProductById(driftedPid))!.currentQuantity,
          13,
        );
        final afterRecon = await reconRepo.inspectStockConsistency();
        expect(
          afterRecon.discrepancies.where((d) => d.productId == driftedPid),
          isEmpty,
        );
      },
    );

    test(
      'Reconciliation detects drift and negative stock read-only without mutating data, and reconciles only via explicit audited call',
      () async {
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final reconRepo = StockReconciliationRepository();

        final pid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Laptop Stand',
            category: 'Laptop Accessories',
            buyingPrice: 900,
            sellingPrice: 1500,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(variantLabel: 'Silver', stockQuantity: 6),
            SellableProductVariant(variantLabel: 'Gray', stockQuantity: 4),
          ],
        );

        // Simulate legacy parent drift & negative variant corruption directly in SQLite
        await db.rawUpdate(
          'UPDATE products SET current_quantity = 25 WHERE id = ?',
          [pid],
        );

        // 1. Read-only inspection detects mismatch WITHOUT modifying SQLite
        final report1 = await reconRepo.inspectStockConsistency();
        expect(report1.hasDiscrepancies, isTrue);
        expect(report1.mismatchCount, 1);
        expect(report1.negativeStockCount, 0);
        expect(report1.discrepancies.first.parentQuantity, 25);
        expect(report1.discrepancies.first.summedVariantQuantity, 10);
        expect(
          (await productRepo.getProductById(pid))!.currentQuantity,
          25, // strictly untouched!
        );

        // 2. Empty audit reason is rejected
        await expectLater(
          reconRepo.reconcileParentStockToVariantSum(pid, reason: '   '),
          throwsArgumentError,
        );

        // 3. Explicit reconciliation updates parent stock and writes audit trail
        final action = await reconRepo.reconcileParentStockToVariantSum(
          pid,
          reason: 'Physical cycle count confirmed variant sum is accurate',
        );
        expect(action.previousParentQuantity, 25);
        expect(action.newParentQuantity, 10);
        expect((await productRepo.getProductById(pid))!.currentQuantity, 10);

        final auditLog = await reconRepo.getReconciliationAuditLog();
        expect(auditLog, hasLength(1));
        expect(auditLog.first.productId, pid);
        expect(auditLog.first.reason, contains('Physical cycle count'));

        // 4. Negative variant stock is detected and blocks automatic parent reconciliation
        await db.rawUpdate(
          'UPDATE product_variants SET stock_quantity = -3 WHERE product_id = ? AND variant_label = ?',
          [pid, 'Gray'],
        );
        final report2 = await reconRepo.inspectStockConsistency();
        expect(report2.negativeStockCount, 1);
        expect(
          report2.discrepancies.any(
            (d) => d.type == StockDiscrepancyType.negativeVariantStock,
          ),
          isTrue,
        );
        await expectLater(
          reconRepo.reconcileParentStockToVariantSum(
            pid,
            reason: 'Attempt reconcile with negative variant',
          ),
          throwsStateError,
        );
      },
    );

    test(
      'Safe product, variant, and supplier deletion blocks referenced records cleanly and deletes unreferenced ones',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final supplierRepo = SupplierRepository();
        final purchaseRepo = PurchaseRepository();
        final saleRepo = SaleRepository();
        final investRepo = InvestmentRepository();

        // Create two products (one with 2 variants, one simple) + 1 unreferenced product
        final varPid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Power Adapter',
            category: 'Chargers & Adapters',
            buyingPrice: 500,
            sellingPrice: 900,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(variantLabel: 'USB-C', stockQuantity: 5),
            SellableProductVariant(variantLabel: 'Lightning', stockQuantity: 5),
          ],
        );
        final secondaryPid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Cable Tie Pack',
            category: 'Accessories',
            buyingPrice: 20,
            sellingPrice: 60,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [],
        );
        final investPid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Display Stand',
            category: 'Fixtures',
            buyingPrice: 300,
            sellingPrice: 500,
            currentQuantity: 2,
          ),
          deviceModelIds: const [],
          variants: const [],
        );
        final unreferencedPid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Unused Dummy Item',
            category: 'Misc',
            buyingPrice: 10,
            sellingPrice: 20,
            currentQuantity: 1,
          ),
          deviceModelIds: const [],
          variants: const [],
        );

        final variants = await compatRepo.getVariantsForProduct(varPid);
        final usbc = variants.firstWhere((v) => v.variantLabel == 'USB-C');
        final lightning = variants.firstWhere(
          (v) => v.variantLabel == 'Lightning',
        );

        // Multi-item sale where secondaryPid is ONLY the 2nd item in items_json
        // (not stored in sales.product_id FK!)
        await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-SAFE-1',
            productId: varPid,
            productName: 'Power Adapter +1 items',
            quantity: 2,
            unitPrice: 900,
            buyingPrice: 500,
            totalAmount: 960,
            profit: 440,
            itemsJson: CartItem.encodeList([
              CartItem(
                productId: varPid,
                variantId: usbc.id,
                variantLabel: usbc.displaySummary,
                productName: 'Power Adapter',
                unitPrice: 900,
                buyingPrice: 500,
                quantity: 1,
                maxStock: 5,
              ),
              CartItem(
                productId: secondaryPid,
                productName: 'Cable Tie Pack',
                unitPrice: 60,
                buyingPrice: 20,
                quantity: 1,
                maxStock: 10,
              ),
            ]),
          ),
          requireVariantForVariantProducts: true,
        );

        // Reference investPid in investments
        await investRepo.addInvestment(
          Investment(
            description: 'Initial fixture purchase',
            amount: 600,
            type: 'product_purchase',
            productId: investPid,
          ),
        );

        // 1. Product referenced by sales.product_id blocked with RecordInUseException
        await expectLater(
          productRepo.deleteProductSafely(varPid),
          throwsA(isA<RecordInUseException>()),
        );
        expect(await productRepo.getProductById(varPid), isNotNull);

        // 2. Product referenced ONLY in multi-item sales.items_json blocked!
        await expectLater(
          productRepo.deleteProductSafely(secondaryPid),
          throwsA(isA<RecordInUseException>()),
        );
        expect(await productRepo.getProductById(secondaryPid), isNotNull);

        // 3. Product referenced by investments blocked!
        await expectLater(
          productRepo.deleteProductSafely(investPid),
          throwsA(isA<RecordInUseException>()),
        );

        // 4. Unreferenced product deletes cleanly
        final deletedCount = await productRepo.deleteProductSafely(
          unreferencedPid,
        );
        expect(deletedCount, 1);
        expect(await productRepo.getProductById(unreferencedPid), isNull);

        // 5. Removing referenced variant (USB-C) via saveProductWithDetails is blocked
        final loadedVarProd = (await productRepo.getProductById(varPid))!;
        await expectLater(
          productRepo.saveProductWithDetails(
            product: loadedVarProd,
            deviceModelIds: const [],
            variants: [lightning], // omits referenced USB-C
          ),
          throwsA(isA<RecordInUseException>()),
        );
        // Both variants still exist because transaction rolled back
        expect(await compatRepo.getVariantsForProduct(varPid), hasLength(2));

        // 6. Removing unreferenced variant (Lightning) succeeds while keeping USB-C ID
        await productRepo.saveProductWithDetails(
          product: loadedVarProd,
          deviceModelIds: const [],
          variants: [usbc],
        );
        final remainingVars = await compatRepo.getVariantsForProduct(varPid);
        expect(remainingVars, hasLength(1));
        expect(remainingVars.first.id, usbc.id);

        // 7. Safe supplier deletion: referenced supplier & balance>0 supplier blocked; clean supplier deleted
        final usedSupplierId = await supplierRepo.addSupplier(
          Supplier(name: 'Anker Wholesale', balance: 0),
        );
        final balanceSupplierId = await supplierRepo.addSupplier(
          Supplier(name: 'Pending Balance Supplier', balance: 1500),
        );
        final unusedSupplierId = await supplierRepo.addSupplier(
          Supplier(name: 'Unused Supplier', balance: 0),
        );

        await purchaseRepo.addPurchase(
          Purchase(
            supplierId: usedSupplierId,
            supplierName: 'Anker Wholesale',
            invoiceNo: 'PO-SAFE-1',
            totalAmount: 1000,
            paidAmount: 1000,
            dueAmount: 0,
            paymentStatus: 'Paid',
            items: [
              PurchaseItem(
                productId: varPid,
                variantId: usbc.id,
                variantLabel: usbc.displaySummary,
                productName: 'Power Adapter',
                quantity: 2,
                grossUnitCost: 500,
                costPrice: 500,
                subtotal: 1000,
              ),
            ],
          ),
        );

        await expectLater(
          supplierRepo.deleteSupplierSafely(usedSupplierId),
          throwsA(isA<RecordInUseException>()),
        );
        await expectLater(
          supplierRepo.deleteSupplierSafely(balanceSupplierId),
          throwsA(isA<RecordInUseException>()),
        );
        expect(await supplierRepo.deleteSupplierSafely(unusedSupplierId), 1);
        expect(await supplierRepo.getSupplierById(unusedSupplierId), isNull);
      },
    );

    test(
      'Cross-module inventory stock, low-stock, cost value, and retail value stay consistent across variant and simple products',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();

        // Variant product: V1 (qty 2, cost 100, sell 200+50=250), V2 (qty 1, cost 300, sell 200+100=300)
        // Total qty = 3 (< minStock 5 -> Low Stock)
        // Cost value = 2*100 + 1*300 = 500
        // Retail value = 2*250 + 1*300 = 800
        final varPid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'HDMI Cable',
            category: 'Cables',
            brand: 'Ugreen',
            buyingPrice: 999, // parent cost ignored for variant valuation
            sellingPrice: 200,
            currentQuantity: 3,
            minStockLevel: 5,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: '1.5m',
              stockQuantity: 2,
              buyingPrice: 100,
              priceAdjustment: 50,
            ),
            SellableProductVariant(
              variantLabel: '3m',
              stockQuantity: 1,
              buyingPrice: 300,
              priceAdjustment: 100,
            ),
          ],
        );

        // Simple product: qty 10 (>= minStock 5 -> In Stock), cost 40, sell 100
        // Cost value = 400, Retail value = 1000
        final simplePid = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Mouse Pad',
            category: 'Laptop Accessories',
            brand: 'Logitech',
            buyingPrice: 40,
            sellingPrice: 100,
            currentQuantity: 10,
            minStockLevel: 5,
          ),
          deviceModelIds: const [],
          variants: const [],
        );

        final totalCost = await productRepo.getTotalStockValue();
        final totalRetail = await productRepo.getTotalRetailValue();
        final lowStock = await productRepo.getLowStockProducts();
        final allProducts = await productRepo.getAllProducts();
        final variantsMap = await compatRepo.getVariantsMapForAllProducts();

        expect(totalCost, closeTo(900.0, 1e-6));
        expect(totalRetail, closeTo(1800.0, 1e-6));
        expect(lowStock.map((p) => p.id), [varPid]);

        final analytics = DashboardAnalytics.compute(
          preset: DashboardDatePreset.allTime,
          products: allProducts,
          lowStockProducts: lowStock,
          managedCategories: const [],
          sales: const [],
          purchases: const [],
          purchaseReturns: const [],
          udhaarCustomers: const [],
          suppliers: const [],
          inventoryCostValue: totalCost,
          inventoryRetailValue: totalRetail,
          totalReceivables: 0,
          totalPayables: 0,
          variantsMap: variantsMap,
        );

        expect(analytics.totalStockUnits, 13);
        expect(analytics.lowStockOnlyProducts.map((p) => p.id), [varPid]);
        expect(analytics.inStockCount, 1);
        expect(analytics.inventoryEstimatedMargin, closeTo(900.0, 1e-6));
        expect(
          StockUtils.effectiveStock(
            allProducts.firstWhere((p) => p.id == varPid),
            variantsMap[varPid]!,
          ),
          3,
        );
        expect(
          StockUtils.effectiveStock(
            allProducts.firstWhere((p) => p.id == simplePid),
            const [],
          ),
          10,
        );
      },
    );
  });

  group('Step 2.4 — PosScreen Widget Verification (Complete Sale Button & Stale Cart Block)', () {
    testWidgets(
      'PosScreen renders Complete Sale (F9) button, completes sale on click, and blocks stale overselling cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final productRepo = ProductRepository();
        final saleRepo = SaleRepository();

        final pid = await tester.runAsync(
          () => productRepo.saveProductWithDetails(
            product: Product(
              name: 'MagSafe Ring',
              category: 'Accessories',
              barcode: 'BC-MAG-01',
              buyingPrice: 120.0,
              sellingPrice: 300.0,
              currentQuantity: 2,
            ),
            deviceModelIds: const [],
            variants: const [],
          ),
        );

        await tester.pumpWidget(const MaterialApp(home: PosScreen()));
        await _pumpUntil(
          tester,
          () => find.text('MagSafe Ring').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Scan product into cart
        final scanField = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.hintText?.toLowerCase().contains('barcode') ??
                  false),
        );
        expect(scanField, findsOneWidget);
        await tester.enterText(scanField, 'BC-MAG-01');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _pumpUntil(
          tester,
          () => find.text('Clear').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Verify Complete Sale (F9) button is rendered
        final completeSaleBtn = find.text('Complete Sale (F9)');
        expect(completeSaleBtn, findsOneWidget);

        // Simulate concurrent stock depletion in SQLite behind POS's back (2 -> 0)
        await tester.runAsync(() => productRepo.updateStock(pid!, 0));

        // Tap Complete Sale (F9) -> MUST be blocked by live DB validation!
        await tester.ensureVisible(completeSaleBtn);
        await tester.tap(completeSaleBtn);
        await tester.pump();
        await _pumpUntil(
          tester,
          () => find.textContaining('out of stock').evaluate().isNotEmpty,
          maxAttempts: 40,
        );

        // Zero sales recorded because live stock check blocked the stale cart
        final salesAfterBlocked =
            (await tester.runAsync(() => saleRepo.getAllSales())) ?? [];
        expect(salesAfterBlocked, isEmpty);

        // Restock to 2 in SQLite, refresh cart via live barcode scan, and wait
        // for the SQLite lookup to clear the out-of-stock validation banner
        await tester.runAsync(() => productRepo.updateStock(pid!, 2));
        await tester.enterText(scanField, 'BC-MAG-01');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _pumpUntil(
          tester,
          () => find.textContaining('Remove it to proceed').evaluate().isEmpty,
          maxAttempts: 40,
        );
        await tester.pump(const Duration(milliseconds: 100));

        await tester.ensureVisible(completeSaleBtn);
        await tester.tap(completeSaleBtn);
        await tester.pump();

        List<Sale> sales = [];
        for (int i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          sales = (await tester.runAsync(() => saleRepo.getAllSales())) ?? [];
          if (sales.isNotEmpty) break;
        }

        // Dismiss success dialog if open
        await _pumpUntil(
          tester,
          () => find.text('New Sale').evaluate().isNotEmpty,
          maxAttempts: 20,
        );
        if (find.text('New Sale').evaluate().isNotEmpty) {
          await tester.tap(find.text('New Sale'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
        }

        expect(sales, hasLength(1));
        final afterProd = await tester.runAsync(
          () => productRepo.getProductById(pid!),
        );
        expect(afterProd!.currentQuantity, 0); // 2 sold from 2
      },
    );
  });
}
