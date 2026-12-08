import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory/models/cart_item_model.dart';
import 'package:inventory/models/compatibility_models.dart';
import 'package:inventory/models/customer_model.dart';
import 'package:inventory/models/dashboard_models.dart';
import 'package:inventory/models/product_model.dart';
import 'package:inventory/models/purchase_model.dart';
import 'package:inventory/models/sale_model.dart';
import 'package:inventory/models/sale_return_model.dart';
import 'package:inventory/models/supplier_model.dart';
import 'package:inventory/utils/sales_accounting_utils.dart';

void main() {
  final refNow = DateTime(2026, 6, 15, 14, 0);

  Product makeProduct({
    required int id,
    required String name,
    String? brand,
    double buy = 100,
    double sell = 200,
    int stock = 20,
  }) {
    return Product(
      id: id,
      name: name,
      brand: brand,
      buyingPrice: buy,
      sellingPrice: sell,
      currentQuantity: stock,
      minStockLevel: 5,
      unit: 'pcs',
      deviceType: 'mobile',
    );
  }

  Sale makeMultiItemSale({
    required int id,
    required DateTime saleDate,
    required List<CartItem> items,
    double discount = 0.0,
    double tax = 0.0,
    double? paidAmount,
    double dueAmount = 0.0,
    int? customerId,
    String? customerName,
    int isReturned = 0,
  }) {
    final subtotal = items.fold<double>(0.0, (s, i) => s + i.subtotal);
    final total = subtotal - discount + tax;
    final cogs = items.fold<double>(
      0.0,
      (s, i) => s + (i.buyingPrice * i.quantity),
    );
    final qty = items.fold<int>(0, (s, i) => s + i.quantity);
    final paid = paidAmount ?? (total - dueAmount);
    return Sale(
      id: id,
      invoiceNo: 'INV-${id.toString().padLeft(5, '0')}',
      productId: items.first.productId,
      productName: items.length == 1
          ? items.first.displayName
          : '${items.first.productName} +${items.length - 1} items',
      quantity: qty,
      unitPrice: items.first.unitPrice,
      buyingPrice: items.first.buyingPrice,
      subtotal: subtotal,
      discount: discount,
      tax: tax,
      totalAmount: total,
      profit: (subtotal - discount) - cogs,
      paidAmount: paid,
      dueAmount: dueAmount,
      paymentStatus: dueAmount <= 0 ? 'Paid' : (paid > 0 ? 'Partial' : 'Unpaid'),
      paymentMethod: 'Cash',
      customerId: customerId,
      customerName: customerName,
      saleDate: saleDate,
      isReturned: isReturned,
      itemsJson: CartItem.encodeList(items),
    );
  }

  group('Phase B.3 — Dashboard Accounting Integration', () {
    test(
      'nets partial returns by original saleDate (Policy 1A), excludes tax from KPIs (Policy 3A), and never creates negative quiet-period sales',
      () {
        final p1 = makeProduct(id: 1, name: 'USB-C Cable', brand: 'Anker');
        final itemBlack = CartItem(
          productId: 1,
          variantId: 101,
          variantLabel: 'Black 1m',
          productName: 'USB-C Cable',
          unitPrice: 500,
          buyingPrice: 300,
          quantity: 2,
          maxStock: 50,
        );
        final itemWhite = CartItem(
          productId: 1,
          variantId: 102,
          variantLabel: 'White 2m',
          productName: 'USB-C Cable',
          unitPrice: 500,
          buyingPrice: 300,
          quantity: 2,
          maxStock: 50,
        );

        // Sale in May: subtotal 2000, tax 200 -> totalAmount 2200, preTax 2000, cogs 1200
        final maySale = makeMultiItemSale(
          id: 10,
          saleDate: DateTime(2026, 5, 20, 10, 0),
          items: [itemBlack, itemWhite],
          tax: 200,
          paidAmount: 1200,
          dueAmount: 1000,
          customerId: 7,
          customerName: 'Ali',
        );

        // Partial return processed in June (1 Black 1m returned):
        // Cash refund 250 + Balance deduct 300 = 550 total economic reversal
        // Proportional pre-tax reversal = 550 * (2000 / 2200) = 500
        // Returned COGS = 300 -> net pre-tax = 1500, net COGS = 900, gross profit = 600
        final juneReturn = SaleReturn(
          id: 1,
          saleId: 10,
          invoiceNo: 'INV-00010',
          customerName: 'Ali',
          totalRefund: 250,
          balanceDeducted: 300,
          returnedCogs: 300,
          returnDate: DateTime(2026, 6, 15, 11, 0),
          itemsJson: CartItem.encodeList([itemBlack.copyWith(quantity: 1)]),
        );

        // 1. Check May period: nets the June return back onto the May sale!
        final mayView = DashboardAnalytics.compute(
          preset: DashboardDatePreset.custom,
          customRange: DateTimeRange(
            start: DateTime(2026, 5, 1),
            end: DateTime(2026, 5, 31),
          ),
          products: [p1],
          lowStockProducts: const [],
          managedCategories: const <AccessoryCategory>[],
          sales: [maySale],
          saleReturns: [juneReturn],
          purchases: const <Purchase>[],
          purchaseReturns: const <PurchaseReturn>[],
          udhaarCustomers: const <Customer>[],
          suppliers: const <Supplier>[],
          inventoryCostValue: 2000,
          inventoryRetailValue: 4000,
          totalReceivables: 700,
          totalPayables: 0,
          referenceNow: refNow,
        );

        expect(mayView.periodSales, closeTo(1500.0, 1e-6));
        expect(mayView.periodSalesProfit, closeTo(600.0, 1e-6));
        expect(mayView.periodSalesCount, 1);
        expect(mayView.periodReturnActivityCount, 0);
        expect(mayView.hasSalesAccountingWarnings, isFalse);

        // Variant-level top-selling granularity (Decision #3): Black 1m and White 2m stay separate!
        expect(mayView.topSellingProducts.length, 2);
        final whiteStat = mayView.topSellingProducts.firstWhere(
          (t) => t.variantId == 102,
        );
        final blackStat = mayView.topSellingProducts.firstWhere(
          (t) => t.variantId == 101,
        );
        expect(whiteStat.displayName, 'USB-C Cable (White 2m)');
        expect(whiteStat.unitsSold, 2);
        expect(whiteStat.revenue, closeTo(1000.0, 1e-6));
        expect(blackStat.displayName, 'USB-C Cable (Black 1m)');
        expect(blackStat.unitsSold, 1);
        expect(blackStat.revenue, closeTo(500.0, 1e-6));

        // Brand performance sums both netted variants
        expect(mayView.brandPerformance.length, 1);
        expect(mayView.brandPerformance.first.brand, 'Anker');
        expect(mayView.brandPerformance.first.unitsSold, 3);
        expect(mayView.brandPerformance.first.revenue, closeTo(1500.0, 1e-6));
        expect(mayView.brandPerformance.first.profit, closeTo(600.0, 1e-6));

        // Chart bucket sum matches period net pre-tax revenue
        final bucketSum = mayView.chartBuckets.fold<double>(
          0.0,
          (sum, b) => sum + (b.salesTotal ?? 0.0),
        );
        expect(bucketSum, closeTo(1500.0, 1e-6));

        // Recent Transactions reflects partial return cleanly
        expect(mayView.recentTransactions.length, 1);
        final tx = mayView.recentTransactions.first;
        expect(tx.isPartiallyReturnedSale, isTrue);
        expect(tx.statusLabel, 'Partial Return');
        expect(tx.netAmount, closeTo(1650.0, 1e-6)); // 2200 - 550
        expect(tx.profit, closeTo(600.0, 1e-6));
        expect(tx.returnedAmount, closeTo(550.0, 1e-6));

        // 2. Check quiet June period (return happened today, no new sales today):
        // Sales/profit MUST remain 0.0 (never negative), while return activity records 1 return!
        final juneView = DashboardAnalytics.compute(
          preset: DashboardDatePreset.today,
          products: [p1],
          lowStockProducts: const [],
          managedCategories: const <AccessoryCategory>[],
          sales: [maySale],
          saleReturns: [juneReturn],
          purchases: const <Purchase>[],
          purchaseReturns: const <PurchaseReturn>[],
          udhaarCustomers: const <Customer>[],
          suppliers: const <Supplier>[],
          inventoryCostValue: 2000,
          inventoryRetailValue: 4000,
          totalReceivables: 700,
          totalPayables: 0,
          referenceNow: refNow,
        );

        expect(juneView.todaySales, 0.0);
        expect(juneView.todaySalesProfit, 0.0);
        expect(juneView.periodSales, 0.0);
        expect(juneView.periodReturnActivityCount, 1);
        expect(juneView.periodReturnActivityCashRefunds, closeTo(250.0, 1e-6));
      },
    );

    test(
      'propagates Policy 2A incomplete accounting cleanly across KPIs, trend %, chart buckets, top products, brands, and recent transactions',
      () {
        final p1 = makeProduct(id: 1, name: 'Power Bank', brand: 'Baseus');
        final p2 = makeProduct(id: 2, name: 'Mouse', brand: 'Logitech');

        final item1 = CartItem(
          productId: 1,
          productName: 'Power Bank',
          unitPrice: 1000,
          buyingPrice: 600,
          quantity: 2,
          maxStock: 20,
        );
        final item2 = CartItem(
          productId: 2,
          productName: 'Mouse',
          unitPrice: 500,
          buyingPrice: 300,
          quantity: 1,
          maxStock: 20,
        );

        // Sale 1 (today): customer-linked with legacy NULL balance_deducted return
        final legacySale = makeMultiItemSale(
          id: 20,
          saleDate: DateTime(2026, 6, 15, 9, 0),
          items: [item1],
          paidAmount: 1000,
          dueAmount: 1000,
          customerId: 99,
          customerName: 'Legacy Customer',
        );
        final legacyReturn = SaleReturn(
          id: 2,
          saleId: 20,
          invoiceNo: 'INV-00020',
          customerName: 'Legacy Customer',
          totalRefund: 500,
          balanceDeducted: null, // pre-v9 unknown!
          returnedCogs: 600,
          returnDate: DateTime(2026, 6, 15, 10, 0),
          itemsJson: CartItem.encodeList([item1.copyWith(quantity: 1)]),
        );

        // Sale 2 (today): clean complete sale
        final cleanSale = makeMultiItemSale(
          id: 21,
          saleDate: DateTime(2026, 6, 15, 11, 0),
          items: [item2],
          paidAmount: 500,
          dueAmount: 0,
        );

        // Previous period sale (June 14): clean sale so previous revenue is known (500)
        final prevSale = makeMultiItemSale(
          id: 22,
          saleDate: DateTime(2026, 6, 14, 11, 0),
          items: [item2],
          paidAmount: 500,
          dueAmount: 0,
        );

        final view = DashboardAnalytics.compute(
          preset: DashboardDatePreset.today,
          products: [p1, p2],
          lowStockProducts: const [],
          managedCategories: const <AccessoryCategory>[],
          sales: [legacySale, cleanSale, prevSale],
          saleReturns: [legacyReturn],
          purchases: const <Purchase>[],
          purchaseReturns: const <PurchaseReturn>[],
          udhaarCustomers: const <Customer>[],
          suppliers: const <Supplier>[],
          inventoryCostValue: 2000,
          inventoryRetailValue: 4000,
          totalReceivables: 0,
          totalPayables: 0,
          referenceNow: refNow,
        );

        // Revenue and profit MUST be null (incomplete) rather than silently treating NULL deduction as 0
        expect(view.todaySales, isNull);
        expect(view.todaySalesVerifiedBasis, closeTo(500.0, 1e-6));
        expect(view.todayIncompleteRevenueCount, 1);
        expect(view.todaySalesProfit, isNull);
        expect(view.todaySalesProfitVerifiedBasis, closeTo(200.0, 1e-6));
        expect(view.todayIncompleteProfitCount, 1);
        expect(view.periodSales, isNull);
        expect(view.salesTrendPercent, isNull);
        expect(view.hasSalesAccountingWarnings, isTrue);

        // COGS remains complete independently (Policy 2A)
        expect(
          view.periodSalesAccounting.cogsCompleteness,
          AccountingCompleteness.complete,
        );
        expect(view.periodSalesAccounting.netCogs, closeTo(900.0, 1e-6));

        // Chart bucket containing legacySale is marked incomplete while carrying verified basis
        final slot8to12 = view.chartBuckets[2]; // 8a-12p
        expect(slot8to12.isSalesComplete, isFalse);
        expect(slot8to12.salesTotal, isNull);
        expect(slot8to12.verifiedBasisSalesTotal, closeTo(500.0, 1e-6));
        expect(slot8to12.incompleteSalesCount, 1);

        // Top products: Baseus Power Bank is incomplete; Logitech Mouse stays complete
        final pbStat = view.topSellingProducts.firstWhere(
          (t) => t.productId == 1,
        );
        final mouseStat = view.topSellingProducts.firstWhere(
          (t) => t.productId == 2,
        );
        expect(pbStat.isRevenueComplete, isFalse);
        expect(pbStat.revenue, isNull);
        expect(mouseStat.isRevenueComplete, isTrue);
        expect(mouseStat.revenue, closeTo(500.0, 1e-6));

        // Brand performance propagates incompleteness per brand without tainting unrelated brands
        final baseus = view.brandPerformance.firstWhere(
          (b) => b.brand == 'Baseus',
        );
        final logitech = view.brandPerformance.firstWhere(
          (b) => b.brand == 'Logitech',
        );
        expect(baseus.isRevenueComplete, isFalse);
        expect(baseus.revenue, isNull);
        expect(baseus.incompleteItemCount, 1);
        expect(logitech.isRevenueComplete, isTrue);
        expect(logitech.revenue, closeTo(500.0, 1e-6));

        // Recent transaction for legacySale flags incomplete amount & profit
        final legacyTx = view.recentTransactions.firstWhere(
          (t) => t.sale?.id == 20,
        );
        expect(legacyTx.isAmountIncomplete, isTrue);
        expect(legacyTx.isProfitIncomplete, isTrue);
        expect(legacyTx.netAmount, isNull);
        expect(legacyTx.profit, isNull);
      },
    );

    test(
      'computes exact salesTrendPercent on netted pre-tax revenue when both periods are complete',
      () {
        final item = CartItem(
          productId: 1,
          productName: 'Charger',
          unitPrice: 1000,
          buyingPrice: 600,
          quantity: 1,
          maxStock: 20,
        );
        // Previous day (June 14): 1000 pre-tax
        final prevSale = makeMultiItemSale(
          id: 30,
          saleDate: DateTime(2026, 6, 14, 10, 0),
          items: [item],
          tax: 100,
          paidAmount: 1100,
        );
        // Today (June 15): 2000 pre-tax, partial return of 500 pre-tax -> 1500 net pre-tax (+50%)
        final todaySale = makeMultiItemSale(
          id: 31,
          saleDate: DateTime(2026, 6, 15, 10, 0),
          items: [item.copyWith(quantity: 2)],
          tax: 200,
          paidAmount: 2200,
        );
        final todayRet = SaleReturn(
          id: 3,
          saleId: 31,
          invoiceNo: 'INV-00031',
          customerName: 'Walk-in Customer',
          totalRefund: 550, // 550 * (2000/2200) = 500 pre-tax
          balanceDeducted: 0,
          returnedCogs: 300,
          returnDate: DateTime(2026, 6, 15, 12, 0),
          itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
        );

        final view = DashboardAnalytics.compute(
          preset: DashboardDatePreset.today,
          products: [makeProduct(id: 1, name: 'Charger')],
          lowStockProducts: const [],
          managedCategories: const <AccessoryCategory>[],
          sales: [prevSale, todaySale],
          saleReturns: [todayRet],
          purchases: const <Purchase>[],
          purchaseReturns: const <PurchaseReturn>[],
          udhaarCustomers: const <Customer>[],
          suppliers: const <Supplier>[],
          inventoryCostValue: 1000,
          inventoryRetailValue: 2000,
          totalReceivables: 0,
          totalPayables: 0,
          referenceNow: refNow,
        );

        expect(view.periodSales, closeTo(1500.0, 1e-6));
        expect(view.salesTrendPercent, closeTo(50.0, 1e-6));
      },
    );
  });
}
