import 'dart:convert';

import '../models/investment_model.dart';
import '../models/sale_model.dart';
import '../models/sale_return_model.dart';

/// Completeness status for an independent accounting dimension (revenue,
/// due/payment, COGS, or profit).
enum AccountingCompleteness {
  /// All underlying values are verified and consistent.
  complete,

  /// At least one underlying value is unknown (e.g., legacy NULL) or
  /// materially invalid, so the exact total cannot be established.
  incomplete,
}

/// Structured warning codes describing why an accounting dimension is
/// incomplete or flagged for audit attention.
enum AccountingWarningCode {
  unknownLegacyBalanceDeduction,
  unknownReturnedCogs,
  unknownOriginalCogs,
  unknownReturnItemQuantities,
  unmatchedReturnItem,
  invalidSaleAmounts,
  invalidReturnAmounts,
  invalidReversalExceedsSale,
  invalidReturnedCogsExceedsOriginal,
  invalidReturnedQuantityExceedsOriginal,
  invalidPaymentState,
  invalidExpenseAmount,
}

/// Immutable audit warning emitted by [SalesAccountingUtils].
class AccountingWarning {
  final AccountingWarningCode code;
  final int? saleId;
  final int? returnId;
  final String message;

  const AccountingWarning({
    required this.code,
    this.saleId,
    this.returnId,
    required this.message,
  });
}

/// Canonical per-sale accounting result implementing Schema v9 Policies 1–3:
/// - Policy 1: Sale-aligned netting (all partial returns linked to this sale
///   are attributed to this sale regardless of return date).
/// - Policy 2: Strict incomplete accounting with independent completeness
///   tracking for revenue, due/payment, COGS, and profit; fully returned
///   invoices (`isReturned == 1`) are excluded without double-counting or
///   false legacy-unknown warnings.
/// - Policy 3: Pre-tax revenue (`totalAmount - tax`) and proportional pre-tax
///   return reversal (`totalReversal * originalPreTaxRevenue / totalAmount`).
class SaleAccountingResult {
  final Sale sale;
  final List<SaleReturn> returns;

  final bool isFullyReturned;
  final bool isPartiallyReturned;

  // Original sale figures
  final double originalGrossAmount;
  final double originalTax;
  final double? originalPreTaxRevenue;
  final double? originalCogs;
  final int originalQuantity;

  // Return figures (tax-inclusive economic components vs pre-tax reversal)
  final double knownCashRefunds;
  final double knownBalanceDeductions;
  final double totalKnownEconomicReversal;
  final double? totalEconomicReversal;
  final double? preTaxReversal;
  final double? returnedCogs;
  final double knownReturnedCogs;
  final int returnedQuantity;

  // Net accounting figures (null when the corresponding dimension is incomplete)
  final double? netInvoiceSales;
  final double? netPreTaxRevenue;
  final double? netCogs;
  final double? grossProfit;
  final int? netQuantity;

  // Payment / receivable state
  final double? remainingAttributableDue;
  final double? netPaidAmount;
  final String? effectivePaymentStatus;

  // Independent completeness indicators
  final AccountingCompleteness revenueCompleteness;
  final AccountingCompleteness duePaymentCompleteness;
  final AccountingCompleteness cogsCompleteness;
  final AccountingCompleteness profitCompleteness;

  // Audit metadata
  final int unknownReturnedCogsCount;
  final int unknownBalanceDeductionCount;
  final List<AccountingWarning> warnings;

  const SaleAccountingResult({
    required this.sale,
    required this.returns,
    required this.isFullyReturned,
    required this.isPartiallyReturned,
    required this.originalGrossAmount,
    required this.originalTax,
    required this.originalPreTaxRevenue,
    required this.originalCogs,
    required this.originalQuantity,
    required this.knownCashRefunds,
    required this.knownBalanceDeductions,
    required this.totalKnownEconomicReversal,
    required this.totalEconomicReversal,
    required this.preTaxReversal,
    required this.returnedCogs,
    required this.knownReturnedCogs,
    required this.returnedQuantity,
    required this.netInvoiceSales,
    required this.netPreTaxRevenue,
    required this.netCogs,
    required this.grossProfit,
    required this.netQuantity,
    required this.remainingAttributableDue,
    required this.netPaidAmount,
    required this.effectivePaymentStatus,
    required this.revenueCompleteness,
    required this.duePaymentCompleteness,
    required this.cogsCompleteness,
    required this.profitCompleteness,
    required this.unknownReturnedCogsCount,
    required this.unknownBalanceDeductionCount,
    required this.warnings,
  });

  bool get isRevenueComplete =>
      revenueCompleteness == AccountingCompleteness.complete;
  bool get isDuePaymentComplete =>
      duePaymentCompleteness == AccountingCompleteness.complete;
  bool get isCogsComplete =>
      cogsCompleteness == AccountingCompleteness.complete;
  bool get isProfitComplete =>
      profitCompleteness == AccountingCompleteness.complete;
  bool get hasWarnings => warnings.isNotEmpty;
}

/// Deterministic period-level aggregation across sales (attributed by
/// `sale.saleDate` per Policy 1), their linked partial returns, and optional
/// operating expenses (`Investment.type == 'expense'` in period).
///
/// Exact aggregate totals (`netPreTaxRevenue`, `netCogs`, `grossProfit`,
/// `netProfit`, `remainingAttributableDue`, etc.) are `null` whenever any
/// included active sale has an incomplete/unknown value in that dimension.
/// Separate `verifiedBasis*` subtotals are labeled explicitly and must never
/// be presented as complete exact totals when completeness is incomplete.
class PeriodSalesAccountingResult {
  final DateTime? startDate;
  final DateTime? endDate;
  final List<SaleAccountingResult> saleResults;

  // Gross pre-tax / invoice sales (active non-returned sales in period)
  final double? grossPreTaxRevenue;
  final double verifiedBasisGrossPreTaxRevenue;
  final double? grossInvoiceSales;
  final double verifiedBasisGrossInvoiceSales;

  // Return reversals on active sales in period
  final double knownCashRefunds;
  final double knownBalanceDeductions;
  final double? preTaxReversals;
  final double verifiedBasisPreTaxReversals;

  // Exact net totals (null when corresponding dimension is incomplete)
  final double? netInvoiceSales;
  final double verifiedBasisNetInvoiceSales;
  final double? netPreTaxRevenue;
  final double verifiedBasisNetPreTaxRevenue;

  final double? grossCogs;
  final double verifiedBasisGrossCogs;
  final double? returnedCogs;
  final double verifiedBasisReturnedCogs;
  final double? netCogs;
  final double verifiedBasisNetCogs;

  final double? grossProfit;
  final double verifiedBasisGrossProfit;

  // Operating expenses in period (`Investment.type == 'expense'`)
  final double? operatingExpenses;
  final double verifiedBasisOperatingExpenses;
  final int operatingExpenseCount;
  final double? netProfit;
  final double verifiedBasisNetProfit;

  // Receivable & payment totals across active sales in period
  final double? remainingAttributableDue;
  final double verifiedBasisRemainingAttributableDue;
  final double? netPaidAmount;
  final double verifiedBasisNetPaidAmount;

  // Unit & invoice counts
  final int? netUnits;
  final int verifiedBasisNetUnits;
  final int totalSalesCount;
  final int activeSalesCount;
  final int partiallyReturnedSalesCount;
  final int fullyReturnedSalesCount;

  // Return-date activity metadata (for activity logs only — NOT used for KPI netting)
  final int periodReturnActivityCount;
  final double periodReturnActivityCashRefunds;

  // Audit counts & independent completeness indicators
  final int unknownReturnedCogsRecordCount;
  final int unknownBalanceDeductionRecordCount;
  final AccountingCompleteness revenueCompleteness;
  final AccountingCompleteness duePaymentCompleteness;
  final AccountingCompleteness cogsCompleteness;
  final AccountingCompleteness profitCompleteness;
  final List<AccountingWarning> warnings;

  const PeriodSalesAccountingResult({
    required this.startDate,
    required this.endDate,
    required this.saleResults,
    required this.grossPreTaxRevenue,
    required this.verifiedBasisGrossPreTaxRevenue,
    required this.grossInvoiceSales,
    required this.verifiedBasisGrossInvoiceSales,
    required this.knownCashRefunds,
    required this.knownBalanceDeductions,
    required this.preTaxReversals,
    required this.verifiedBasisPreTaxReversals,
    required this.netInvoiceSales,
    required this.verifiedBasisNetInvoiceSales,
    required this.netPreTaxRevenue,
    required this.verifiedBasisNetPreTaxRevenue,
    required this.grossCogs,
    required this.verifiedBasisGrossCogs,
    required this.returnedCogs,
    required this.verifiedBasisReturnedCogs,
    required this.netCogs,
    required this.verifiedBasisNetCogs,
    required this.grossProfit,
    required this.verifiedBasisGrossProfit,
    required this.operatingExpenses,
    required this.verifiedBasisOperatingExpenses,
    required this.operatingExpenseCount,
    required this.netProfit,
    required this.verifiedBasisNetProfit,
    required this.remainingAttributableDue,
    required this.verifiedBasisRemainingAttributableDue,
    required this.netPaidAmount,
    required this.verifiedBasisNetPaidAmount,
    required this.netUnits,
    required this.verifiedBasisNetUnits,
    required this.totalSalesCount,
    required this.activeSalesCount,
    required this.partiallyReturnedSalesCount,
    required this.fullyReturnedSalesCount,
    required this.periodReturnActivityCount,
    required this.periodReturnActivityCashRefunds,
    required this.unknownReturnedCogsRecordCount,
    required this.unknownBalanceDeductionRecordCount,
    required this.revenueCompleteness,
    required this.duePaymentCompleteness,
    required this.cogsCompleteness,
    required this.profitCompleteness,
    required this.warnings,
  });

  bool get isRevenueComplete =>
      revenueCompleteness == AccountingCompleteness.complete;
  bool get isDuePaymentComplete =>
      duePaymentCompleteness == AccountingCompleteness.complete;
  bool get isCogsComplete =>
      cogsCompleteness == AccountingCompleteness.complete;
  bool get isProfitComplete =>
      profitCompleteness == AccountingCompleteness.complete;
  bool get hasWarnings => warnings.isNotEmpty;
}

/// Variant-aware item-level net accounting statistics aggregated across active
/// sales and their partial returns. Distinct variants of the same product
/// remain separate entries (`productId` + `variantId`).
class ItemNetAccountingStat {
  final String itemKey;
  final int? productId;
  final int? variantId;
  final String productName;
  final String? variantLabel;

  final int grossQuantity;
  final int returnedQuantity;
  final int? netQuantity;
  final int verifiedBasisNetQuantity;

  final double? netPreTaxRevenue;
  final double verifiedBasisNetPreTaxRevenue;

  final double? netCogs;
  final double verifiedBasisNetCogs;

  final double? netProfit;
  final double verifiedBasisNetProfit;

  final AccountingCompleteness quantityCompleteness;
  final AccountingCompleteness revenueCompleteness;
  final AccountingCompleteness cogsCompleteness;
  final AccountingCompleteness profitCompleteness;

  const ItemNetAccountingStat({
    required this.itemKey,
    required this.productId,
    required this.variantId,
    required this.productName,
    required this.variantLabel,
    required this.grossQuantity,
    required this.returnedQuantity,
    required this.netQuantity,
    required this.verifiedBasisNetQuantity,
    required this.netPreTaxRevenue,
    required this.verifiedBasisNetPreTaxRevenue,
    required this.netCogs,
    required this.verifiedBasisNetCogs,
    required this.netProfit,
    required this.verifiedBasisNetProfit,
    required this.quantityCompleteness,
    required this.revenueCompleteness,
    required this.cogsCompleteness,
    required this.profitCompleteness,
  });

  String get displayName =>
      (variantLabel != null && variantLabel!.trim().isNotEmpty)
      ? '$productName (${variantLabel!.trim()})'
      : productName;

  bool get isQuantityComplete =>
      quantityCompleteness == AccountingCompleteness.complete;
  bool get isRevenueComplete =>
      revenueCompleteness == AccountingCompleteness.complete;
  bool get isCogsComplete =>
      cogsCompleteness == AccountingCompleteness.complete;
  bool get isProfitComplete =>
      profitCompleteness == AccountingCompleteness.complete;
}

/// Pure, deterministic canonical sales accounting engine for Schema v9.
///
/// Contains zero Flutter UI, SQLite, repository, or external service
/// dependencies. All screens (Sales, Dashboard, Reports, PDF) should consume
/// this engine to guarantee single-source-of-truth accounting parity.
class SalesAccountingUtils {
  SalesAccountingUtils._();

  /// Numerical epsilon for floating-point comparisons and residual dust snapping.
  static const double epsilon = 1e-6;

  /// Strict zero-dust epsilon matching `SaleRepository._zeroEpsilon`.
  /// Any positive monetary amount `> _zeroEpsilon` (e.g., Rs 0.005 or Rs 0.01)
  /// is rejected when the permitted ceiling is zero.
  static const double _zeroEpsilon = 1e-9;

  /// Monetary rounding tolerance matching `SaleRepository._amountTolerance`
  /// for comparisons against genuinely positive ceilings.
  static const double amountTolerance = 0.01;

  /// Builds a stable identity key keeping variants of the same product
  /// strictly distinct (`productId:variantId` or normalized name fallback).
  static String buildItemKey({
    required int productId,
    int? variantId,
    String? productName,
  }) {
    final int vid = variantId ?? 0;
    if (productId > 0) {
      return 'id_$productId:$vid';
    }
    final normalized = (productName ?? '').trim().toLowerCase();
    return 'name_$normalized:$vid';
  }

  /// Calculates the proportional pre-tax revenue reversal for a known
  /// tax-inclusive [totalReversal] (`totalRefund + balanceDeducted`) against an
  /// original sale's [originalGrossAmount] and [originalPreTaxRevenue].
  ///
  /// Returns `null` when inputs are non-finite, negative, or materially
  /// invalid (e.g. `totalReversal` exceeds `originalGrossAmount` beyond
  /// [amountTolerance], or `originalGrossAmount <= 0` with a positive
  /// `totalReversal`). Never divides by zero.
  static double? calculateProportionalPreTaxReversal({
    required double originalGrossAmount,
    required double originalPreTaxRevenue,
    required double totalReversal,
  }) {
    if (!originalGrossAmount.isFinite ||
        !originalPreTaxRevenue.isFinite ||
        !totalReversal.isFinite) {
      return null;
    }
    if (originalGrossAmount < -_zeroEpsilon ||
        originalPreTaxRevenue < -_zeroEpsilon ||
        totalReversal < -_zeroEpsilon) {
      return null;
    }

    final double safeReversal =
        totalReversal <= _zeroEpsilon ? 0.0 : totalReversal;
    final double safeGross =
        originalGrossAmount <= _zeroEpsilon ? 0.0 : originalGrossAmount;
    final double safePreTax =
        originalPreTaxRevenue <= _zeroEpsilon ? 0.0 : originalPreTaxRevenue;

    if (safeGross <= _zeroEpsilon) {
      if (safeReversal > _zeroEpsilon) {
        return null;
      }
      return 0.0;
    }

    if (safeReversal > safeGross + amountTolerance) {
      return null;
    }

    final double effectiveReversal =
        safeReversal > safeGross ? safeGross : safeReversal;
    final double preTaxReversal = effectiveReversal * (safePreTax / safeGross);
    if (preTaxReversal <= _zeroEpsilon) return 0.0;
    if (preTaxReversal > safePreTax) return safePreTax;
    return preTaxReversal;
  }

  /// Computes canonical per-sale accounting for [sale] and its [saleReturns].
  ///
  /// If [saleReturns] contains returns for multiple sales and `sale.id != null`,
  /// only returns with `r.saleId == sale.id` are matched.
  static SaleAccountingResult computeSaleAccounting({
    required Sale sale,
    required List<SaleReturn> saleReturns,
  }) {
    final List<SaleReturn> matchingReturns = sale.id != null
        ? saleReturns.where((r) => r.saleId == sale.id).toList(growable: false)
        : List<SaleReturn>.unmodifiable(saleReturns);

    final warnings = <AccountingWarning>[];
    final bool isFullyReturned = sale.isReturned == 1;

    final bool hasInvalidTotalAmount =
        !sale.totalAmount.isFinite || sale.totalAmount < -_zeroEpsilon;
    final bool hasInvalidTax =
        !sale.tax.isFinite ||
        sale.tax < -_zeroEpsilon ||
        (!hasInvalidTotalAmount &&
            ((sale.totalAmount <= _zeroEpsilon && sale.tax > _zeroEpsilon) ||
                sale.tax > sale.totalAmount + amountTolerance));
    final bool hasInvalidSaleBase = hasInvalidTotalAmount || hasInvalidTax;

    if (hasInvalidSaleBase) {
      warnings.add(
        AccountingWarning(
          code: AccountingWarningCode.invalidSaleAmounts,
          saleId: sale.id,
          message:
              'Original sale amounts (total=${sale.totalAmount}, tax=${sale.tax}) are invalid.',
        ),
      );
    }

    final double safeGross = hasInvalidTotalAmount
        ? 0.0
        : (sale.totalAmount <= _zeroEpsilon ? 0.0 : sale.totalAmount);
    final double safeTax = (!sale.tax.isFinite || sale.tax < 0)
        ? 0.0
        : (sale.tax <= _zeroEpsilon ? 0.0 : sale.tax);

    double? originalPreTaxRevenue;
    if (!hasInvalidSaleBase) {
      final double rawPreTax = safeGross - safeTax;
      originalPreTaxRevenue = rawPreTax <= epsilon ? 0.0 : rawPreTax;
    }

    final _ExtractedSaleLines extractedLines = _extractOriginalSaleLines(
      sale,
      originalPreTaxRevenue: originalPreTaxRevenue,
    );
    final int originalQuantity = extractedLines.totalQuantity;
    final double? originalCogs = extractedLines.totalCogs;

    // Sum informational cash refunds & known balance deductions across returns
    double knownCashRefunds = 0.0;
    double knownBalanceDeductions = 0.0;
    bool hasInvalidReturnAmounts = false;
    bool hasInvalidReturnQuantities = false;
    bool hasUnmatchedReturnItem = false;
    int unknownBalanceDeductionCount = 0;
    int unknownReturnedCogsCount = 0;
    double knownReturnedCogs = 0.0;
    int returnedQuantity = 0;
    bool hasMissingReturnItemDetails = false;

    for (final ret in matchingReturns) {
      if (!ret.totalRefund.isFinite || ret.totalRefund < -_zeroEpsilon) {
        hasInvalidReturnAmounts = true;
        warnings.add(
          AccountingWarning(
            code: AccountingWarningCode.invalidReturnAmounts,
            saleId: sale.id,
            returnId: ret.id,
            message: 'Return id ${ret.id ?? 'new'} has an invalid totalRefund.',
          ),
        );
      } else if (ret.totalRefund > _zeroEpsilon) {
        knownCashRefunds += ret.totalRefund;
      }

      if (ret.balanceDeducted != null) {
        final bd = ret.balanceDeducted!;
        if (!bd.isFinite || bd < -_zeroEpsilon) {
          hasInvalidReturnAmounts = true;
          warnings.add(
            AccountingWarning(
              code: AccountingWarningCode.invalidReturnAmounts,
              saleId: sale.id,
              returnId: ret.id,
              message:
                  'Return id ${ret.id ?? 'new'} has an invalid balanceDeducted.',
            ),
          );
        } else if (bd > _zeroEpsilon) {
          knownBalanceDeductions += bd;
        }
      } else if (!isFullyReturned &&
          (sale.customerId != null || sale.dueAmount > _zeroEpsilon)) {
        unknownBalanceDeductionCount++;
        warnings.add(
          AccountingWarning(
            code: AccountingWarningCode.unknownLegacyBalanceDeduction,
            saleId: sale.id,
            returnId: ret.id,
            message:
                'Legacy partial return id ${ret.id ?? 'unknown'} has an unrecorded balance deduction.',
          ),
        );
      }

      if (!isFullyReturned) {
        final cogsRes = ret.resolveReturnedCogs(originalSale: sale);
        if (cogsRes.isKnown) {
          knownReturnedCogs += cogsRes.value!;
        } else {
          unknownReturnedCogsCount++;
          warnings.add(
            AccountingWarning(
              code: AccountingWarningCode.unknownReturnedCogs,
              saleId: sale.id,
              returnId: ret.id,
              message:
                  'Return id ${ret.id ?? 'unknown'} has unknown historical returned COGS.',
            ),
          );
        }
      }

      final retLines = _extractReturnLineQuantities(ret);
      if (retLines.hasInvalidQuantity) {
        if (!isFullyReturned) {
          hasInvalidReturnQuantities = true;
          warnings.add(
            AccountingWarning(
              code: AccountingWarningCode.invalidReturnAmounts,
              saleId: sale.id,
              returnId: ret.id,
              message:
                  'Return id ${ret.id ?? 'unknown'} contains a non-positive or invalid item quantity.',
            ),
          );
        }
      }
      if (retLines.qtyByKey.isEmpty) {
        if (!isFullyReturned && !retLines.hasInvalidQuantity) {
          hasMissingReturnItemDetails = true;
          warnings.add(
            AccountingWarning(
              code: AccountingWarningCode.unknownReturnItemQuantities,
              saleId: sale.id,
              returnId: ret.id,
              message:
                  'Partial return id ${ret.id ?? 'unknown'} has no item quantity breakdown.',
            ),
          );
        }
      } else {
        bool retHasUnmatched = false;
        for (final entry in retLines.qtyByKey.entries) {
          returnedQuantity += entry.value;
          if (!isFullyReturned &&
              !extractedLines.linesByKey.containsKey(entry.key)) {
            retHasUnmatched = true;
          }
        }
        if (retHasUnmatched) {
          hasUnmatchedReturnItem = true;
          warnings.add(
            AccountingWarning(
              code: AccountingWarningCode.unmatchedReturnItem,
              saleId: sale.id,
              returnId: ret.id,
              message:
                  'Return id ${ret.id ?? 'unknown'} references an item key not present on original sale id ${sale.id ?? 'unknown'}.',
            ),
          );
        }
      }
    }

    final double totalKnownEconomicReversal =
        knownCashRefunds + knownBalanceDeductions;

    // Fully returned sales (Policy 2): excluded cleanly without double-counting
    // and without false legacy-unknown warnings.
    if (isFullyReturned) {
      return SaleAccountingResult(
        sale: sale,
        returns: List<SaleReturn>.unmodifiable(matchingReturns),
        isFullyReturned: true,
        isPartiallyReturned: false,
        originalGrossAmount: safeGross,
        originalTax: safeTax,
        originalPreTaxRevenue: originalPreTaxRevenue,
        originalCogs: originalCogs,
        originalQuantity: originalQuantity,
        knownCashRefunds: knownCashRefunds,
        knownBalanceDeductions: knownBalanceDeductions,
        totalKnownEconomicReversal: totalKnownEconomicReversal,
        totalEconomicReversal: safeGross,
        preTaxReversal: originalPreTaxRevenue,
        returnedCogs: originalCogs,
        knownReturnedCogs: originalCogs ?? 0.0,
        returnedQuantity: originalQuantity,
        netInvoiceSales: 0.0,
        netPreTaxRevenue: 0.0,
        netCogs: 0.0,
        grossProfit: 0.0,
        netQuantity: 0,
        remainingAttributableDue: 0.0,
        netPaidAmount: 0.0,
        effectivePaymentStatus: 'Returned',
        revenueCompleteness: AccountingCompleteness.complete,
        duePaymentCompleteness: AccountingCompleteness.complete,
        cogsCompleteness: AccountingCompleteness.complete,
        profitCompleteness: AccountingCompleteness.complete,
        unknownReturnedCogsCount: 0,
        unknownBalanceDeductionCount: 0,
        warnings: const [],
      );
    }

    final bool isPartiallyReturned = matchingReturns.isNotEmpty;

    if (extractedLines.hasInvalidQuantity) {
      warnings.add(
        AccountingWarning(
          code: AccountingWarningCode.invalidSaleAmounts,
          saleId: sale.id,
          message:
              'Original sale id ${sale.id ?? 'unknown'} contains a non-positive or invalid item quantity.',
        ),
      );
    }

    if (originalCogs == null) {
      warnings.add(
        AccountingWarning(
          code: AccountingWarningCode.unknownOriginalCogs,
          saleId: sale.id,
          message:
              'Original sale id ${sale.id ?? 'unknown'} lacks a verified historical cost snapshot.',
        ),
      );
    }

    // 1. Revenue completeness & pre-tax netting (Policy 3)
    double? totalEconomicReversal;
    double? preTaxReversal;
    double? netInvoiceSales;
    double? netPreTaxRevenue;
    AccountingCompleteness revenueCompleteness = AccountingCompleteness.complete;

    if (hasInvalidSaleBase ||
        hasInvalidReturnAmounts ||
        unknownBalanceDeductionCount > 0 ||
        originalPreTaxRevenue == null) {
      revenueCompleteness = AccountingCompleteness.incomplete;
    } else if (!isPartiallyReturned) {
      totalEconomicReversal = 0.0;
      preTaxReversal = 0.0;
      netInvoiceSales = safeGross;
      netPreTaxRevenue = originalPreTaxRevenue;
    } else {
      final double? computedPreTaxReversal =
          calculateProportionalPreTaxReversal(
            originalGrossAmount: safeGross,
            originalPreTaxRevenue: originalPreTaxRevenue,
            totalReversal: totalKnownEconomicReversal,
          );
      if (computedPreTaxReversal == null) {
        revenueCompleteness = AccountingCompleteness.incomplete;
        warnings.add(
          AccountingWarning(
            code: AccountingWarningCode.invalidReversalExceedsSale,
            saleId: sale.id,
            message:
                'Total return reversal ($totalKnownEconomicReversal) exceeds original sale amount ($safeGross).',
          ),
        );
      } else {
        totalEconomicReversal = totalKnownEconomicReversal > safeGross
            ? safeGross
            : totalKnownEconomicReversal;
        preTaxReversal = computedPreTaxReversal;
        final double rawNetInvoice = safeGross - totalEconomicReversal;
        netInvoiceSales = rawNetInvoice <= epsilon ? 0.0 : rawNetInvoice;
        final double rawNetPreTax = originalPreTaxRevenue - preTaxReversal;
        netPreTaxRevenue = rawNetPreTax <= epsilon ? 0.0 : rawNetPreTax;
      }
    }

    // 2. COGS completeness & netting (independent of revenue/due)
    double? returnedCogs;
    double? netCogs;
    AccountingCompleteness cogsCompleteness = AccountingCompleteness.complete;

    if (originalCogs == null ||
        extractedLines.hasInvalidQuantity ||
        unknownReturnedCogsCount > 0) {
      cogsCompleteness = AccountingCompleteness.incomplete;
      returnedCogs = unknownReturnedCogsCount == 0 ? knownReturnedCogs : null;
      netCogs = null;
    } else if ((originalCogs <= _zeroEpsilon &&
            knownReturnedCogs > _zeroEpsilon) ||
        knownReturnedCogs > originalCogs + amountTolerance) {
      cogsCompleteness = AccountingCompleteness.incomplete;
      returnedCogs = knownReturnedCogs;
      netCogs = null;
      warnings.add(
        AccountingWarning(
          code: AccountingWarningCode.invalidReturnedCogsExceedsOriginal,
          saleId: sale.id,
          message:
              'Returned COGS ($knownReturnedCogs) exceeds original sale COGS ($originalCogs).',
        ),
      );
    } else {
      returnedCogs =
          knownReturnedCogs > originalCogs ? originalCogs : knownReturnedCogs;
      final double rawNetCogs = originalCogs - returnedCogs;
      netCogs = rawNetCogs <= epsilon ? 0.0 : rawNetCogs;
    }

    // 3. Gross Profit (requires both complete pre-tax revenue and complete COGS)
    double? grossProfit;
    AccountingCompleteness profitCompleteness;
    if (revenueCompleteness == AccountingCompleteness.complete &&
        cogsCompleteness == AccountingCompleteness.complete &&
        netPreTaxRevenue != null &&
        netCogs != null) {
      final double rawProfit = netPreTaxRevenue - netCogs;
      grossProfit = rawProfit.abs() <= epsilon ? 0.0 : rawProfit;
      profitCompleteness = AccountingCompleteness.complete;
    } else {
      grossProfit = null;
      profitCompleteness = AccountingCompleteness.incomplete;
    }

    // 4. Net Paid Amount (independently calculable when paidAmount & cash refunds valid)
    double? netPaidAmount;
    bool hasInvalidPaid = false;
    if (!sale.paidAmount.isFinite || sale.paidAmount < -_zeroEpsilon) {
      hasInvalidPaid = true;
      warnings.add(
        AccountingWarning(
          code: AccountingWarningCode.invalidPaymentState,
          saleId: sale.id,
          message:
              'Original sale paidAmount (${sale.paidAmount}) is invalid or negative.',
        ),
      );
    } else if (hasInvalidReturnAmounts) {
      hasInvalidPaid = true;
    } else {
      final double safePaid =
          sale.paidAmount <= _zeroEpsilon ? 0.0 : sale.paidAmount;
      final double rawNetPaid = safePaid - knownCashRefunds;
      if ((safePaid <= _zeroEpsilon && knownCashRefunds > _zeroEpsilon) ||
          rawNetPaid < -amountTolerance) {
        hasInvalidPaid = true;
        warnings.add(
          AccountingWarning(
            code: AccountingWarningCode.invalidPaymentState,
            saleId: sale.id,
            message:
                'Cash refunds ($knownCashRefunds) exceed recorded paid amount ($safePaid).',
          ),
        );
      } else {
        netPaidAmount = rawNetPaid <= epsilon ? 0.0 : rawNetPaid;
      }
    }

    // 5. Remaining Attributable Due & Effective Payment Status
    double? remainingAttributableDue;
    String? effectivePaymentStatus;
    AccountingCompleteness duePaymentCompleteness =
        AccountingCompleteness.complete;

    final bool hasInvalidDueAmount =
        !sale.dueAmount.isFinite || sale.dueAmount < -_zeroEpsilon;
    if (hasInvalidDueAmount) {
      warnings.add(
        AccountingWarning(
          code: AccountingWarningCode.invalidPaymentState,
          saleId: sale.id,
          message:
              'Original sale dueAmount (${sale.dueAmount}) is invalid or negative.',
        ),
      );
    }

    if (hasInvalidSaleBase ||
        hasInvalidReturnAmounts ||
        hasInvalidPaid ||
        hasInvalidDueAmount ||
        unknownBalanceDeductionCount > 0) {
      duePaymentCompleteness = AccountingCompleteness.incomplete;
    } else {
      final double safeDue =
          sale.dueAmount <= _zeroEpsilon ? 0.0 : sale.dueAmount;
      if (sale.customerId == null && safeDue <= _zeroEpsilon) {
        if (knownBalanceDeductions > _zeroEpsilon) {
          duePaymentCompleteness = AccountingCompleteness.incomplete;
          warnings.add(
            AccountingWarning(
              code: AccountingWarningCode.invalidPaymentState,
              saleId: sale.id,
              message:
                  'Walk-in sale has non-zero balance deduction ($knownBalanceDeductions).',
            ),
          );
        } else {
          remainingAttributableDue = 0.0;
        }
      } else {
        final double rawRemDue = safeDue - knownBalanceDeductions;
        if ((safeDue <= _zeroEpsilon &&
                knownBalanceDeductions > _zeroEpsilon) ||
            rawRemDue < -amountTolerance) {
          duePaymentCompleteness = AccountingCompleteness.incomplete;
          warnings.add(
            AccountingWarning(
              code: AccountingWarningCode.invalidPaymentState,
              saleId: sale.id,
              message:
                  'Balance deductions ($knownBalanceDeductions) exceed original due ($safeDue).',
            ),
          );
        } else {
          remainingAttributableDue = rawRemDue <= epsilon ? 0.0 : rawRemDue;
        }
      }

      if (duePaymentCompleteness == AccountingCompleteness.complete &&
          remainingAttributableDue != null &&
          netPaidAmount != null) {
        if (remainingAttributableDue <= amountTolerance) {
          effectivePaymentStatus = 'Paid';
        } else if (netPaidAmount > _zeroEpsilon) {
          effectivePaymentStatus = 'Partial';
        } else {
          effectivePaymentStatus = 'Unpaid';
        }
      }
    }

    // 6. Net Quantity
    int? netQuantity;
    if (extractedLines.hasInvalidQuantity ||
        hasInvalidReturnQuantities ||
        hasMissingReturnItemDetails ||
        hasUnmatchedReturnItem) {
      netQuantity = null;
    } else if (returnedQuantity > originalQuantity) {
      netQuantity = null;
      warnings.add(
        AccountingWarning(
          code: AccountingWarningCode.invalidReturnedQuantityExceedsOriginal,
          saleId: sale.id,
          message:
              'Returned quantity ($returnedQuantity) exceeds original quantity ($originalQuantity).',
        ),
      );
    } else {
      netQuantity = originalQuantity - returnedQuantity;
    }

    return SaleAccountingResult(
      sale: sale,
      returns: List<SaleReturn>.unmodifiable(matchingReturns),
      isFullyReturned: false,
      isPartiallyReturned: isPartiallyReturned,
      originalGrossAmount: safeGross,
      originalTax: safeTax,
      originalPreTaxRevenue: originalPreTaxRevenue,
      originalCogs: originalCogs,
      originalQuantity: originalQuantity,
      knownCashRefunds: knownCashRefunds,
      knownBalanceDeductions: knownBalanceDeductions,
      totalKnownEconomicReversal: totalKnownEconomicReversal,
      totalEconomicReversal: totalEconomicReversal,
      preTaxReversal: preTaxReversal,
      returnedCogs: returnedCogs,
      knownReturnedCogs: knownReturnedCogs,
      returnedQuantity: returnedQuantity,
      netInvoiceSales: netInvoiceSales,
      netPreTaxRevenue: netPreTaxRevenue,
      netCogs: netCogs,
      grossProfit: grossProfit,
      netQuantity: netQuantity,
      remainingAttributableDue: remainingAttributableDue,
      netPaidAmount: netPaidAmount,
      effectivePaymentStatus: effectivePaymentStatus,
      revenueCompleteness: revenueCompleteness,
      duePaymentCompleteness: duePaymentCompleteness,
      cogsCompleteness: cogsCompleteness,
      profitCompleteness: profitCompleteness,
      unknownReturnedCogsCount: unknownReturnedCogsCount,
      unknownBalanceDeductionCount: unknownBalanceDeductionCount,
      warnings: List<AccountingWarning>.unmodifiable(warnings),
    );
  }

  /// Aggregates accounting across [sales] whose `saleDate` falls within
  /// `[startDate, endDate]` (inclusive; omitted bounds are unbounded).
  ///
  /// Per Policy 1, partial returns are matched to their parent sale by `saleId`
  /// and attributed to that sale's date (never to `returnDate`), so a return in
  /// a later period cannot create negative sales in a quiet period.
  ///
  /// Return events whose `returnDate` falls inside `[startDate, endDate]` are
  /// tracked separately in `periodReturnActivityCount` and
  /// `periodReturnActivityCashRefunds` for activity-log display only.
  static PeriodSalesAccountingResult computePeriodAccounting({
    required List<Sale> sales,
    required List<SaleReturn> saleReturns,
    DateTime? startDate,
    DateTime? endDate,
    List<Investment> investments = const [],
  }) {
    final returnsBySaleId = <int, List<SaleReturn>>{};
    int periodReturnActivityCount = 0;
    double periodReturnActivityCashRefunds = 0.0;

    for (final ret in saleReturns) {
      returnsBySaleId.putIfAbsent(ret.saleId, () => []).add(ret);
      if (_inDateRange(ret.returnDate, startDate, endDate)) {
        periodReturnActivityCount++;
        if (ret.totalRefund.isFinite && ret.totalRefund > 0) {
          periodReturnActivityCashRefunds += ret.totalRefund;
        }
      }
    }

    final periodSales = sales
        .where((s) => _inDateRange(s.saleDate, startDate, endDate))
        .toList(growable: false);

    final results = <SaleAccountingResult>[];
    final allWarnings = <AccountingWarning>[];

    bool allGrossPreTaxKnown = true;
    bool allGrossInvoiceKnown = true;
    bool allRevenueComplete = true;
    bool allDuePaymentComplete = true;
    bool allCogsComplete = true;
    bool allProfitComplete = true;
    bool allNetPaidKnown = true;
    bool allNetUnitsKnown = true;
    bool allOriginalCogsKnown = true;
    bool allReturnedCogsKnown = true;

    double verifiedGrossPreTax = 0.0;
    double verifiedGrossInvoiceSales = 0.0;
    double knownCashRefunds = 0.0;
    double knownBalanceDeductions = 0.0;
    double verifiedPreTaxReversals = 0.0;
    double verifiedNetInvoiceSales = 0.0;
    double verifiedNetPreTaxRevenue = 0.0;
    double verifiedGrossCogs = 0.0;
    double verifiedReturnedCogs = 0.0;
    double verifiedNetCogs = 0.0;
    double verifiedGrossProfit = 0.0;
    double verifiedRemainingDue = 0.0;
    double verifiedNetPaid = 0.0;
    int verifiedNetUnits = 0;

    int activeSalesCount = 0;
    int partiallyReturnedSalesCount = 0;
    int fullyReturnedSalesCount = 0;
    int unknownReturnedCogsRecordCount = 0;
    int unknownBalanceDeductionRecordCount = 0;

    for (final sale in periodSales) {
      final matched = sale.id != null
          ? (returnsBySaleId[sale.id!] ?? const <SaleReturn>[])
          : const <SaleReturn>[];
      final res = computeSaleAccounting(sale: sale, saleReturns: matched);
      results.add(res);
      allWarnings.addAll(res.warnings);

      if (res.isFullyReturned) {
        fullyReturnedSalesCount++;
        continue;
      }

      activeSalesCount++;
      if (res.isPartiallyReturned) {
        partiallyReturnedSalesCount++;
      }

      unknownReturnedCogsRecordCount += res.unknownReturnedCogsCount;
      unknownBalanceDeductionRecordCount += res.unknownBalanceDeductionCount;

      if (!sale.totalAmount.isFinite || sale.totalAmount < -_zeroEpsilon) {
        allGrossInvoiceKnown = false;
      } else {
        verifiedGrossInvoiceSales += res.originalGrossAmount;
      }
      knownCashRefunds += res.knownCashRefunds;
      knownBalanceDeductions += res.knownBalanceDeductions;

      if (res.originalPreTaxRevenue != null) {
        verifiedGrossPreTax += res.originalPreTaxRevenue!;
      } else {
        allGrossPreTaxKnown = false;
      }

      if (res.isRevenueComplete &&
          res.preTaxReversal != null &&
          res.netPreTaxRevenue != null &&
          res.netInvoiceSales != null) {
        verifiedPreTaxReversals += res.preTaxReversal!;
        verifiedNetPreTaxRevenue += res.netPreTaxRevenue!;
        verifiedNetInvoiceSales += res.netInvoiceSales!;
      } else {
        allRevenueComplete = false;
      }

      if (res.originalCogs != null) {
        verifiedGrossCogs += res.originalCogs!;
      } else {
        allOriginalCogsKnown = false;
      }

      if (res.returnedCogs != null) {
        verifiedReturnedCogs += res.returnedCogs!;
      } else {
        allReturnedCogsKnown = false;
        verifiedReturnedCogs += res.knownReturnedCogs;
      }

      if (res.isCogsComplete && res.netCogs != null) {
        verifiedNetCogs += res.netCogs!;
      } else {
        allCogsComplete = false;
      }

      if (res.isProfitComplete && res.grossProfit != null) {
        verifiedGrossProfit += res.grossProfit!;
      } else {
        allProfitComplete = false;
      }

      if (res.isDuePaymentComplete && res.remainingAttributableDue != null) {
        verifiedRemainingDue += res.remainingAttributableDue!;
      } else {
        allDuePaymentComplete = false;
      }

      if (res.netPaidAmount != null) {
        verifiedNetPaid += res.netPaidAmount!;
      } else {
        allNetPaidKnown = false;
      }

      if (res.netQuantity != null) {
        verifiedNetUnits += res.netQuantity!;
      } else {
        allNetUnitsKnown = false;
      }
    }

    double verifiedOperatingExpenses = 0.0;
    int operatingExpenseCount = 0;
    bool allExpensesValid = true;
    for (final inv in investments) {
      if (inv.type == 'expense' && _inDateRange(inv.date, startDate, endDate)) {
        if (!inv.amount.isFinite || inv.amount < -_zeroEpsilon) {
          allExpensesValid = false;
          allWarnings.add(
            AccountingWarning(
              code: AccountingWarningCode.invalidExpenseAmount,
              message:
                  'Expense "${inv.description}" has an invalid or negative amount (${inv.amount}).',
            ),
          );
        } else if (inv.amount > _zeroEpsilon) {
          verifiedOperatingExpenses += inv.amount;
          operatingExpenseCount++;
        }
      }
    }

    final double? exactGrossProfit = allProfitComplete
        ? (verifiedGrossProfit.abs() <= epsilon ? 0.0 : verifiedGrossProfit)
        : null;
    final double? exactOperatingExpenses =
        allExpensesValid ? verifiedOperatingExpenses : null;
    final double? exactNetProfit =
        (exactGrossProfit != null && exactOperatingExpenses != null)
        ? ((exactGrossProfit - exactOperatingExpenses).abs() <= epsilon
              ? 0.0
              : (exactGrossProfit - exactOperatingExpenses))
        : null;

    return PeriodSalesAccountingResult(
      startDate: startDate,
      endDate: endDate,
      saleResults: List<SaleAccountingResult>.unmodifiable(results),
      grossPreTaxRevenue: allGrossPreTaxKnown ? verifiedGrossPreTax : null,
      verifiedBasisGrossPreTaxRevenue: verifiedGrossPreTax,
      grossInvoiceSales:
          allGrossInvoiceKnown ? verifiedGrossInvoiceSales : null,
      verifiedBasisGrossInvoiceSales: verifiedGrossInvoiceSales,
      knownCashRefunds: knownCashRefunds,
      knownBalanceDeductions: knownBalanceDeductions,
      preTaxReversals: allRevenueComplete ? verifiedPreTaxReversals : null,
      verifiedBasisPreTaxReversals: verifiedPreTaxReversals,
      netInvoiceSales: allRevenueComplete ? verifiedNetInvoiceSales : null,
      verifiedBasisNetInvoiceSales: verifiedNetInvoiceSales,
      netPreTaxRevenue: allRevenueComplete ? verifiedNetPreTaxRevenue : null,
      verifiedBasisNetPreTaxRevenue: verifiedNetPreTaxRevenue,
      grossCogs: allOriginalCogsKnown ? verifiedGrossCogs : null,
      verifiedBasisGrossCogs: verifiedGrossCogs,
      returnedCogs: allReturnedCogsKnown ? verifiedReturnedCogs : null,
      verifiedBasisReturnedCogs: verifiedReturnedCogs,
      netCogs: allCogsComplete ? verifiedNetCogs : null,
      verifiedBasisNetCogs: verifiedNetCogs,
      grossProfit: exactGrossProfit,
      verifiedBasisGrossProfit: verifiedGrossProfit,
      operatingExpenses: exactOperatingExpenses,
      verifiedBasisOperatingExpenses: verifiedOperatingExpenses,
      operatingExpenseCount: operatingExpenseCount,
      netProfit: exactNetProfit,
      verifiedBasisNetProfit: verifiedGrossProfit - verifiedOperatingExpenses,
      remainingAttributableDue: allDuePaymentComplete
          ? verifiedRemainingDue
          : null,
      verifiedBasisRemainingAttributableDue: verifiedRemainingDue,
      netPaidAmount: allNetPaidKnown ? verifiedNetPaid : null,
      verifiedBasisNetPaidAmount: verifiedNetPaid,
      netUnits: allNetUnitsKnown ? verifiedNetUnits : null,
      verifiedBasisNetUnits: verifiedNetUnits,
      totalSalesCount: periodSales.length,
      activeSalesCount: activeSalesCount,
      partiallyReturnedSalesCount: partiallyReturnedSalesCount,
      fullyReturnedSalesCount: fullyReturnedSalesCount,
      periodReturnActivityCount: periodReturnActivityCount,
      periodReturnActivityCashRefunds: periodReturnActivityCashRefunds,
      unknownReturnedCogsRecordCount: unknownReturnedCogsRecordCount,
      unknownBalanceDeductionRecordCount: unknownBalanceDeductionRecordCount,
      revenueCompleteness: allRevenueComplete
          ? AccountingCompleteness.complete
          : AccountingCompleteness.incomplete,
      duePaymentCompleteness: allDuePaymentComplete
          ? AccountingCompleteness.complete
          : AccountingCompleteness.incomplete,
      cogsCompleteness: allCogsComplete
          ? AccountingCompleteness.complete
          : AccountingCompleteness.incomplete,
      profitCompleteness: (allProfitComplete && allExpensesValid)
          ? AccountingCompleteness.complete
          : AccountingCompleteness.incomplete,
      warnings: List<AccountingWarning>.unmodifiable(allWarnings),
    );
  }

  /// Computes variant-aware item-level net statistics across [sales] in
  /// `[startDate, endDate]` (attributed by `sale.saleDate` per Policy 1).
  ///
  /// - Distinct variants of the same product remain separate entries.
  /// - Duplicate lines sharing `(productId, variantId)` within the same sale
  ///   are merged once per sale before subtracting returned quantities so no
  ///   item is double-counted.
  /// - Fully returned sales (`isReturned == 1`) contribute zero.
  static List<ItemNetAccountingStat> computeItemNetStats({
    required List<Sale> sales,
    required List<SaleReturn> saleReturns,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    final returnsBySaleId = <int, List<SaleReturn>>{};
    for (final ret in saleReturns) {
      returnsBySaleId.putIfAbsent(ret.saleId, () => []).add(ret);
    }

    final aggByKey = <String, _MutableItemStat>{};

    for (final sale in sales) {
      if (!_inDateRange(sale.saleDate, startDate, endDate)) continue;
      if (sale.isReturned == 1) continue;

      final matched = sale.id != null
          ? (returnsBySaleId[sale.id!] ?? const <SaleReturn>[])
          : const <SaleReturn>[];
      final saleAcc = computeSaleAccounting(sale: sale, saleReturns: matched);

      final extracted = _extractOriginalSaleLines(
        sale,
        originalPreTaxRevenue: saleAcc.originalPreTaxRevenue,
      );
      if (extracted.linesByKey.isEmpty) continue;

      // Aggregate returned quantities and per-item unknown-COGS flags across
      // all partial returns on this sale
      final returnedQtyByKey = <String, int>{};
      final unknownCogsKeys = <String>{};
      bool hasMissingReturnBreakdown = false;
      bool hasInvalidReturnQty = false;
      for (final ret in matched) {
        final retLines = _extractReturnLineQuantities(ret);
        final cogsKnown = ret.resolveReturnedCogs(originalSale: sale).isKnown;
        if (retLines.hasInvalidQuantity) {
          hasInvalidReturnQty = true;
        }
        if (retLines.qtyByKey.isEmpty) {
          if (!retLines.hasInvalidQuantity) {
            hasMissingReturnBreakdown = true;
          }
        } else {
          for (final entry in retLines.qtyByKey.entries) {
            returnedQtyByKey[entry.key] =
                (returnedQtyByKey[entry.key] ?? 0) + entry.value;
            if (!cogsKnown) {
              unknownCogsKeys.add(entry.key);
            }
          }
        }
      }

      final bool hasUnmatchedReturnItems = returnedQtyByKey.keys.any(
        (k) => !extracted.linesByKey.containsKey(k),
      );
      final bool hasInvalidSaleReturnedCogs = saleAcc.warnings.any(
        (w) => w.code == AccountingWarningCode.invalidReturnedCogsExceedsOriginal,
      );
      final bool hasUnreconcilableReturnItems =
          hasMissingReturnBreakdown ||
          hasInvalidReturnQty ||
          hasUnmatchedReturnItems;

      // Compute weight denominator for allocating the sale's exactPreTaxReversal
      // strictly across the items that were actually returned on this sale.
      double totalReturnedPreTaxWeight = 0.0;
      int totalReturnedQtyMatched = 0;
      final returnedWeightByKey = <String, double>{};
      for (final entry in extracted.linesByKey.entries) {
        final retQty = returnedQtyByKey[entry.key] ?? 0;
        if (retQty <= 0) continue;
        final origLine = entry.value;
        final unitPreTax = origLine.quantity > 0
            ? (origLine.preTaxNetRevenue / origLine.quantity)
            : 0.0;
        final w = unitPreTax * retQty;
        returnedWeightByKey[entry.key] = w;
        totalReturnedPreTaxWeight += w;
        totalReturnedQtyMatched += retQty;
      }

      for (final entry in extracted.linesByKey.entries) {
        final key = entry.key;
        final origLine = entry.value;
        final retQty = returnedQtyByKey[key] ?? 0;

        final agg = aggByKey.putIfAbsent(
          key,
          () => _MutableItemStat(
            itemKey: key,
            productId: origLine.productId > 0 ? origLine.productId : null,
            variantId: origLine.variantId,
            productName: origLine.productName,
            variantLabel: origLine.variantLabel,
          ),
        );
        if ((agg.variantLabel == null || agg.variantLabel!.isEmpty) &&
            origLine.variantLabel != null &&
            origLine.variantLabel!.isNotEmpty) {
          agg.variantLabel = origLine.variantLabel;
        }

        agg.grossQuantity += origLine.quantity;
        agg.returnedQuantity += retQty;

        // 1. Quantity completeness for this item on this sale
        int? lineNetQty;
        if (extracted.hasInvalidQuantity ||
            hasUnreconcilableReturnItems ||
            retQty > origLine.quantity) {
          agg.quantityComplete = false;
        } else {
          lineNetQty = origLine.quantity - retQty;
          agg.verifiedNetQuantity += lineNetQty;
        }

        // 2. Revenue completeness & net pre-tax revenue for this item
        double? lineNetRevenue;
        if (!saleAcc.isRevenueComplete || hasUnreconcilableReturnItems) {
          if (retQty == 0 &&
              !saleAcc.isPartiallyReturned &&
              saleAcc.originalPreTaxRevenue != null &&
              !hasUnreconcilableReturnItems) {
            lineNetRevenue = origLine.preTaxNetRevenue;
            agg.verifiedNetPreTaxRevenue += lineNetRevenue;
          } else {
            agg.revenueComplete = false;
          }
        } else {
          final double salePreTaxReversal = saleAcc.preTaxReversal ?? 0.0;
          double allocatedReversal = 0.0;
          if (retQty > 0 && salePreTaxReversal > epsilon) {
            if (totalReturnedPreTaxWeight > epsilon) {
              allocatedReversal =
                  salePreTaxReversal *
                  ((returnedWeightByKey[key] ?? 0.0) /
                      totalReturnedPreTaxWeight);
            } else if (totalReturnedQtyMatched > 0) {
              allocatedReversal =
                  salePreTaxReversal * (retQty / totalReturnedQtyMatched);
            }
          }
          final double rawLineNetRev =
              origLine.preTaxNetRevenue - allocatedReversal;
          if (rawLineNetRev < -amountTolerance) {
            agg.revenueComplete = false;
          } else {
            lineNetRevenue = rawLineNetRev <= epsilon ? 0.0 : rawLineNetRev;
            agg.verifiedNetPreTaxRevenue += lineNetRevenue;
          }
        }

        // 3. COGS completeness & net COGS for this item
        double? lineNetCogs;
        if (origLine.totalCogs == null ||
            extracted.hasInvalidQuantity ||
            hasUnreconcilableReturnItems ||
            lineNetQty == null) {
          agg.cogsComplete = false;
        } else if (retQty > 0 &&
            (unknownCogsKeys.contains(key) || hasInvalidSaleReturnedCogs)) {
          agg.cogsComplete = false;
        } else {
          final double unitCost = origLine.quantity > 0
              ? (origLine.totalCogs! / origLine.quantity)
              : 0.0;
          final double returnedLineCogs = unitCost * retQty;
          final double rawNetLineCogs = origLine.totalCogs! - returnedLineCogs;
          if (rawNetLineCogs < -amountTolerance) {
            agg.cogsComplete = false;
          } else {
            lineNetCogs = rawNetLineCogs <= epsilon ? 0.0 : rawNetLineCogs;
            agg.verifiedNetCogs += lineNetCogs;
          }
        }

        // 4. Profit completeness & net profit for this item
        if (lineNetRevenue != null && lineNetCogs != null) {
          final double rawProfit = lineNetRevenue - lineNetCogs;
          agg.verifiedNetProfit += rawProfit.abs() <= epsilon ? 0.0 : rawProfit;
        } else {
          agg.profitComplete = false;
        }
      }
    }

    final stats = aggByKey.values
        .map(
          (a) => ItemNetAccountingStat(
            itemKey: a.itemKey,
            productId: a.productId,
            variantId: a.variantId,
            productName: a.productName,
            variantLabel: a.variantLabel,
            grossQuantity: a.grossQuantity,
            returnedQuantity: a.returnedQuantity,
            netQuantity: a.quantityComplete ? a.verifiedNetQuantity : null,
            verifiedBasisNetQuantity: a.verifiedNetQuantity,
            netPreTaxRevenue: a.revenueComplete
                ? a.verifiedNetPreTaxRevenue
                : null,
            verifiedBasisNetPreTaxRevenue: a.verifiedNetPreTaxRevenue,
            netCogs: a.cogsComplete ? a.verifiedNetCogs : null,
            verifiedBasisNetCogs: a.verifiedNetCogs,
            netProfit: (a.profitComplete && a.revenueComplete && a.cogsComplete)
                ? a.verifiedNetProfit
                : null,
            verifiedBasisNetProfit: a.verifiedNetProfit,
            quantityCompleteness: a.quantityComplete
                ? AccountingCompleteness.complete
                : AccountingCompleteness.incomplete,
            revenueCompleteness: a.revenueComplete
                ? AccountingCompleteness.complete
                : AccountingCompleteness.incomplete,
            cogsCompleteness: a.cogsComplete
                ? AccountingCompleteness.complete
                : AccountingCompleteness.incomplete,
            profitCompleteness:
                (a.profitComplete && a.revenueComplete && a.cogsComplete)
                ? AccountingCompleteness.complete
                : AccountingCompleteness.incomplete,
          ),
        )
        .toList();

    stats.sort((a, b) {
      final revCmp = b.verifiedBasisNetPreTaxRevenue.compareTo(
        a.verifiedBasisNetPreTaxRevenue,
      );
      if (revCmp != 0) return revCmp;
      final nameCmp = a.productName.toLowerCase().compareTo(
        b.productName.toLowerCase(),
      );
      if (nameCmp != 0) return nameCmp;
      return (a.variantId ?? 0).compareTo(b.variantId ?? 0);
    });

    return List<ItemNetAccountingStat>.unmodifiable(stats);
  }

  static bool _inDateRange(DateTime dt, DateTime? start, DateTime? end) {
    if (start != null && dt.isBefore(start)) return false;
    if (end != null && dt.isAfter(end)) return false;
    return true;
  }

  /// Extracts merged per-`(productId, variantId)` lines and verified original
  /// COGS directly from raw `sale.itemsJson` (without `CartItem.fromMap`
  /// `?? 0.0` coercion) or falls back to legacy single-item `Sale` columns when
  /// `items_json == null`.
  static _ExtractedSaleLines _extractOriginalSaleLines(
    Sale sale, {
    required double? originalPreTaxRevenue,
  }) {
    final rawJson = sale.itemsJson;
    if (rawJson != null && rawJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is List && decoded.isNotEmpty) {
          final rawLines = <_RawParsedLine>[];
          bool allCostsKnown = true;
          bool hasInvalidQty = false;
          int totalQty = 0;
          double totalRawSubtotal = 0.0;

          for (final entry in decoded) {
            if (entry is! Map) continue;
            final map = Map<String, dynamic>.from(entry);
            final pid = (map['product_id'] as num?)?.toInt() ?? 0;
            final vid = (map['variant_id'] as num?)?.toInt();
            final vLabel = map['variant_label']?.toString().trim();
            final pName = (map['product_name'] ?? sale.productName)
                .toString()
                .trim();
            final rawQty = map['quantity'];
            if (rawQty is! num || !rawQty.isFinite || rawQty <= 0) {
              hasInvalidQty = true;
              continue;
            }
            final qty = rawQty.toInt();
            if (qty <= 0) {
              hasInvalidQty = true;
              continue;
            }

            final unitPrice = (map['unit_price'] as num?)?.toDouble() ?? 0.0;
            final lineSubtotal =
                (unitPrice.isFinite && unitPrice >= 0) ? unitPrice * qty : 0.0;

            double? unitCost;
            if (map.containsKey('buying_price') && map['buying_price'] is num) {
              final c = (map['buying_price'] as num).toDouble();
              if (c.isFinite && c >= 0.0) {
                // Guard against legacy 0.0 placeholder on single-line JSON when
                // parent sale row carries a positive historical buying_price
                if (c == 0.0 &&
                    decoded.length == 1 &&
                    sale.buyingPrice.isFinite &&
                    sale.buyingPrice > epsilon) {
                  unitCost = null;
                } else {
                  unitCost = c;
                }
              }
            }

            if (unitCost == null) {
              allCostsKnown = false;
            }
            totalQty += qty;
            totalRawSubtotal += lineSubtotal;
            rawLines.add(
              _RawParsedLine(
                key: buildItemKey(
                  productId: pid,
                  variantId: vid,
                  productName: pName,
                ),
                productId: pid,
                variantId: vid,
                productName: pName.isNotEmpty ? pName : 'Unnamed Item',
                variantLabel:
                    (vLabel != null && vLabel.isNotEmpty) ? vLabel : null,
                quantity: qty,
                grossSubtotal: lineSubtotal,
                lineCogs: unitCost != null ? unitCost * qty : null,
              ),
            );
          }

          if (rawLines.isNotEmpty) {
            final targetPreTax =
                originalPreTaxRevenue ??
                ((sale.totalAmount - sale.tax) > 0
                    ? (sale.totalAmount - sale.tax)
                    : 0.0);

            // Merge duplicate (productId, variantId) lines within this sale
            final merged = <String, _MergedOriginalLine>{};
            for (final line in rawLines) {
              final double weight = totalRawSubtotal > epsilon
                  ? (line.grossSubtotal / totalRawSubtotal)
                  : (1.0 / rawLines.length);
              final double allocatedPreTax = targetPreTax * weight;

              final existing = merged[line.key];
              if (existing == null) {
                merged[line.key] = _MergedOriginalLine(
                  productId: line.productId,
                  variantId: line.variantId,
                  productName: line.productName,
                  variantLabel: line.variantLabel,
                  quantity: line.quantity,
                  preTaxNetRevenue: allocatedPreTax,
                  totalCogs: line.lineCogs,
                );
              } else {
                existing.quantity += line.quantity;
                existing.preTaxNetRevenue += allocatedPreTax;
                if (existing.totalCogs == null || line.lineCogs == null) {
                  existing.totalCogs = null;
                } else {
                  existing.totalCogs = existing.totalCogs! + line.lineCogs!;
                }
              }
            }

            double? totalCogs;
            if (allCostsKnown) {
              totalCogs = merged.values.fold<double>(
                0.0,
                (sum, l) => sum + (l.totalCogs ?? 0.0),
              );
            }

            return _ExtractedSaleLines(
              linesByKey: merged,
              totalQuantity: totalQty,
              totalCogs: hasInvalidQty ? null : totalCogs,
              hasInvalidQuantity: hasInvalidQty,
            );
          } else if (hasInvalidQty) {
            return const _ExtractedSaleLines(
              linesByKey: {},
              totalQuantity: 0,
              totalCogs: null,
              hasInvalidQuantity: true,
            );
          }
        }
      } catch (_) {
        // Fall through to legacy single-item fallback below
      }
    }

    // Legacy single-item fallback when items_json == null or empty
    final bool hasInvalidLegacyQty = sale.quantity < 0;
    final int qty = sale.quantity > 0 ? sale.quantity : 0;
    final double targetPreTax =
        originalPreTaxRevenue ??
        ((sale.totalAmount.isFinite &&
                sale.tax.isFinite &&
                sale.totalAmount - sale.tax > 0)
            ? (sale.totalAmount - sale.tax)
            : 0.0);

    double? legacyCogs;
    if (hasInvalidLegacyQty) {
      legacyCogs = null;
    } else if (qty == 0) {
      legacyCogs = 0.0;
    } else if (!sale.buyingPrice.isFinite || sale.buyingPrice < 0.0) {
      legacyCogs = null;
    } else if (sale.buyingPrice == 0.0 &&
        targetPreTax > epsilon &&
        sale.profit.isFinite &&
        sale.profit < targetPreTax - amountTolerance) {
      // Legacy buying_price defaulted to 0.0 even though sale.profit implies a
      // positive historical cost -> treat original COGS as unknown rather than
      // fabricating 0.0.
      legacyCogs = null;
    } else {
      legacyCogs = sale.buyingPrice * qty;
    }

    final pName = sale.productName.trim().isNotEmpty
        ? sale.productName.trim()
        : 'General Item';
    final key = buildItemKey(
      productId: sale.productId,
      variantId: null,
      productName: pName,
    );

    final merged = <String, _MergedOriginalLine>{
      if (qty > 0 || sale.productId > 0)
        key: _MergedOriginalLine(
          productId: sale.productId,
          variantId: null,
          productName: pName,
          variantLabel: null,
          quantity: qty,
          preTaxNetRevenue: targetPreTax,
          totalCogs: legacyCogs,
        ),
    };

    return _ExtractedSaleLines(
      linesByKey: merged,
      totalQuantity: qty,
      totalCogs: legacyCogs,
      hasInvalidQuantity: hasInvalidLegacyQty,
    );
  }

  static _ExtractedReturnLines _extractReturnLineQuantities(SaleReturn ret) {
    final raw = ret.itemsJson;
    if (raw == null || raw.trim().isEmpty) {
      return const _ExtractedReturnLines(
        qtyByKey: {},
        hasInvalidQuantity: false,
      );
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List || decoded.isEmpty) {
        return const _ExtractedReturnLines(
          qtyByKey: {},
          hasInvalidQuantity: false,
        );
      }
      final result = <String, int>{};
      bool hasInvalidQty = false;
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final map = Map<String, dynamic>.from(entry);
        final pid = (map['product_id'] as num?)?.toInt() ?? 0;
        final vid = (map['variant_id'] as num?)?.toInt();
        final pName = (map['product_name'] ?? '').toString().trim();
        final rawQty = map['quantity'];
        if (rawQty is! num || !rawQty.isFinite || rawQty <= 0) {
          hasInvalidQty = true;
          continue;
        }
        final qty = rawQty.toInt();
        if (qty <= 0) {
          hasInvalidQty = true;
          continue;
        }
        final key = buildItemKey(
          productId: pid,
          variantId: vid,
          productName: pName,
        );
        result[key] = (result[key] ?? 0) + qty;
      }
      return _ExtractedReturnLines(
        qtyByKey: result,
        hasInvalidQuantity: hasInvalidQty,
      );
    } catch (_) {
      return const _ExtractedReturnLines(
        qtyByKey: {},
        hasInvalidQuantity: false,
      );
    }
  }
}

class _RawParsedLine {
  final String key;
  final int productId;
  final int? variantId;
  final String productName;
  final String? variantLabel;
  final int quantity;
  final double grossSubtotal;
  final double? lineCogs;

  const _RawParsedLine({
    required this.key,
    required this.productId,
    required this.variantId,
    required this.productName,
    required this.variantLabel,
    required this.quantity,
    required this.grossSubtotal,
    required this.lineCogs,
  });
}

class _MergedOriginalLine {
  final int productId;
  final int? variantId;
  final String productName;
  final String? variantLabel;
  int quantity;
  double preTaxNetRevenue;
  double? totalCogs;

  _MergedOriginalLine({
    required this.productId,
    required this.variantId,
    required this.productName,
    required this.variantLabel,
    required this.quantity,
    required this.preTaxNetRevenue,
    required this.totalCogs,
  });
}

class _ExtractedSaleLines {
  final Map<String, _MergedOriginalLine> linesByKey;
  final int totalQuantity;
  final double? totalCogs;
  final bool hasInvalidQuantity;

  const _ExtractedSaleLines({
    required this.linesByKey,
    required this.totalQuantity,
    required this.totalCogs,
    required this.hasInvalidQuantity,
  });
}

class _ExtractedReturnLines {
  final Map<String, int> qtyByKey;
  final bool hasInvalidQuantity;

  const _ExtractedReturnLines({
    required this.qtyByKey,
    required this.hasInvalidQuantity,
  });
}

class _MutableItemStat {
  final String itemKey;
  final int? productId;
  final int? variantId;
  final String productName;
  String? variantLabel;

  int grossQuantity = 0;
  int returnedQuantity = 0;
  int verifiedNetQuantity = 0;

  double verifiedNetPreTaxRevenue = 0.0;
  double verifiedNetCogs = 0.0;
  double verifiedNetProfit = 0.0;

  bool quantityComplete = true;
  bool revenueComplete = true;
  bool cogsComplete = true;
  bool profitComplete = true;

  _MutableItemStat({
    required this.itemKey,
    required this.productId,
    required this.variantId,
    required this.productName,
    this.variantLabel,
  });
}
