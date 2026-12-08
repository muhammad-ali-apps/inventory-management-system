import 'dart:convert';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory/models/cart_item_model.dart';
import 'package:inventory/models/investment_model.dart';
import 'package:inventory/models/purchase_model.dart';
import 'package:inventory/models/sale_model.dart';
import 'package:inventory/models/sale_return_model.dart';
import 'package:inventory/screens/reports_screen.dart';
import 'package:inventory/services/report_pdf_service.dart';
import 'package:inventory/utils/accounting_display_utils.dart';
import 'package:inventory/utils/sales_accounting_utils.dart';

void main() {
  Sale makeSale({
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

  group('Phase B.4 — Reports & PDF Accounting Integration', () {
    test(
      'enforces Policy 3A pre-tax profit, Decision #3 variant-wise top products, Decision #4 physical stock movement, and generates valid PDF bytes',
      () async {
        final start = DateTime(2026, 6, 1);
        final end = DateTime(2026, 6, 30, 23, 59, 59, 999);

        final vRed = CartItem(
          productId: 10,
          variantId: 1,
          variantLabel: 'Red',
          productName: 'Phone Case',
          unitPrice: 500,
          buyingPrice: 200,
          quantity: 2,
          maxStock: 50,
        );
        final vBlue = CartItem(
          productId: 10,
          variantId: 2,
          variantLabel: 'Blue',
          productName: 'Phone Case',
          unitPrice: 500,
          buyingPrice: 200,
          quantity: 2,
          maxStock: 50,
        );

        // Active Sale 1: subtotal 2000, discount 200, tax 180 -> pre-tax 1800, invoice 1980, cogs 800
        final sale1 = makeSale(
          id: 1,
          saleDate: DateTime(2026, 6, 5, 10, 0),
          items: [vRed, vBlue],
          discount: 200,
          tax: 180,
          paidAmount: 980,
          dueAmount: 1000,
          customerId: 5,
          customerName: 'Hassan',
        );

        // Partial return of 1 Red case: cash 198 + balance deduct 297 = 495 total reversal
        // Pre-tax reversal = 495 * (1800 / 1980) = 450
        // Returned COGS = 200
        // Net pre-tax = 1350, net COGS = 600, gross profit = 750 (excludes tax!)
        final ret1 = SaleReturn(
          id: 11,
          saleId: 1,
          invoiceNo: 'INV-00001',
          customerName: 'Hassan',
          totalRefund: 198,
          balanceDeducted: 297,
          returnedCogs: 200,
          returnDate: DateTime(2026, 6, 10, 14, 0),
          reason: 'Color swap',
          itemsJson: CartItem.encodeList([vRed.copyWith(quantity: 1)]),
        );

        // Fully returned Sale 2 (excluded from financial KPIs, included in physical Stock Out per Decision #4)
        final fullRetItem = CartItem(
          productId: 20,
          productName: 'Screen Guard',
          unitPrice: 300,
          buyingPrice: 100,
          quantity: 3,
          maxStock: 50,
        );
        final sale2 = makeSale(
          id: 2,
          saleDate: DateTime(2026, 6, 6, 12, 0),
          items: [fullRetItem],
          paidAmount: 900,
          isReturned: 1,
        );
        final ret2 = SaleReturn(
          id: 12,
          saleId: 2,
          invoiceNo: 'INV-00002',
          customerName: 'Walk-in Customer',
          totalRefund: 900,
          balanceDeducted: 0,
          returnedCogs: 300,
          returnDate: DateTime(2026, 6, 12, 16, 0),
          reason: 'Full return',
          itemsJson: CartItem.encodeList([fullRetItem]),
        );

        final expense = Investment(
          id: 1,
          amount: 250,
          type: 'expense',
          description: 'Shop Electricity',
          date: DateTime(2026, 6, 15),
        );

        final periodAcc = SalesAccountingUtils.computePeriodAccounting(
          sales: [sale1, sale2],
          saleReturns: [ret1, ret2],
          investments: [expense],
          startDate: start,
          endDate: end,
        );

        // Verify strict Policy 3A & Policy 1A numbers
        expect(periodAcc.netPreTaxRevenue, closeTo(1350.0, 1e-6));
        expect(periodAcc.netCogs, closeTo(600.0, 1e-6));
        expect(periodAcc.grossProfit, closeTo(750.0, 1e-6));
        expect(periodAcc.operatingExpenses, closeTo(250.0, 1e-6));
        expect(periodAcc.netProfit, closeTo(500.0, 1e-6));
        expect(periodAcc.netPaidAmount, closeTo(782.0, 1e-6)); // 980 - 198
        expect(
          periodAcc.remainingAttributableDue,
          closeTo(703.0, 1e-6),
        ); // 1000 - 297
        expect(periodAcc.activeSalesCount, 1);
        expect(periodAcc.fullyReturnedSalesCount, 1);
        expect(periodAcc.netUnits, 3);

        // Verify Decision #3 variant-level top-selling parity
        final itemStats = SalesAccountingUtils.computeItemNetStats(
          sales: [sale1, sale2],
          saleReturns: [ret1, ret2],
          startDate: start,
          endDate: end,
        );
        expect(itemStats.length, 2);
        final itemRevSum = itemStats.fold<double>(
          0.0,
          (s, e) => s + (e.netPreTaxRevenue ?? 0.0),
        );
        final itemCogsSum = itemStats.fold<double>(
          0.0,
          (s, e) => s + (e.netCogs ?? 0.0),
        );
        final itemProfitSum = itemStats.fold<double>(
          0.0,
          (s, e) => s + (e.netProfit ?? 0.0),
        );
        expect(itemRevSum, closeTo(periodAcc.netPreTaxRevenue!, 1e-6));
        expect(itemCogsSum, closeTo(periodAcc.netCogs!, 1e-6));
        expect(itemProfitSum, closeTo(periodAcc.grossProfit!, 1e-6));

        // Build PDF with exact on-screen canonical snapshot
        final pdfData = ReportPdfData(
          periodLabel: 'June 2026',
          generatedAt: DateTime(2026, 6, 30, 18, 0),
          salesAccounting: periodAcc,
          inventoryCostValue: 5000,
          inventoryRetailValue: 8000,
          totalProductsCount: 2,
          lowStockCount: 0,
          trendPoints: const [
            ReportChartPoint(
              label: '05 Jun',
              title: '05 Jun 2026',
              amount: 1350.0,
              ordersCount: 1,
            ),
          ],
          topProducts: itemStats
              .map(
                (s) => ReportTopProduct(
                  productName: s.displayName,
                  unitsSold: s.netQuantity,
                  verifiedBasisUnitsSold: s.verifiedBasisNetQuantity,
                  revenue: s.netPreTaxRevenue,
                  verifiedBasisRevenue: s.verifiedBasisNetPreTaxRevenue,
                  isQuantityComplete: s.isQuantityComplete,
                  isRevenueComplete: s.isRevenueComplete,
                ),
              )
              .toList(),
          allPeriodSales: [sale1, sale2],
          periodSaleReturns: [ret1, ret2],
          periodPurchases: const <Purchase>[],
          periodPurchaseReturns: const <PurchaseReturn>[],
          periodInvestments: [expense],
          periodCustomerPayments: const <ReportCustomerPayment>[],
        );

        final bytes = await ReportPdfService().generateReportPdf(pdfData);
        expect(bytes, isNotEmpty);
        expect(utf8.decode(bytes.take(5).toList()), '%PDF-');
      },
    );

    test(
      'handles incomplete accounting (unknown legacy balance deduction, unknown returned COGS, invalid expense, empty return itemsJson) cleanly in PDF generation without crashing',
      () async {
        final start = DateTime(2026, 6, 1);
        final end = DateTime(2026, 6, 30, 23, 59, 59, 999);

        final item = CartItem(
          productId: 1,
          productName: 'Adapter',
          unitPrice: 1000,
          buyingPrice: 600,
          quantity: 2,
          maxStock: 10,
        );

        final legacySale = makeSale(
          id: 50,
          saleDate: DateTime(2026, 6, 10, 10, 0),
          items: [item],
          paidAmount: 1000,
          dueAmount: 1000,
          customerId: 8,
          customerName: 'Legacy Buyer',
        );

        final legacyRet = SaleReturn(
          id: 51,
          saleId: 50,
          invoiceNo: 'INV-00050',
          customerName: 'Legacy Buyer',
          totalRefund: 300,
          balanceDeducted: null, // unknown legacy deduction
          returnedCogs: null, // unknown legacy COGS
          returnDate: DateTime(2026, 6, 11, 10, 0),
          itemsJson: null, // empty items_json -> must NOT fabricate qty = 1
        );

        final badExpense = Investment(
          id: 9,
          amount: -100,
          type: 'expense',
          description: 'Corrupted Expense',
          date: DateTime(2026, 6, 12),
        );

        final periodAcc = SalesAccountingUtils.computePeriodAccounting(
          sales: [legacySale],
          saleReturns: [legacyRet],
          investments: [badExpense],
          startDate: start,
          endDate: end,
        );

        expect(periodAcc.netPreTaxRevenue, isNull);
        expect(periodAcc.netCogs, isNull);
        expect(periodAcc.grossProfit, isNull);
        expect(periodAcc.operatingExpenses, isNull);
        expect(periodAcc.netProfit, isNull);
        expect(periodAcc.remainingAttributableDue, isNull);
        expect(periodAcc.netUnits, isNull);
        expect(
          AccountingDisplayUtils.hasAnyIncompleteDimension(periodAcc),
          isTrue,
        );
        expect(
          AccountingDisplayUtils.buildPeriodWarningSummary(periodAcc),
          contains('unknown balance deduction'),
        );

        final pdfData = ReportPdfData(
          periodLabel: 'June 2026',
          generatedAt: DateTime(2026, 6, 30, 18, 0),
          salesAccounting: periodAcc,
          inventoryCostValue: 1000,
          inventoryRetailValue: 2000,
          totalProductsCount: 1,
          lowStockCount: 1,
          trendPoints: const [
            ReportChartPoint(
              label: '10 Jun',
              title: '10 Jun 2026',
              amount: null,
              verifiedBasisAmount: 0.0,
              isComplete: false,
              ordersCount: 1,
            ),
          ],
          topProducts: const [
            ReportTopProduct(
              productName: 'Adapter',
              unitsSold: null,
              verifiedBasisUnitsSold: 0,
              revenue: null,
              verifiedBasisRevenue: 0.0,
              isQuantityComplete: false,
              isRevenueComplete: false,
            ),
          ],
          allPeriodSales: [legacySale],
          periodSaleReturns: [legacyRet],
          periodPurchases: const <Purchase>[],
          periodPurchaseReturns: const <PurchaseReturn>[],
          periodInvestments: [badExpense],
          periodCustomerPayments: const <ReportCustomerPayment>[],
        );

        final bytes = await ReportPdfService().generateReportPdf(pdfData);
        expect(bytes, isNotEmpty);
        expect(utf8.decode(bytes.take(5).toList()), '%PDF-');
      },
    );

    test(
      'L3: reuses cached report date range and period label across midnight rollover instead of recomputing from generatedAt',
      () async {
        final june15Range = DateTimeRange(
          start: DateTime(2026, 6, 15, 0, 0, 0),
          end: DateTime(2026, 6, 15, 23, 59, 59, 999),
        );
        final generatedAfterMidnight = DateTime(2026, 6, 16, 0, 5);

        final item = CartItem(
          productId: 1,
          productName: 'Mouse',
          unitPrice: 500,
          buyingPrice: 300,
          quantity: 2,
          maxStock: 20,
        );
        final june15Sale = makeSale(
          id: 70,
          saleDate: DateTime(2026, 6, 15, 14, 0),
          items: [item],
          paidAmount: 1000,
        );
        final june15SaleRet = SaleReturn(
          id: 71,
          saleId: 70,
          invoiceNo: 'INV-00070',
          customerName: 'Walk-in Customer',
          totalRefund: 500,
          balanceDeducted: 0,
          returnedCogs: 300,
          returnDate: DateTime(2026, 6, 15, 18, 0),
          itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
        );
        final june16SaleRet = SaleReturn(
          id: 72,
          saleId: 70,
          invoiceNo: 'INV-00070',
          customerName: 'Walk-in Customer',
          totalRefund: 500,
          balanceDeducted: 0,
          returnedCogs: 300,
          returnDate: DateTime(2026, 6, 16, 0, 2),
          itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
        );

        final june15Purchase = Purchase(
          id: 1,
          invoiceNo: 'PO-001',
          supplierId: 1,
          supplierName: 'Supplier A',
          items: const [],
          totalAmount: 2000,
          paidAmount: 2000,
          dueAmount: 0,
          purchaseDate: DateTime(2026, 6, 15, 10, 0),
        );
        final june16Purchase = Purchase(
          id: 2,
          invoiceNo: 'PO-002',
          supplierId: 1,
          supplierName: 'Supplier A',
          items: const [],
          totalAmount: 3000,
          paidAmount: 3000,
          dueAmount: 0,
          purchaseDate: DateTime(2026, 6, 16, 0, 1),
        );

        final june15PurchaseRet = PurchaseReturn(
          id: 1,
          purchaseId: 1,
          supplierId: 1,
          supplierName: 'Supplier A',
          totalAmount: 400,
          returnDate: DateTime(2026, 6, 15, 16, 0),
        );
        final june16PurchaseRet = PurchaseReturn(
          id: 2,
          purchaseId: 2,
          supplierId: 1,
          supplierName: 'Supplier A',
          totalAmount: 600,
          returnDate: DateTime(2026, 6, 16, 0, 3),
        );

        final june15Expense = Investment(
          id: 1,
          amount: 150,
          type: 'expense',
          description: 'Tea',
          date: DateTime(2026, 6, 15, 17, 0),
        );
        final june16Expense = Investment(
          id: 2,
          amount: 250,
          type: 'expense',
          description: 'Midnight Delivery',
          date: DateTime(2026, 6, 16, 0, 4),
        );

        final periodAcc = SalesAccountingUtils.computePeriodAccounting(
          sales: [june15Sale],
          saleReturns: [june15SaleRet, june16SaleRet],
          investments: [june15Expense, june16Expense],
          startDate: june15Range.start,
          endDate: june15Range.end,
        );

        final pdfData = ReportsScreen.buildPdfDataFromSnapshot(
          activeRange: june15Range,
          periodLabel: 'Today (15 Jun 2026)',
          generatedAt: generatedAfterMidnight,
          salesAccounting: periodAcc,
          inventoryCostValue: 1000,
          inventoryRetailValue: 1500,
          totalProductsCount: 1,
          lowStockCount: 0,
          trendPoints: const [],
          topProducts: const [],
          allPeriodSales: [june15Sale],
          allSaleReturns: [june15SaleRet, june16SaleRet],
          allPurchases: [june15Purchase, june16Purchase],
          allPurchaseReturns: [june15PurchaseRet, june16PurchaseRet],
          allInvestments: [june15Expense, june16Expense],
          periodCustomerPayments: const [],
        );

        expect(pdfData.periodLabel, 'Today (15 Jun 2026)');
        expect(pdfData.generatedAt, generatedAfterMidnight);
        expect(pdfData.periodSaleReturns.map((r) => r.id).toList(), [71]);
        expect(pdfData.periodPurchases.map((p) => p.id).toList(), [1]);
        expect(pdfData.periodPurchaseReturns.map((r) => r.id).toList(), [1]);
        expect(pdfData.periodInvestments.map((e) => e.id).toList(), [1]);

        final bytes = await ReportPdfService().generateReportPdf(pdfData);
        expect(bytes, isNotEmpty);
        expect(utf8.decode(bytes.take(5).toList()), '%PDF-');
      },
    );

    test(
      'L4: treats missing or invalid return JSON quantities as unknown (0) without fabricating quantity 1 while preserving valid quantities',
      () async {
        final baseDate = DateTime(2026, 6, 15, 12, 0);
        final returns = <SaleReturn>[
          // Missing quantity key
          SaleReturn(
            id: 201,
            saleId: 1,
            invoiceNo: 'INV-00201',
            customerName: 'Cust A',
            totalRefund: 500,
            balanceDeducted: 0,
            returnDate: baseDate,
            itemsJson: jsonEncode([
              {
                'product_id': 1,
                'product_name': 'Charger',
                'unit_price': 500,
              },
            ]),
          ),
          // Null, negative, non-numeric, fractional quantities + non-map entry
          SaleReturn(
            id: 202,
            saleId: 2,
            invoiceNo: 'INV-00202',
            customerName: 'Cust B',
            totalRefund: 400,
            balanceDeducted: 0,
            returnDate: baseDate,
            itemsJson: jsonEncode([
              {'product_name': 'NullQty Item', 'quantity': null},
              {'product_name': 'NegQty Item', 'quantity': -2},
              {'product_name': 'StrQty Item', 'quantity': 'abc'},
              {'product_name': 'FracQty Item', 'quantity': 1.5},
              'corrupt-entry',
            ]),
          ),
          // Legitimate 0 and positive integer quantities
          SaleReturn(
            id: 203,
            saleId: 3,
            invoiceNo: 'INV-00203',
            customerName: 'Cust C',
            totalRefund: 900,
            balanceDeducted: 0,
            returnDate: baseDate,
            itemsJson: jsonEncode([
              {
                'product_name': 'Cable',
                'variant_label': 'USB-C',
                'quantity': 3,
                'unit_price': 300,
              },
              {
                'product_name': 'Free Pouch',
                'quantity': 0,
                'unit_price': 0,
              },
            ]),
          ),
          // Empty array, invalid JSON, and null itemsJson
          SaleReturn(
            id: 204,
            saleId: 4,
            invoiceNo: 'INV-00204',
            customerName: 'Cust D',
            totalRefund: 100,
            balanceDeducted: 0,
            returnDate: baseDate,
            itemsJson: '[]',
          ),
          SaleReturn(
            id: 205,
            saleId: 5,
            invoiceNo: 'INV-00205',
            customerName: 'Cust E',
            totalRefund: 100,
            balanceDeducted: 0,
            returnDate: baseDate,
            itemsJson: '{not-valid-json',
          ),
          SaleReturn(
            id: 206,
            saleId: 6,
            invoiceNo: 'INV-00206',
            customerName: 'Cust F',
            totalRefund: 100,
            balanceDeducted: 0,
            returnDate: baseDate,
            itemsJson: null,
          ),
        ];

        final periodAcc = SalesAccountingUtils.computePeriodAccounting(
          sales: const [],
          saleReturns: const [],
        );
        final pdfData = ReportPdfData(
          periodLabel: 'June 2026',
          generatedAt: baseDate,
          salesAccounting: periodAcc,
          inventoryCostValue: 1000,
          inventoryRetailValue: 2000,
          totalProductsCount: 1,
          lowStockCount: 0,
          trendPoints: const [],
          topProducts: const [],
          allPeriodSales: const [],
          periodSaleReturns: returns,
          periodPurchases: const [],
          periodPurchaseReturns: const [],
          periodInvestments: const [],
          periodCustomerPayments: const [],
        );

        final service = ReportPdfService();
        final summary = service.extractStockMovementSummary(pdfData);

        // Only the legitimate quantity = 3 item contributes to totalStockIn;
        // none of the missing/invalid entries fabricate quantity = 1.
        expect(summary.totalStockIn, 3);
        expect(
          summary.stockInLines.any(
            (l) => l.itemName == 'Charger (qty unknown)' && l.quantity == 0,
          ),
          isTrue,
        );
        expect(
          summary.stockInLines.any(
            (l) => l.itemName == 'NullQty Item (qty unknown)' && l.quantity == 0,
          ),
          isTrue,
        );
        expect(
          summary.stockInLines.any(
            (l) => l.itemName == 'NegQty Item (qty unknown)' && l.quantity == 0,
          ),
          isTrue,
        );
        expect(
          summary.stockInLines.any(
            (l) => l.itemName == 'StrQty Item (qty unknown)' && l.quantity == 0,
          ),
          isTrue,
        );
        expect(
          summary.stockInLines.any(
            (l) => l.itemName == 'FracQty Item (qty unknown)' && l.quantity == 0,
          ),
          isTrue,
        );
        expect(
          summary.stockInLines.any(
            (l) =>
                l.itemName == 'Cable (USB-C)' &&
                l.quantity == 3 &&
                (l.amount - 900.0).abs() < 1e-6,
          ),
          isTrue,
        );
        expect(
          summary.stockInLines.any(
            (l) => l.itemName == 'Free Pouch' && l.quantity == 0,
          ),
          isTrue,
        );

        final bytes = await service.generateReportPdf(pdfData);
        expect(bytes, isNotEmpty);
        expect(utf8.decode(bytes.take(5).toList()), '%PDF-');
      },
    );
  });
}
