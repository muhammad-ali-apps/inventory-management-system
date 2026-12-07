import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventory/models/cart_item_model.dart';
import 'package:inventory/models/investment_model.dart';
import 'package:inventory/models/sale_model.dart';
import 'package:inventory/models/sale_return_model.dart';
import 'package:inventory/utils/sales_accounting_utils.dart';

void main() {
  group('Per-Sale Accounting — Core Scenarios', () {
    test('1. Sale with no returns computes complete net revenue, COGS, profit, and due', () {
      final item = CartItem(
        productId: 10,
        productName: 'GaN Charger',
        unitPrice: 1000,
        buyingPrice: 600,
        quantity: 2,
        maxStock: 10,
      );
      final sale = Sale(
        id: 1,
        invoiceNo: 'INV-001',
        customerId: 5,
        productId: 10,
        productName: 'GaN Charger',
        quantity: 2,
        unitPrice: 1000,
        buyingPrice: 600,
        subtotal: 2000,
        discount: 100,
        tax: 0,
        totalAmount: 1900,
        paidAmount: 1000,
        dueAmount: 900,
        profit: 700,
        paymentStatus: 'Partial',
        itemsJson: CartItem.encodeList([item]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: const [],
      );

      expect(res.isFullyReturned, isFalse);
      expect(res.isPartiallyReturned, isFalse);
      expect(res.originalGrossAmount, 1900.0);
      expect(res.originalPreTaxRevenue, 1900.0);
      expect(res.originalCogs, 1200.0);
      expect(res.knownCashRefunds, 0.0);
      expect(res.knownBalanceDeductions, 0.0);
      expect(res.totalKnownEconomicReversal, 0.0);
      expect(res.preTaxReversal, 0.0);
      expect(res.netInvoiceSales, 1900.0);
      expect(res.netPreTaxRevenue, 1900.0);
      expect(res.returnedCogs, 0.0);
      expect(res.netCogs, 1200.0);
      expect(res.grossProfit, 700.0);
      expect(res.originalQuantity, 2);
      expect(res.netQuantity, 2);
      expect(res.remainingAttributableDue, 900.0);
      expect(res.netPaidAmount, 1000.0);
      expect(res.effectivePaymentStatus, 'Partial');
      expect(res.isRevenueComplete, isTrue);
      expect(res.isDuePaymentComplete, isTrue);
      expect(res.isCogsComplete, isTrue);
      expect(res.isProfitComplete, isTrue);
      expect(res.warnings, isEmpty);
    });

    test('2. Fully returned historical sale is excluded without double-counting or false legacy warnings', () {
      final item = CartItem(
        productId: 10,
        productName: 'Power Bank',
        unitPrice: 1500,
        buyingPrice: 900,
        quantity: 1,
        maxStock: 5,
      );
      final sale = Sale(
        id: 2,
        invoiceNo: 'INV-FULL-LEG',
        customerId: 7,
        productId: 10,
        productName: 'Power Bank',
        quantity: 1,
        unitPrice: 1500,
        buyingPrice: 900,
        totalAmount: 1500,
        paidAmount: 0,
        dueAmount: 1500,
        profit: 600,
        paymentStatus: 'Udhaar',
        itemsJson: CartItem.encodeList([item]),
        isReturned: 1,
      );
      // Pre-v9 legacy return row with NULL balance_deducted and NULL returned_cogs
      final legacyFullRet = SaleReturn(
        id: 20,
        saleId: 2,
        invoiceNo: 'INV-FULL-LEG',
        customerName: 'Legacy Buyer',
        totalRefund: 0,
        balanceDeducted: null,
        returnedCogs: null,
        itemsJson: null,
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [legacyFullRet],
      );

      expect(res.isFullyReturned, isTrue);
      expect(res.isPartiallyReturned, isFalse);
      expect(res.netInvoiceSales, 0.0);
      expect(res.netPreTaxRevenue, 0.0);
      expect(res.netCogs, 0.0);
      expect(res.grossProfit, 0.0);
      expect(res.netQuantity, 0);
      expect(res.remainingAttributableDue, 0.0);
      expect(res.netPaidAmount, 0.0);
      expect(res.effectivePaymentStatus, 'Returned');
      expect(res.unknownBalanceDeductionCount, 0);
      expect(res.unknownReturnedCogsCount, 0);
      expect(res.isRevenueComplete, isTrue);
      expect(res.isDuePaymentComplete, isTrue);
      expect(res.isCogsComplete, isTrue);
      expect(res.isProfitComplete, isTrue);
      expect(res.warnings, isEmpty);
    });

    test('3. One partial return reduces net revenue, COGS, profit, and units', () {
      final item = CartItem(
        productId: 11,
        productName: 'USB-C Hub',
        unitPrice: 500,
        buyingPrice: 300,
        quantity: 3,
        maxStock: 10,
      );
      final sale = Sale(
        id: 3,
        invoiceNo: 'INV-003',
        productId: 11,
        productName: 'USB-C Hub',
        quantity: 3,
        unitPrice: 500,
        buyingPrice: 300,
        totalAmount: 1500,
        paidAmount: 1500,
        dueAmount: 0,
        profit: 600,
        itemsJson: CartItem.encodeList([item]),
      );
      final ret = SaleReturn(
        id: 30,
        saleId: 3,
        invoiceNo: 'INV-003',
        customerName: 'Walk-in Customer',
        totalRefund: 500,
        balanceDeducted: 0.0,
        returnedCogs: 300.0,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [ret],
      );

      expect(res.isPartiallyReturned, isTrue);
      expect(res.netPreTaxRevenue, 1000.0);
      expect(res.returnedCogs, 300.0);
      expect(res.netCogs, 600.0);
      expect(res.grossProfit, 400.0);
      expect(res.netQuantity, 2);
      expect(res.netPaidAmount, 1000.0);
      expect(res.remainingAttributableDue, 0.0);
      expect(res.effectivePaymentStatus, 'Paid');
      expect(res.isProfitComplete, isTrue);
    });

    test('4. Multiple partial returns against one invoice accumulate accurately', () {
      final item = CartItem(
        productId: 12,
        productName: 'SSD Enclosure',
        unitPrice: 1000,
        buyingPrice: 650,
        quantity: 4,
        maxStock: 10,
      );
      final sale = Sale(
        id: 4,
        invoiceNo: 'INV-004',
        customerId: 9,
        productId: 12,
        productName: 'SSD Enclosure',
        quantity: 4,
        unitPrice: 1000,
        buyingPrice: 650,
        totalAmount: 4000,
        paidAmount: 1500,
        dueAmount: 2500,
        profit: 1400,
        paymentStatus: 'Partial',
        itemsJson: CartItem.encodeList([item]),
      );
      final ret1 = SaleReturn(
        id: 41,
        saleId: 4,
        invoiceNo: 'INV-004',
        customerName: 'Usman',
        totalRefund: 1000,
        balanceDeducted: 0.0,
        returnedCogs: 650.0,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );
      final ret2 = SaleReturn(
        id: 42,
        saleId: 4,
        invoiceNo: 'INV-004',
        customerName: 'Usman',
        totalRefund: 0.0,
        balanceDeducted: 2000.0,
        returnedCogs: 1300.0,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 2)]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [ret1, ret2],
      );

      expect(res.knownCashRefunds, 1000.0);
      expect(res.knownBalanceDeductions, 2000.0);
      expect(res.totalEconomicReversal, 3000.0);
      expect(res.preTaxReversal, 3000.0);
      expect(res.netPreTaxRevenue, 1000.0);
      expect(res.returnedCogs, 1950.0);
      expect(res.netCogs, 650.0);
      expect(res.grossProfit, 350.0);
      expect(res.netQuantity, 1);
      expect(res.netPaidAmount, 500.0);
      expect(res.remainingAttributableDue, 500.0);
      expect(res.effectivePaymentStatus, 'Partial');
    });

    test('5. Return is attributed to original sale date, not return date (quiet later period is never negative)', () {
      final item = CartItem(
        productId: 13,
        productName: 'HDMI Cable',
        unitPrice: 400,
        buyingPrice: 200,
        quantity: 3,
        maxStock: 10,
      );
      final janSale = Sale(
        id: 5,
        invoiceNo: 'INV-JAN',
        productId: 13,
        productName: 'HDMI Cable',
        quantity: 3,
        unitPrice: 400,
        buyingPrice: 200,
        totalAmount: 1200,
        paidAmount: 1200,
        dueAmount: 0,
        profit: 600,
        saleDate: DateTime(2026, 1, 30, 14, 0),
        itemsJson: CartItem.encodeList([item]),
      );
      final febReturn = SaleReturn(
        id: 50,
        saleId: 5,
        invoiceNo: 'INV-JAN',
        customerName: 'Walk-in Customer',
        totalRefund: 400,
        balanceDeducted: 0.0,
        returnedCogs: 200.0,
        returnDate: DateTime(2026, 2, 5, 11, 0),
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );

      // January period receives the partial return reduction on the January sale
      final janPeriod = SalesAccountingUtils.computePeriodAccounting(
        sales: [janSale],
        saleReturns: [febReturn],
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 31, 23, 59, 59),
      );
      expect(janPeriod.netPreTaxRevenue, 800.0);
      expect(janPeriod.netCogs, 400.0);
      expect(janPeriod.grossProfit, 400.0);
      expect(janPeriod.netUnits, 2);
      expect(janPeriod.periodReturnActivityCount, 0);

      // Quiet February period has ZERO net sales (never -400!), while return activity metadata tracks Feb 5
      final febPeriod = SalesAccountingUtils.computePeriodAccounting(
        sales: [janSale],
        saleReturns: [febReturn],
        startDate: DateTime(2026, 2, 1),
        endDate: DateTime(2026, 2, 28, 23, 59, 59),
      );
      expect(febPeriod.netPreTaxRevenue, 0.0);
      expect(febPeriod.netCogs, 0.0);
      expect(febPeriod.grossProfit, 0.0);
      expect(febPeriod.netUnits, 0);
      expect(febPeriod.activeSalesCount, 0);
      expect(febPeriod.periodReturnActivityCount, 1);
      expect(febPeriod.periodReturnActivityCashRefunds, 400.0);
    });
  });

  group('Pre-Tax Proportional Reversal (Policy 3)', () {
    test('6. Taxed sale calculates proportional pre-tax reversal and pre-tax gross profit', () {
      // 2 units @ 500 = 1000 pre-tax + 10% tax (100) = 1100 total; COGS = 600
      final item = CartItem(
        productId: 20,
        productName: 'Bluetooth Mouse',
        unitPrice: 500,
        buyingPrice: 300,
        quantity: 2,
        maxStock: 10,
      );
      final sale = Sale(
        id: 6,
        invoiceNo: 'INV-TAX',
        customerId: 12,
        productId: 20,
        productName: 'Bluetooth Mouse',
        quantity: 2,
        unitPrice: 500,
        buyingPrice: 300,
        subtotal: 1000,
        discount: 0,
        tax: 100,
        totalAmount: 1100,
        paidAmount: 600,
        dueAmount: 500,
        profit: 400,
        paymentStatus: 'Partial',
        itemsJson: CartItem.encodeList([item]),
      );
      // 1 unit returned: tax-inclusive reversal = 300 cash + 250 due = 550
      // Proportional pre-tax reversal = 550 * (1000 / 1100) = 500
      final ret = SaleReturn(
        id: 60,
        saleId: 6,
        invoiceNo: 'INV-TAX',
        customerName: 'Ali',
        totalRefund: 300,
        balanceDeducted: 250,
        returnedCogs: 300,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [ret],
      );

      expect(res.originalGrossAmount, 1100.0);
      expect(res.originalTax, 100.0);
      expect(res.originalPreTaxRevenue, 1000.0);
      expect(res.totalEconomicReversal, 550.0);
      expect(res.preTaxReversal, closeTo(500.0, 1e-9));
      expect(res.netInvoiceSales, closeTo(550.0, 1e-9));
      expect(res.netPreTaxRevenue, closeTo(500.0, 1e-9));
      expect(res.netCogs, closeTo(300.0, 1e-9));
      expect(res.grossProfit, closeTo(200.0, 1e-9));
    });

    test('7. Untaxed sale has preTaxReversal equal to totalReversal', () {
      final item = CartItem(
        productId: 21,
        productName: 'Mouse Pad',
        unitPrice: 300,
        buyingPrice: 120,
        quantity: 2,
        maxStock: 10,
      );
      final sale = Sale(
        id: 7,
        invoiceNo: 'INV-NOTAX',
        productId: 21,
        productName: 'Mouse Pad',
        quantity: 2,
        unitPrice: 300,
        buyingPrice: 120,
        tax: 0,
        totalAmount: 600,
        paidAmount: 600,
        dueAmount: 0,
        profit: 360,
        itemsJson: CartItem.encodeList([item]),
      );
      final ret = SaleReturn(
        id: 70,
        saleId: 7,
        invoiceNo: 'INV-NOTAX',
        customerName: 'Walk-in Customer',
        totalRefund: 300,
        balanceDeducted: 0.0,
        returnedCogs: 120.0,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [ret],
      );

      expect(res.totalEconomicReversal, 300.0);
      expect(res.preTaxReversal, 300.0);
      expect(res.netPreTaxRevenue, 300.0);
      expect(res.netInvoiceSales, 300.0);
      expect(res.grossProfit, 180.0);
    });

    test('8. Cash refund and balance deduction both known sum into economic reversal and update due/status', () {
      final item = CartItem(
        productId: 22,
        productName: 'Laptop Stand',
        unitPrice: 1000,
        buyingPrice: 550,
        quantity: 2,
        maxStock: 10,
      );
      final sale = Sale(
        id: 8,
        invoiceNo: 'INV-SPLIT',
        customerId: 14,
        productId: 22,
        productName: 'Laptop Stand',
        quantity: 2,
        unitPrice: 1000,
        buyingPrice: 550,
        totalAmount: 2000,
        paidAmount: 1400,
        dueAmount: 600,
        profit: 900,
        paymentStatus: 'Partial',
        itemsJson: CartItem.encodeList([item]),
      );
      final ret = SaleReturn(
        id: 80,
        saleId: 8,
        invoiceNo: 'INV-SPLIT',
        customerName: 'Sana',
        totalRefund: 400,
        balanceDeducted: 600,
        returnedCogs: 550,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [ret],
      );

      expect(res.knownCashRefunds, 400.0);
      expect(res.knownBalanceDeductions, 600.0);
      expect(res.totalEconomicReversal, 1000.0);
      expect(res.netPreTaxRevenue, 1000.0);
      expect(res.netCogs, 550.0);
      expect(res.grossProfit, 450.0);
      expect(res.netPaidAmount, 1000.0);
      expect(res.remainingAttributableDue, 0.0);
      expect(res.effectivePaymentStatus, 'Paid');
    });
  });

  group('Strict Incomplete Accounting & Independent Completeness (Policy 2)', () {
    test('9 & 12. Known cash refund with unknown historical balance deduction marks revenue/due incomplete while preserving cash refund, netPaid, and COGS', () {
      final item = CartItem(
        productId: 30,
        productName: 'Earbuds',
        unitPrice: 1000,
        buyingPrice: 600,
        quantity: 2,
        maxStock: 10,
      );
      final sale = Sale(
        id: 9,
        invoiceNo: 'INV-LEG-BAL',
        customerId: 15,
        productId: 30,
        productName: 'Earbuds',
        quantity: 2,
        unitPrice: 1000,
        buyingPrice: 600,
        totalAmount: 2000,
        paidAmount: 800,
        dueAmount: 1200,
        profit: 800,
        paymentStatus: 'Partial',
        itemsJson: CartItem.encodeList([item]),
      );
      // Pre-v9 legacy partial return: cash refund known (200), balanceDeducted NULL,
      // but items_json has verified buying_price (600) so COGS IS known!
      final legacyRet = SaleReturn(
        id: 90,
        saleId: 9,
        invoiceNo: 'INV-LEG-BAL',
        customerName: 'Hassan',
        totalRefund: 200,
        balanceDeducted: null,
        returnedCogs: null,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [legacyRet],
      );

      // Independently known figures preserved
      expect(res.knownCashRefunds, 200.0);
      expect(res.netPaidAmount, 600.0);
      expect(res.cogsCompleteness, AccountingCompleteness.complete);
      expect(res.returnedCogs, 600.0);
      expect(res.netCogs, 600.0);
      expect(res.netQuantity, 1);

      // Affected revenue, due/payment, and profit are strictly incomplete (null)
      expect(res.unknownBalanceDeductionCount, 1);
      expect(res.revenueCompleteness, AccountingCompleteness.incomplete);
      expect(res.duePaymentCompleteness, AccountingCompleteness.incomplete);
      expect(res.profitCompleteness, AccountingCompleteness.incomplete);
      expect(res.totalEconomicReversal, isNull);
      expect(res.preTaxReversal, isNull);
      expect(res.netPreTaxRevenue, isNull);
      expect(res.remainingAttributableDue, isNull);
      expect(res.effectivePaymentStatus, isNull);
      expect(res.grossProfit, isNull);
      expect(
        res.warnings.any(
          (w) => w.code == AccountingWarningCode.unknownLegacyBalanceDeduction,
        ),
        isTrue,
      );
    });

    test('10 & 11. Unknown returned COGS makes exact COGS/profit unavailable without invalidating independently known revenue and due', () {
      final sale = Sale(
        id: 10,
        invoiceNo: 'INV-UNK-COGS',
        customerId: 16,
        productId: 31,
        productName: 'Smart Watch',
        quantity: 2,
        unitPrice: 2000,
        buyingPrice: 1200,
        totalAmount: 4000,
        paidAmount: 2500,
        dueAmount: 1500,
        profit: 1600,
        paymentStatus: 'Partial',
        itemsJson: CartItem.encodeList([
          CartItem(
            productId: 31,
            productName: 'Smart Watch',
            unitPrice: 2000,
            buyingPrice: 1200,
            quantity: 2,
            maxStock: 5,
          ),
        ]),
      );
      // v9 return with explicit balanceDeducted=500, cash=1500, but returnedCogs=NULL
      final unknownCogsRet = SaleReturn(
        id: 100,
        saleId: 10,
        invoiceNo: 'INV-UNK-COGS',
        customerName: 'Nadia',
        totalRefund: 1500,
        balanceDeducted: 500.0,
        returnedCogs: null,
        itemsJson: jsonEncode([
          {
            'product_id': 31,
            'product_name': 'Smart Watch',
            'unit_price': 2000.0,
            'quantity': 1,
          },
        ]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [unknownCogsRet],
      );

      // Revenue & due/payment remain COMPLETE and exact!
      expect(res.revenueCompleteness, AccountingCompleteness.complete);
      expect(res.duePaymentCompleteness, AccountingCompleteness.complete);
      expect(res.netPreTaxRevenue, 2000.0);
      expect(res.remainingAttributableDue, 1000.0);
      expect(res.netPaidAmount, 1000.0);
      expect(res.effectivePaymentStatus, 'Partial');
      expect(res.netQuantity, 1);

      // COGS & profit are strictly INCOMPLETE (never fabricated as 0.0)
      expect(res.unknownReturnedCogsCount, 1);
      expect(res.cogsCompleteness, AccountingCompleteness.incomplete);
      expect(res.profitCompleteness, AccountingCompleteness.incomplete);
      expect(res.returnedCogs, isNull);
      expect(res.netCogs, isNull);
      expect(res.grossProfit, isNull);
      expect(
        res.warnings.any(
          (w) => w.code == AccountingWarningCode.unknownReturnedCogs,
        ),
        isTrue,
      );
    });
  });

  group('Legacy Single-Item Fallback & Item-Level Variant Statistics', () {
    test('13. Legacy single-item fallback when items_json == null handles valid cost and flags unreliable defaulted zero cost', () {
      // Valid legacy single-item sale (items_json == null, buyingPrice = 250)
      final validLegacy = Sale(
        id: 13,
        invoiceNo: 'INV-LEG-SINGLE',
        productId: 40,
        productName: 'Legacy Cable',
        quantity: 4,
        unitPrice: 400,
        buyingPrice: 250,
        totalAmount: 1600,
        paidAmount: 1600,
        dueAmount: 0,
        profit: 600,
        itemsJson: null,
      );
      final validRet = SaleReturn(
        id: 130,
        saleId: 13,
        invoiceNo: 'INV-LEG-SINGLE',
        customerName: 'Walk-in Customer',
        totalRefund: 400,
        balanceDeducted: 0.0,
        returnedCogs: 250.0,
        itemsJson: jsonEncode([
          {
            'product_id': 40,
            'product_name': 'Legacy Cable',
            'unit_price': 400.0,
            'buying_price': 250.0,
            'quantity': 1,
          },
        ]),
      );

      final resValid = SalesAccountingUtils.computeSaleAccounting(
        sale: validLegacy,
        saleReturns: [validRet],
      );
      expect(resValid.originalCogs, 1000.0);
      expect(resValid.netPreTaxRevenue, 1200.0);
      expect(resValid.netCogs, 750.0);
      expect(resValid.grossProfit, 450.0);
      expect(resValid.netQuantity, 3);
      expect(resValid.isProfitComplete, isTrue);

      // Unreliable legacy single-item sale: buyingPrice defaulted to 0.0 even
      // though profit (600) < pre-tax revenue (1600) -> original COGS is unknown!
      final unreliableLegacy = Sale(
        id: 131,
        invoiceNo: 'INV-LEG-BADCOST',
        productId: 40,
        productName: 'Legacy Cable',
        quantity: 4,
        unitPrice: 400,
        buyingPrice: 0.0,
        totalAmount: 1600,
        paidAmount: 1600,
        dueAmount: 0,
        profit: 600,
        itemsJson: null,
      );
      final resUnreliable = SalesAccountingUtils.computeSaleAccounting(
        sale: unreliableLegacy,
        saleReturns: const [],
      );
      expect(resUnreliable.isRevenueComplete, isTrue);
      expect(resUnreliable.netPreTaxRevenue, 1600.0);
      expect(resUnreliable.originalCogs, isNull);
      expect(resUnreliable.netCogs, isNull);
      expect(resUnreliable.grossProfit, isNull);
      expect(resUnreliable.cogsCompleteness, AccountingCompleteness.incomplete);
      expect(
        resUnreliable.warnings.any(
          (w) => w.code == AccountingWarningCode.unknownOriginalCogs,
        ),
        isTrue,
      );
    });

    test('14, 15, 16. Duplicate lines merge cleanly, different variants stay distinct, and multiple partial returns compute exact item net stats', () {
      final blackLine1 = CartItem(
        productId: 50,
        variantId: 501,
        variantLabel: 'Matte Black',
        productName: 'MagSafe Case',
        unitPrice: 1000,
        buyingPrice: 500,
        quantity: 2,
        maxStock: 10,
      );
      final blackLine2 = CartItem(
        productId: 50,
        variantId: 501,
        variantLabel: 'Matte Black',
        productName: 'MagSafe Case',
        unitPrice: 1000,
        buyingPrice: 500,
        quantity: 1,
        maxStock: 10,
      );
      final clearLine = CartItem(
        productId: 50,
        variantId: 502,
        variantLabel: 'Crystal Clear',
        productName: 'MagSafe Case',
        unitPrice: 1200,
        buyingPrice: 700,
        quantity: 2,
        maxStock: 10,
      );
      // Total: 3 Black @ 1000 (3000) + 2 Clear @ 1200 (2400) = 5400
      final sale = Sale(
        id: 14,
        invoiceNo: 'INV-VAR-MULTI',
        productId: 50,
        productName: 'MagSafe Case',
        quantity: 5,
        unitPrice: 1000,
        buyingPrice: 500,
        subtotal: 5400,
        totalAmount: 5400,
        paidAmount: 5400,
        dueAmount: 0,
        profit: 2500,
        itemsJson: CartItem.encodeList([blackLine1, blackLine2, clearLine]),
      );

      final ret1 = SaleReturn(
        id: 141,
        saleId: 14,
        invoiceNo: 'INV-VAR-MULTI',
        customerName: 'Walk-in Customer',
        totalRefund: 1000,
        balanceDeducted: 0.0,
        returnedCogs: 500.0,
        itemsJson: CartItem.encodeList([blackLine1.copyWith(quantity: 1)]),
      );
      final ret2 = SaleReturn(
        id: 142,
        saleId: 14,
        invoiceNo: 'INV-VAR-MULTI',
        customerName: 'Walk-in Customer',
        totalRefund: 2200,
        balanceDeducted: 0.0,
        returnedCogs: 1200.0,
        itemsJson: CartItem.encodeList([
          blackLine1.copyWith(quantity: 1),
          clearLine.copyWith(quantity: 1),
        ]),
      );

      final stats = SalesAccountingUtils.computeItemNetStats(
        sales: [sale],
        saleReturns: [ret1, ret2],
      );

      // Must remain 2 distinct variant entries (never merged into 1 product row!)
      expect(stats, hasLength(2));
      final blackStat = stats.firstWhere((s) => s.variantId == 501);
      final clearStat = stats.firstWhere((s) => s.variantId == 502);

      // Black: 2+1 = 3 gross, 1+1 = 2 returned -> 1 net, rev=1000, cogs=500, profit=500
      expect(blackStat.grossQuantity, 3);
      expect(blackStat.returnedQuantity, 2);
      expect(blackStat.netQuantity, 1);
      expect(blackStat.netPreTaxRevenue, closeTo(1000.0, 1e-6));
      expect(blackStat.netCogs, closeTo(500.0, 1e-6));
      expect(blackStat.netProfit, closeTo(500.0, 1e-6));

      // Clear: 2 gross, 1 returned -> 1 net, rev=1200, cogs=700, profit=500
      expect(clearStat.grossQuantity, 2);
      expect(clearStat.returnedQuantity, 1);
      expect(clearStat.netQuantity, 1);
      expect(clearStat.netPreTaxRevenue, closeTo(1200.0, 1e-6));
      expect(clearStat.netCogs, closeTo(700.0, 1e-6));
      expect(clearStat.netProfit, closeTo(500.0, 1e-6));
    });

    test('17. Item-level net revenue and COGS completeness propagate unknowns accurately', () {
      final itemA = CartItem(
        productId: 60,
        variantId: 601,
        variantLabel: 'Red',
        productName: 'Aux Cable',
        unitPrice: 500,
        buyingPrice: 200,
        quantity: 2,
        maxStock: 10,
      );
      final itemB = CartItem(
        productId: 61,
        productName: 'Screen Guard',
        unitPrice: 300,
        buyingPrice: 100,
        quantity: 2,
        maxStock: 10,
      );
      final sale = Sale(
        id: 17,
        invoiceNo: 'INV-ITEM-COMP',
        productId: 60,
        productName: 'Aux Cable',
        quantity: 4,
        unitPrice: 500,
        buyingPrice: 200,
        subtotal: 1600,
        totalAmount: 1600,
        paidAmount: 1600,
        dueAmount: 0,
        profit: 1000,
        itemsJson: CartItem.encodeList([itemA, itemB]),
      );
      // Partial return of 1 Red Aux Cable with unknown returned_cogs (NULL)
      final retUnknownCogs = SaleReturn(
        id: 170,
        saleId: 17,
        invoiceNo: 'INV-ITEM-COMP',
        customerName: 'Walk-in Customer',
        totalRefund: 500,
        balanceDeducted: 0.0,
        returnedCogs: null,
        itemsJson: jsonEncode([
          {
            'product_id': 60,
            'variant_id': 601,
            'variant_label': 'Red',
            'product_name': 'Aux Cable',
            'unit_price': 500.0,
            'quantity': 1,
          },
        ]),
      );

      final stats = SalesAccountingUtils.computeItemNetStats(
        sales: [sale],
        saleReturns: [retUnknownCogs],
      );
      final statA = stats.firstWhere((s) => s.productId == 60);
      final statB = stats.firstWhere((s) => s.productId == 61);

      // Item A: revenue complete (500), COGS & profit incomplete (null)
      expect(statA.netQuantity, 1);
      expect(statA.isRevenueComplete, isTrue);
      expect(statA.netPreTaxRevenue, closeTo(500.0, 1e-6));
      expect(statA.isCogsComplete, isFalse);
      expect(statA.netCogs, isNull);
      expect(statA.isProfitComplete, isFalse);
      expect(statA.netProfit, isNull);

      // Item B (untouched by unknown-COGS return): completely verified!
      expect(statB.netQuantity, 2);
      expect(statB.isRevenueComplete, isTrue);
      expect(statB.netPreTaxRevenue, closeTo(600.0, 1e-6));
      expect(statB.isCogsComplete, isTrue);
      expect(statB.netCogs, closeTo(200.0, 1e-6));
      expect(statB.isProfitComplete, isTrue);
      expect(statB.netProfit, closeTo(400.0, 1e-6));
    });
  });

  group('Zero Totals, Precision, Epsilon & Materially Invalid Data', () {
    test('18. Zero totalAmount sale handles safely without division by zero and rejects positive reversal', () {
      final freeItem = CartItem(
        productId: 70,
        productName: 'Promo Sticker',
        unitPrice: 0,
        buyingPrice: 0,
        quantity: 2,
        maxStock: 10,
      );
      final freeSale = Sale(
        id: 18,
        invoiceNo: 'INV-FREE',
        productId: 70,
        productName: 'Promo Sticker',
        quantity: 2,
        unitPrice: 0,
        buyingPrice: 0,
        totalAmount: 0,
        paidAmount: 0,
        dueAmount: 0,
        profit: 0,
        itemsJson: CartItem.encodeList([freeItem]),
      );
      final zeroRet = SaleReturn(
        id: 180,
        saleId: 18,
        invoiceNo: 'INV-FREE',
        customerName: 'Walk-in Customer',
        totalRefund: 0,
        balanceDeducted: 0.0,
        returnedCogs: 0.0,
        itemsJson: CartItem.encodeList([freeItem.copyWith(quantity: 1)]),
      );

      final resZero = SalesAccountingUtils.computeSaleAccounting(
        sale: freeSale,
        saleReturns: [zeroRet],
      );
      expect(resZero.isRevenueComplete, isTrue);
      expect(resZero.preTaxReversal, 0.0);
      expect(resZero.netPreTaxRevenue, 0.0);
      expect(resZero.netCogs, 0.0);
      expect(resZero.grossProfit, 0.0);
      expect(resZero.netQuantity, 1);

      // Positive reversal on Rs 0 sale MUST NOT divide by zero or succeed silently
      final invalidRet = SaleReturn(
        id: 181,
        saleId: 18,
        invoiceNo: 'INV-FREE',
        customerName: 'Walk-in Customer',
        totalRefund: 50,
        balanceDeducted: 0.0,
        returnedCogs: 0.0,
        itemsJson: CartItem.encodeList([freeItem.copyWith(quantity: 1)]),
      );
      final resInvalid = SalesAccountingUtils.computeSaleAccounting(
        sale: freeSale,
        saleReturns: [invalidRet],
      );
      expect(resInvalid.isRevenueComplete, isFalse);
      expect(resInvalid.netPreTaxRevenue, isNull);
      expect(
        resInvalid.warnings.any(
          (w) => w.code == AccountingWarningCode.invalidReversalExceedsSale,
        ),
        isTrue,
      );
    });

    test('19 & 21. Floating-point dust and epsilon boundaries never produce negative residuals', () {
      // Three-part decimal sum producing IEEE-754 dust: 0.1 + 0.2 = 0.30000000000000004
      final item = CartItem(
        productId: 80,
        productName: 'Decimal Item',
        unitPrice: 100.1,
        buyingPrice: 50.05,
        quantity: 3,
        maxStock: 10,
      );
      final sale = Sale(
        id: 19,
        invoiceNo: 'INV-FP',
        customerId: 20,
        productId: 80,
        productName: 'Decimal Item',
        quantity: 3,
        unitPrice: 100.1,
        buyingPrice: 50.05,
        totalAmount: 300.3,
        paidAmount: 100.1,
        dueAmount: 200.2,
        profit: 150.15,
        paymentStatus: 'Partial',
        itemsJson: CartItem.encodeList([item]),
      );
      final ret = SaleReturn(
        id: 190,
        saleId: 19,
        invoiceNo: 'INV-FP',
        customerName: 'Test',
        totalRefund: 100.1 + 0.0000001,
        balanceDeducted: 200.2 + 0.0000001,
        returnedCogs: 150.15 + 0.0000001,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 3)]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [ret],
      );

      expect(res.isRevenueComplete, isTrue);
      expect(res.isCogsComplete, isTrue);
      expect(res.isProfitComplete, isTrue);
      expect(res.netInvoiceSales, 0.0);
      expect(res.netPreTaxRevenue, 0.0);
      expect(res.netCogs, 0.0);
      expect(res.grossProfit, 0.0);
      expect(res.netPaidAmount, 0.0);
      expect(res.remainingAttributableDue, 0.0);
      expect(res.netQuantity, 0);
    });

    test('20. Materially invalid reversal, COGS, or returned quantity is never silently clamped into valid accounting', () {
      final item = CartItem(
        productId: 81,
        productName: 'Speaker',
        unitPrice: 500,
        buyingPrice: 300,
        quantity: 1,
        maxStock: 10,
      );
      final sale = Sale(
        id: 20,
        invoiceNo: 'INV-INVALID',
        productId: 81,
        productName: 'Speaker',
        quantity: 1,
        unitPrice: 500,
        buyingPrice: 300,
        totalAmount: 500,
        paidAmount: 500,
        dueAmount: 0,
        profit: 200,
        itemsJson: CartItem.encodeList([item]),
      );
      // Corrupted return exceeding totalAmount (900 > 500), COGS (500 > 300), and qty (2 > 1)
      final corruptedRet = SaleReturn(
        id: 200,
        saleId: 20,
        invoiceNo: 'INV-INVALID',
        customerName: 'Walk-in Customer',
        totalRefund: 900,
        balanceDeducted: 0.0,
        returnedCogs: 500.0,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 2)]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [corruptedRet],
      );

      expect(res.isRevenueComplete, isFalse);
      expect(res.isCogsComplete, isFalse);
      expect(res.isProfitComplete, isFalse);
      expect(res.isDuePaymentComplete, isFalse);
      expect(res.netPreTaxRevenue, isNull);
      expect(res.netCogs, isNull);
      expect(res.grossProfit, isNull);
      expect(res.netPaidAmount, isNull);
      expect(res.netQuantity, isNull);
      final codes = res.warnings.map((w) => w.code).toSet();
      expect(codes, contains(AccountingWarningCode.invalidReversalExceedsSale));
      expect(
        codes,
        contains(AccountingWarningCode.invalidReturnedCogsExceedsOriginal),
      );
      expect(
        codes,
        contains(AccountingWarningCode.invalidReturnedQuantityExceedsOriginal),
      );
      expect(codes, contains(AccountingWarningCode.invalidPaymentState));
    });
  });

  group('Period Aggregation & Completeness Propagation', () {
    test('22. Period aggregates propagate completeness independently, incorporate expenses, and are deterministic', () {
      final item = CartItem(
        productId: 90,
        productName: 'Keyboard',
        unitPrice: 1000,
        buyingPrice: 600,
        quantity: 2,
        maxStock: 20,
      );
      final d = DateTime(2026, 3, 10, 12, 0);

      // Sale A: clean complete sale (netPreTax=2000, netCogs=1200, profit=800)
      final saleA = Sale(
        id: 901,
        invoiceNo: 'INV-P1',
        productId: 90,
        productName: 'Keyboard',
        quantity: 2,
        unitPrice: 1000,
        buyingPrice: 600,
        totalAmount: 2000,
        paidAmount: 2000,
        dueAmount: 0,
        profit: 800,
        saleDate: d,
        itemsJson: CartItem.encodeList([item]),
      );

      // Sale B: partial return with unknown returned COGS, but COMPLETE revenue/due
      final saleB = Sale(
        id: 902,
        invoiceNo: 'INV-P2',
        customerId: 30,
        productId: 90,
        productName: 'Keyboard',
        quantity: 2,
        unitPrice: 1000,
        buyingPrice: 600,
        totalAmount: 2000,
        paidAmount: 1000,
        dueAmount: 1000,
        profit: 800,
        paymentStatus: 'Partial',
        saleDate: d,
        itemsJson: CartItem.encodeList([item]),
      );
      final retB = SaleReturn(
        id: 9020,
        saleId: 902,
        invoiceNo: 'INV-P2',
        customerName: 'Zain',
        totalRefund: 500,
        balanceDeducted: 500.0,
        returnedCogs: null,
        returnDate: d,
        itemsJson: jsonEncode([
          {
            'product_id': 90,
            'product_name': 'Keyboard',
            'unit_price': 1000.0,
            'quantity': 1,
          },
        ]),
      );

      // Sale C: fully returned legacy sale -> excluded cleanly (0 impact, 0 warnings)
      final saleC = Sale(
        id: 903,
        invoiceNo: 'INV-P3',
        customerId: 31,
        productId: 90,
        productName: 'Keyboard',
        quantity: 1,
        unitPrice: 1000,
        buyingPrice: 600,
        totalAmount: 1000,
        paidAmount: 0,
        dueAmount: 1000,
        profit: 400,
        saleDate: d,
        isReturned: 1,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );
      final retC = SaleReturn(
        id: 9030,
        saleId: 903,
        invoiceNo: 'INV-P3',
        customerName: 'Legacy',
        totalRefund: 0,
        balanceDeducted: null,
        returnedCogs: null,
        returnDate: d,
      );

      final expense = Investment(
        description: 'Shop Rent',
        amount: 300,
        type: 'expense',
        date: d,
      );
      final ownerCapital = Investment(
        description: 'Owner Capital',
        amount: 5000,
        type: 'other',
        date: d,
      );

      final period1 = SalesAccountingUtils.computePeriodAccounting(
        sales: [saleA, saleB, saleC],
        saleReturns: [retB, retC],
        startDate: DateTime(2026, 3, 1),
        endDate: DateTime(2026, 3, 31, 23, 59, 59),
        investments: [expense, ownerCapital],
      );
      final period2 = SalesAccountingUtils.computePeriodAccounting(
        sales: [saleA, saleB, saleC],
        saleReturns: [retB, retC],
        startDate: DateTime(2026, 3, 1),
        endDate: DateTime(2026, 3, 31, 23, 59, 59),
        investments: [expense, ownerCapital],
      );

      // Counts
      expect(period1.totalSalesCount, 3);
      expect(period1.activeSalesCount, 2);
      expect(period1.partiallyReturnedSalesCount, 1);
      expect(period1.fullyReturnedSalesCount, 1);
      expect(period1.netUnits, 3);
      expect(period1.unknownReturnedCogsRecordCount, 1);
      expect(period1.unknownBalanceDeductionRecordCount, 0);

      // Revenue & due/payment remain COMPLETE despite Sale B's unknown COGS!
      expect(period1.isRevenueComplete, isTrue);
      expect(period1.isDuePaymentComplete, isTrue);
      expect(period1.grossPreTaxRevenue, 4000.0);
      expect(period1.preTaxReversals, 1000.0);
      expect(period1.netPreTaxRevenue, 3000.0);
      expect(period1.knownCashRefunds, 500.0);
      expect(period1.knownBalanceDeductions, 500.0);
      expect(period1.remainingAttributableDue, 500.0);
      expect(period1.netPaidAmount, 2500.0);

      // COGS & profit are strictly INCOMPLETE (exact totals are null, verifiedBasis explicit)
      expect(period1.isCogsComplete, isFalse);
      expect(period1.isProfitComplete, isFalse);
      expect(period1.netCogs, isNull);
      expect(period1.grossProfit, isNull);
      expect(period1.netProfit, isNull);
      expect(period1.verifiedBasisNetCogs, 1200.0);
      expect(period1.verifiedBasisGrossProfit, 800.0);
      expect(period1.operatingExpenses, 300.0);
      expect(period1.operatingExpenseCount, 1);
      expect(period1.verifiedBasisNetProfit, 500.0);

      // Determinism: identical inputs produce identical outputs
      expect(period2.netPreTaxRevenue, period1.netPreTaxRevenue);
      expect(period2.verifiedBasisGrossProfit, period1.verifiedBasisGrossProfit);
      expect(period2.warnings.length, period1.warnings.length);

      // Adding a sale with unknown balance deduction invalidates period revenue & due
      final saleD = Sale(
        id: 904,
        invoiceNo: 'INV-P4',
        customerId: 32,
        productId: 90,
        productName: 'Keyboard',
        quantity: 1,
        unitPrice: 1000,
        buyingPrice: 600,
        totalAmount: 1000,
        paidAmount: 400,
        dueAmount: 600,
        profit: 400,
        saleDate: d,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );
      final retD = SaleReturn(
        id: 9040,
        saleId: 904,
        invoiceNo: 'INV-P4',
        customerName: 'Legacy2',
        totalRefund: 100,
        balanceDeducted: null,
        returnedCogs: null,
        returnDate: d,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );
      final periodWithUnknownBal = SalesAccountingUtils.computePeriodAccounting(
        sales: [saleA, saleD],
        saleReturns: [retD],
        startDate: DateTime(2026, 3, 1),
        endDate: DateTime(2026, 3, 31, 23, 59, 59),
      );
      expect(periodWithUnknownBal.isRevenueComplete, isFalse);
      expect(periodWithUnknownBal.isDuePaymentComplete, isFalse);
      expect(periodWithUnknownBal.isCogsComplete, isTrue);
      expect(periodWithUnknownBal.isProfitComplete, isFalse);
      expect(periodWithUnknownBal.netPreTaxRevenue, isNull);
      expect(periodWithUnknownBal.remainingAttributableDue, isNull);
      expect(periodWithUnknownBal.netCogs, 1200.0);
      expect(periodWithUnknownBal.unknownBalanceDeductionRecordCount, 1);
    });
  });

  group('Phase B.1 Hardening — M1–M3, L1–L3 & Date Boundaries', () {
    test('M1: Unmatched return item key flags invoice netQuantity null and marks item-level stats incomplete without affecting unrelated sales', () {
      final origItem = CartItem(
        productId: 100,
        variantId: 1001,
        variantLabel: 'Black',
        productName: 'Charger',
        unitPrice: 500,
        buyingPrice: 300,
        quantity: 2,
        maxStock: 10,
      );
      final saleWithMismatch = Sale(
        id: 1001,
        invoiceNo: 'INV-M1-BAD',
        productId: 100,
        productName: 'Charger',
        quantity: 2,
        unitPrice: 500,
        buyingPrice: 300,
        totalAmount: 1000,
        paidAmount: 1000,
        dueAmount: 0,
        profit: 400,
        itemsJson: CartItem.encodeList([origItem]),
      );
      // Corrupted/mismatched return references variantId 1002 (absent from original sale)
      final mismatchedRet = SaleReturn(
        id: 10010,
        saleId: 1001,
        invoiceNo: 'INV-M1-BAD',
        customerName: 'Walk-in Customer',
        totalRefund: 500,
        balanceDeducted: 0.0,
        returnedCogs: 300.0,
        itemsJson: CartItem.encodeList([
          origItem.copyWith(variantId: 1002, variantLabel: 'White', quantity: 1),
        ]),
      );

      // Unrelated clean sale in the same dataset must stay completely verified
      final otherItem = CartItem(
        productId: 101,
        productName: 'Cable',
        unitPrice: 200,
        buyingPrice: 80,
        quantity: 3,
        maxStock: 10,
      );
      final cleanSale = Sale(
        id: 1002,
        invoiceNo: 'INV-M1-CLEAN',
        productId: 101,
        productName: 'Cable',
        quantity: 3,
        unitPrice: 200,
        buyingPrice: 80,
        totalAmount: 600,
        paidAmount: 600,
        dueAmount: 0,
        profit: 360,
        itemsJson: CartItem.encodeList([otherItem]),
      );

      // Invoice-level check
      final saleAcc = SalesAccountingUtils.computeSaleAccounting(
        sale: saleWithMismatch,
        saleReturns: [mismatchedRet],
      );
      expect(saleAcc.netQuantity, isNull);
      expect(
        saleAcc.warnings.any(
          (w) => w.code == AccountingWarningCode.unmatchedReturnItem,
        ),
        isTrue,
      );

      // Item-level check: affected item is strictly incomplete (never falsely 100% retained!)
      final stats = SalesAccountingUtils.computeItemNetStats(
        sales: [saleWithMismatch, cleanSale],
        saleReturns: [mismatchedRet],
      );
      final affectedStat = stats.firstWhere((s) => s.productId == 100);
      expect(affectedStat.isQuantityComplete, isFalse);
      expect(affectedStat.netQuantity, isNull);
      expect(affectedStat.isRevenueComplete, isFalse);
      expect(affectedStat.netPreTaxRevenue, isNull);
      expect(affectedStat.isCogsComplete, isFalse);
      expect(affectedStat.netCogs, isNull);
      expect(affectedStat.isProfitComplete, isFalse);
      expect(affectedStat.netProfit, isNull);

      // Unrelated item remains 100% complete
      final cleanStat = stats.firstWhere((s) => s.productId == 101);
      expect(cleanStat.isQuantityComplete, isTrue);
      expect(cleanStat.netQuantity, 3);
      expect(cleanStat.isRevenueComplete, isTrue);
      expect(cleanStat.netPreTaxRevenue, 600.0);
      expect(cleanStat.isCogsComplete, isTrue);
      expect(cleanStat.netCogs, 240.0);
      expect(cleanStat.isProfitComplete, isTrue);
      expect(cleanStat.netProfit, 360.0);
    });

    test('M2: Zero-ceiling Rs 0 sale and walk-in sale reject sub-cent positive amounts (0.005, 0.01) while preserving +0.01 tolerance on positive ceilings', () {
      // 1. Rs 0 sale rejects 0.005 and 0.01 reversals
      for (final tiny in [0.005, 0.01]) {
        expect(
          SalesAccountingUtils.calculateProportionalPreTaxReversal(
            originalGrossAmount: 0.0,
            originalPreTaxRevenue: 0.0,
            totalReversal: tiny,
          ),
          isNull,
        );
      }

      final freeItem = CartItem(
        productId: 110,
        productName: 'Promo',
        unitPrice: 0,
        buyingPrice: 0,
        quantity: 1,
        maxStock: 10,
      );
      final zeroSale = Sale(
        id: 1101,
        invoiceNo: 'INV-M2-ZERO',
        productId: 110,
        productName: 'Promo',
        quantity: 1,
        unitPrice: 0,
        buyingPrice: 0,
        totalAmount: 0,
        paidAmount: 0,
        dueAmount: 0,
        profit: 0,
        itemsJson: CartItem.encodeList([freeItem]),
      );
      for (final tiny in [0.005, 0.01]) {
        final res = SalesAccountingUtils.computeSaleAccounting(
          sale: zeroSale,
          saleReturns: [
            SaleReturn(
              id: 11010,
              saleId: 1101,
              invoiceNo: 'INV-M2-ZERO',
              customerName: 'Walk-in Customer',
              totalRefund: tiny,
              balanceDeducted: 0.0,
              returnedCogs: 0.0,
              itemsJson: CartItem.encodeList([freeItem]),
            ),
          ],
        );
        expect(res.isRevenueComplete, isFalse);
        expect(res.netPreTaxRevenue, isNull);
        expect(res.isDuePaymentComplete, isFalse);
        expect(res.netPaidAmount, isNull);
        expect(
          res.warnings.any(
            (w) => w.code == AccountingWarningCode.invalidReversalExceedsSale,
          ),
          isTrue,
        );
      }

      // 2. Walk-in sale rejects 0.005 and 0.01 balance deductions
      final walkInItem = CartItem(
        productId: 111,
        productName: 'Case',
        unitPrice: 500,
        buyingPrice: 200,
        quantity: 1,
        maxStock: 10,
      );
      final walkInSale = Sale(
        id: 1102,
        invoiceNo: 'INV-M2-WALKIN',
        productId: 111,
        productName: 'Case',
        quantity: 1,
        unitPrice: 500,
        buyingPrice: 200,
        totalAmount: 500,
        paidAmount: 500,
        dueAmount: 0,
        profit: 300,
        itemsJson: CartItem.encodeList([walkInItem]),
      );
      for (final tiny in [0.005, 0.01]) {
        final res = SalesAccountingUtils.computeSaleAccounting(
          sale: walkInSale,
          saleReturns: [
            SaleReturn(
              id: 11020,
              saleId: 1102,
              invoiceNo: 'INV-M2-WALKIN',
              customerName: 'Walk-in Customer',
              totalRefund: 200,
              balanceDeducted: tiny,
              returnedCogs: 200.0,
              itemsJson: CartItem.encodeList([walkInItem]),
            ),
          ],
        );
        expect(res.isDuePaymentComplete, isFalse);
        expect(res.remainingAttributableDue, isNull);
        expect(res.effectivePaymentStatus, isNull);
        expect(
          res.warnings.any(
            (w) => w.code == AccountingWarningCode.invalidPaymentState,
          ),
          isTrue,
        );
      }

      // 3. Existing +0.01 tolerance on genuinely positive ceiling remains valid and clamped,
      //    while +0.02 beyond tolerance is rejected
      final tolOk = SalesAccountingUtils.computeSaleAccounting(
        sale: walkInSale,
        saleReturns: [
          SaleReturn(
            id: 11021,
            saleId: 1102,
            invoiceNo: 'INV-M2-WALKIN',
            customerName: 'Walk-in Customer',
            totalRefund: 500.008,
            balanceDeducted: 0.0,
            returnedCogs: 200.008,
            itemsJson: CartItem.encodeList([walkInItem]),
          ),
        ],
      );
      expect(tolOk.isRevenueComplete, isTrue);
      expect(tolOk.isCogsComplete, isTrue);
      expect(tolOk.isDuePaymentComplete, isTrue);
      expect(tolOk.netPreTaxRevenue, 0.0);
      expect(tolOk.netCogs, 0.0);
      expect(tolOk.netPaidAmount, 0.0);

      final tolExceeded = SalesAccountingUtils.computeSaleAccounting(
        sale: walkInSale,
        saleReturns: [
          SaleReturn(
            id: 11022,
            saleId: 1102,
            invoiceNo: 'INV-M2-WALKIN',
            customerName: 'Walk-in Customer',
            totalRefund: 500.02,
            balanceDeducted: 0.0,
            returnedCogs: 200.0,
            itemsJson: CartItem.encodeList([walkInItem]),
          ),
        ],
      );
      expect(tolExceeded.isRevenueComplete, isFalse);
      expect(tolExceeded.netPreTaxRevenue, isNull);
    });

    test('M3: Invalid returned COGS exceeding original COGS propagates to item-level COGS/profit incompleteness without affecting unrelated sales', () {
      final badItem = CartItem(
        productId: 120,
        productName: 'Earphone',
        unitPrice: 500,
        buyingPrice: 300,
        quantity: 2,
        maxStock: 10,
      );
      final badSale = Sale(
        id: 1201,
        invoiceNo: 'INV-M3-BAD',
        productId: 120,
        productName: 'Earphone',
        quantity: 2,
        unitPrice: 500,
        buyingPrice: 300,
        totalAmount: 1000,
        paidAmount: 1000,
        dueAmount: 0,
        profit: 400,
        itemsJson: CartItem.encodeList([badItem]),
      );
      // Corrupted persisted returnedCogs (800 > originalCogs 600) with valid qty 1
      final badCogsRet = SaleReturn(
        id: 12010,
        saleId: 1201,
        invoiceNo: 'INV-M3-BAD',
        customerName: 'Walk-in Customer',
        totalRefund: 500,
        balanceDeducted: 0.0,
        returnedCogs: 800.0,
        itemsJson: CartItem.encodeList([badItem.copyWith(quantity: 1)]),
      );

      final goodItem = CartItem(
        productId: 121,
        productName: 'Holder',
        unitPrice: 400,
        buyingPrice: 150,
        quantity: 2,
        maxStock: 10,
      );
      final goodSale = Sale(
        id: 1202,
        invoiceNo: 'INV-M3-GOOD',
        productId: 121,
        productName: 'Holder',
        quantity: 2,
        unitPrice: 400,
        buyingPrice: 150,
        totalAmount: 800,
        paidAmount: 800,
        dueAmount: 0,
        profit: 500,
        itemsJson: CartItem.encodeList([goodItem]),
      );

      final stats = SalesAccountingUtils.computeItemNetStats(
        sales: [badSale, goodSale],
        saleReturns: [badCogsRet],
      );
      final badStat = stats.firstWhere((s) => s.productId == 120);
      expect(badStat.isQuantityComplete, isTrue);
      expect(badStat.netQuantity, 1);
      expect(badStat.isRevenueComplete, isTrue);
      expect(badStat.netPreTaxRevenue, 500.0);
      expect(badStat.isCogsComplete, isFalse);
      expect(badStat.netCogs, isNull);
      expect(badStat.isProfitComplete, isFalse);
      expect(badStat.netProfit, isNull);

      final goodStat = stats.firstWhere((s) => s.productId == 121);
      expect(goodStat.isCogsComplete, isTrue);
      expect(goodStat.netCogs, 300.0);
      expect(goodStat.isProfitComplete, isTrue);
      expect(goodStat.netProfit, 500.0);
    });

    test('L1: Effective payment status reflects Unpaid when full paid amount is refunded in cash while attributable due remains', () {
      final item = CartItem(
        productId: 130,
        productName: 'Webcam',
        unitPrice: 500,
        buyingPrice: 300,
        quantity: 2,
        maxStock: 10,
      );
      final sale = Sale(
        id: 1301,
        invoiceNo: 'INV-L1-STAT',
        customerId: 40,
        productId: 130,
        productName: 'Webcam',
        quantity: 2,
        unitPrice: 500,
        buyingPrice: 300,
        totalAmount: 1000,
        paidAmount: 500,
        dueAmount: 500,
        profit: 400,
        paymentStatus: 'Partial',
        itemsJson: CartItem.encodeList([item]),
      );
      final cashRefundRet = SaleReturn(
        id: 13010,
        saleId: 1301,
        invoiceNo: 'INV-L1-STAT',
        customerName: 'Farhan',
        totalRefund: 500,
        balanceDeducted: 0.0,
        returnedCogs: 300.0,
        itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
      );

      final res = SalesAccountingUtils.computeSaleAccounting(
        sale: sale,
        saleReturns: [cashRefundRet],
      );
      expect(res.isDuePaymentComplete, isTrue);
      expect(res.netPaidAmount, 0.0);
      expect(res.remainingAttributableDue, 500.0);
      expect(res.effectivePaymentStatus, 'Unpaid');
    });

    test('L2 & L3: Invalid sale/return quantities, paid/due amounts, invalid totalAmount (grossInvoiceSales), and invalid expenses emit warnings without corrupting unrelated dimensions', () {
      final d = DateTime(2026, 4, 15, 10, 0);

      // 1. Invalid original sale quantity (legacy negative qty) & negative paid/due
      final badLegacyQtySale = Sale(
        id: 1401,
        invoiceNo: 'INV-L2-QTY',
        customerId: 41,
        productId: 140,
        productName: 'Broken Legacy',
        quantity: -2,
        unitPrice: 100,
        buyingPrice: 50,
        totalAmount: 200,
        paidAmount: -50,
        dueAmount: -10,
        profit: 100,
        saleDate: d,
        itemsJson: null,
      );
      final badQtyAcc = SalesAccountingUtils.computeSaleAccounting(
        sale: badLegacyQtySale,
        saleReturns: const [],
      );
      expect(badQtyAcc.isRevenueComplete, isTrue);
      expect(badQtyAcc.netPreTaxRevenue, 200.0);
      expect(badQtyAcc.isCogsComplete, isFalse);
      expect(badQtyAcc.netCogs, isNull);
      expect(badQtyAcc.netQuantity, isNull);
      expect(badQtyAcc.isDuePaymentComplete, isFalse);
      expect(badQtyAcc.netPaidAmount, isNull);
      expect(badQtyAcc.remainingAttributableDue, isNull);
      final badQtyCodes = badQtyAcc.warnings.map((w) => w.code).toSet();
      expect(badQtyCodes, contains(AccountingWarningCode.invalidSaleAmounts));
      expect(badQtyCodes, contains(AccountingWarningCode.invalidPaymentState));

      // 2. Invalid return item quantity (<= 0 in return items_json)
      final validItem = CartItem(
        productId: 141,
        productName: 'Valid Item',
        unitPrice: 500,
        buyingPrice: 250,
        quantity: 2,
        maxStock: 10,
      );
      final saleWithBadRetQty = Sale(
        id: 1402,
        invoiceNo: 'INV-L2-RETQTY',
        productId: 141,
        productName: 'Valid Item',
        quantity: 2,
        unitPrice: 500,
        buyingPrice: 250,
        totalAmount: 1000,
        paidAmount: 1000,
        dueAmount: 0,
        profit: 500,
        saleDate: d,
        itemsJson: CartItem.encodeList([validItem]),
      );
      final badRetQty = SaleReturn(
        id: 14020,
        saleId: 1402,
        invoiceNo: 'INV-L2-RETQTY',
        customerName: 'Walk-in Customer',
        totalRefund: 500,
        balanceDeducted: 0.0,
        returnedCogs: 250.0,
        returnDate: d,
        itemsJson: jsonEncode([
          {
            'product_id': 141,
            'product_name': 'Valid Item',
            'unit_price': 500.0,
            'buying_price': 250.0,
            'quantity': -1,
          },
        ]),
      );
      final badRetQtyAcc = SalesAccountingUtils.computeSaleAccounting(
        sale: saleWithBadRetQty,
        saleReturns: [badRetQty],
      );
      expect(badRetQtyAcc.netQuantity, isNull);
      expect(
        badRetQtyAcc.warnings.any(
          (w) => w.code == AccountingWarningCode.invalidReturnAmounts,
        ),
        isTrue,
      );

      // 3. Invalid totalAmount makes PeriodSalesAccountingResult.grossInvoiceSales null (L3)
      //    and invalid Investment expense emits invalidExpenseAmount & makes operatingExpenses/netProfit null (L2)
      final invalidTotalSale = Sale(
        id: 1403,
        invoiceNo: 'INV-L3-NEGTOT',
        productId: 141,
        productName: 'Valid Item',
        quantity: 1,
        unitPrice: 500,
        buyingPrice: 250,
        totalAmount: -100,
        paidAmount: 0,
        dueAmount: 0,
        profit: 0,
        saleDate: d,
        itemsJson: CartItem.encodeList([validItem.copyWith(quantity: 1)]),
      );
      final periodWithBadTotal = SalesAccountingUtils.computePeriodAccounting(
        sales: [saleWithBadRetQty, invalidTotalSale],
        saleReturns: const [],
        startDate: DateTime(2026, 4, 1),
        endDate: DateTime(2026, 4, 30, 23, 59, 59),
      );
      expect(periodWithBadTotal.grossInvoiceSales, isNull);
      expect(periodWithBadTotal.verifiedBasisGrossInvoiceSales, 1000.0);
      expect(periodWithBadTotal.grossPreTaxRevenue, isNull);
      expect(periodWithBadTotal.isRevenueComplete, isFalse);

      // Valid sale + negative/NaN expense: grossProfit stays complete, operatingExpenses & netProfit become null!
      final periodWithBadExpense = SalesAccountingUtils.computePeriodAccounting(
        sales: [saleWithBadRetQty],
        saleReturns: const [],
        startDate: DateTime(2026, 4, 1),
        endDate: DateTime(2026, 4, 30, 23, 59, 59),
        investments: [
          Investment(
            description: 'Valid Electricity',
            amount: 100,
            type: 'expense',
            date: d,
          ),
          Investment(
            description: 'Corrupted Negative Expense',
            amount: -50,
            type: 'expense',
            date: d,
          ),
          Investment(
            description: 'NaN Expense',
            amount: double.nan,
            type: 'expense',
            date: d,
          ),
        ],
      );
      expect(periodWithBadExpense.isProfitComplete, isFalse);
      expect(periodWithBadExpense.grossProfit, 500.0);
      expect(periodWithBadExpense.operatingExpenses, isNull);
      expect(periodWithBadExpense.verifiedBasisOperatingExpenses, 100.0);
      expect(periodWithBadExpense.netProfit, isNull);
      expect(periodWithBadExpense.verifiedBasisNetProfit, 400.0);
      expect(
        periodWithBadExpense.warnings
            .where((w) => w.code == AccountingWarningCode.invalidExpenseAmount)
            .length,
        2,
      );
    });

    test('Date boundaries: exact startDate and endDate are inclusive while 1ms outside are excluded', () {
      final item = CartItem(
        productId: 150,
        productName: 'Boundary Item',
        unitPrice: 100,
        buyingPrice: 60,
        quantity: 1,
        maxStock: 10,
      );
      final start = DateTime(2026, 5, 1, 0, 0, 0, 0);
      final end = DateTime(2026, 5, 31, 23, 59, 59, 999);

      Sale makeSale(int id, DateTime dt) => Sale(
        id: id,
        invoiceNo: 'INV-B-$id',
        productId: 150,
        productName: 'Boundary Item',
        quantity: 1,
        unitPrice: 100,
        buyingPrice: 60,
        totalAmount: 100,
        paidAmount: 100,
        dueAmount: 0,
        profit: 40,
        saleDate: dt,
        itemsJson: CartItem.encodeList([item]),
      );

      final beforeStart = makeSale(1, start.subtract(const Duration(milliseconds: 1)));
      final atStart = makeSale(2, start);
      final atEnd = makeSale(3, end);
      final afterEnd = makeSale(4, end.add(const Duration(milliseconds: 1)));

      final bounded = SalesAccountingUtils.computePeriodAccounting(
        sales: [beforeStart, atStart, atEnd, afterEnd],
        saleReturns: const [],
        startDate: start,
        endDate: end,
      );
      expect(bounded.activeSalesCount, 2);
      expect(bounded.netPreTaxRevenue, 200.0);
      expect(bounded.grossProfit, 80.0);

      // Open-ended bounds include all 4 sales
      final unbounded = SalesAccountingUtils.computePeriodAccounting(
        sales: [beforeStart, atStart, atEnd, afterEnd],
        saleReturns: const [],
      );
      expect(unbounded.activeSalesCount, 4);
      expect(unbounded.netPreTaxRevenue, 400.0);
    });
  });
}
