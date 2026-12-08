import 'package:intl/intl.dart';
import 'constants.dart';
import 'sales_accounting_utils.dart';

/// Pure UI/presentation formatting helpers for Schema v9 canonical accounting
/// results produced by [SalesAccountingUtils].
///
/// Contains ZERO accounting formulas — all calculations remain exclusively in
/// [SalesAccountingUtils].
class AccountingDisplayUtils {
  AccountingDisplayUtils._();

  static const String incompleteLabel = 'Incomplete';

  static final NumberFormat _intCurrency = NumberFormat('#,##0');
  static final NumberFormat _decCurrency = NumberFormat('#,##0.00');

  static String formatCurrency(double amount, {bool showDecimals = false}) {
    final symbol = AppStrings.currency;
    final prefix = amount < 0 ? '-$symbol ' : '$symbol ';
    final absVal = amount.abs();
    return '$prefix${showDecimals ? _decCurrency.format(absVal) : _intCurrency.format(absVal)}';
  }

  static String formatCurrencyOrIncomplete(
    double? amount, {
    bool showDecimals = false,
  }) {
    if (amount == null || !amount.isFinite) return incompleteLabel;
    return formatCurrency(amount, showDecimals: showDecimals);
  }

  static String formatCountOrIncomplete(int? count) {
    if (count == null) return incompleteLabel;
    return '$count';
  }

  static String formatUnitsOrIncomplete(
    int? units, {
    String singular = 'unit',
    String plural = 'units',
  }) {
    if (units == null) return incompleteLabel;
    return '$units ${units == 1 ? singular : plural}';
  }

  static String verifiedBasisCurrencyNote(
    double verifiedBasis,
    int incompleteCount, {
    bool showDecimals = false,
    String recordNoun = 'record',
  }) {
    final safeCount = incompleteCount < 1 ? 1 : incompleteCount;
    final noun = safeCount == 1 ? recordNoun : '${recordNoun}s';
    return 'Verified basis: ${formatCurrency(verifiedBasis, showDecimals: showDecimals)} ($safeCount incomplete $noun)';
  }

  static String verifiedBasisUnitsNote(
    int verifiedBasisUnits,
    int incompleteCount, {
    String recordNoun = 'record',
  }) {
    final safeCount = incompleteCount < 1 ? 1 : incompleteCount;
    final noun = safeCount == 1 ? recordNoun : '${recordNoun}s';
    return 'Verified basis: $verifiedBasisUnits ($safeCount incomplete $noun)';
  }

  static int countIncompleteRevenueSales(PeriodSalesAccountingResult period) {
    int count = 0;
    for (final r in period.saleResults) {
      if (!r.isFullyReturned && !r.isRevenueComplete) count++;
    }
    return count;
  }

  static int countIncompleteCogsSales(PeriodSalesAccountingResult period) {
    int count = 0;
    for (final r in period.saleResults) {
      if (!r.isFullyReturned && !r.isCogsComplete) count++;
    }
    return count;
  }

  static int countIncompleteGrossProfitSales(
    PeriodSalesAccountingResult period,
  ) {
    int count = 0;
    for (final r in period.saleResults) {
      if (!r.isFullyReturned && !r.isProfitComplete) count++;
    }
    return count;
  }

  static int countInvalidExpenseRecords(PeriodSalesAccountingResult period) {
    return period.warnings
        .where((w) => w.code == AccountingWarningCode.invalidExpenseAmount)
        .length;
  }

  static int countIncompleteNetProfitRecords(
    PeriodSalesAccountingResult period,
  ) {
    return countIncompleteGrossProfitSales(period) +
        countInvalidExpenseRecords(period);
  }

  static int countIncompleteDueSales(PeriodSalesAccountingResult period) {
    int count = 0;
    for (final r in period.saleResults) {
      if (!r.isFullyReturned && !r.isDuePaymentComplete) count++;
    }
    return count;
  }

  static int countIncompleteUnitSales(PeriodSalesAccountingResult period) {
    int count = 0;
    for (final r in period.saleResults) {
      if (!r.isFullyReturned && r.netQuantity == null) count++;
    }
    return count;
  }

  static int countTotalIncompleteRecords(PeriodSalesAccountingResult period) {
    int count = 0;
    for (final r in period.saleResults) {
      if (!r.isFullyReturned &&
          (!r.isRevenueComplete ||
              !r.isDuePaymentComplete ||
              !r.isCogsComplete ||
              !r.isProfitComplete ||
              r.netQuantity == null)) {
        count++;
      }
    }
    return count + countInvalidExpenseRecords(period);
  }

  static bool hasAnyIncompleteDimension(PeriodSalesAccountingResult period) {
    return !period.isRevenueComplete ||
        !period.isDuePaymentComplete ||
        !period.isCogsComplete ||
        !period.isProfitComplete ||
        period.netUnits == null ||
        period.operatingExpenses == null ||
        period.hasWarnings;
  }

  /// Normalizes [SaleAccountingResult.effectivePaymentStatus] for UI labels.
  static String formatPaymentStatus(
    String? effectiveStatus, {
    bool useShortPartial = false,
  }) {
    if (effectiveStatus == null) return incompleteLabel;
    if (effectiveStatus == 'Partial') {
      return useShortPartial ? 'Partial' : 'Partially Paid';
    }
    return effectiveStatus;
  }

  /// Concise human-readable summary of incomplete accounting warnings for
  /// banners and PDF callouts.
  static String buildPeriodWarningSummary(PeriodSalesAccountingResult period) {
    final parts = <String>[];
    if (period.unknownBalanceDeductionRecordCount > 0) {
      final n = period.unknownBalanceDeductionRecordCount;
      parts.add(
        '$n legacy return${n == 1 ? '' : 's'} with unknown balance deduction',
      );
    }
    if (period.unknownReturnedCogsRecordCount > 0) {
      final n = period.unknownReturnedCogsRecordCount;
      parts.add(
        '$n return${n == 1 ? '' : 's'} with unknown historical COGS',
      );
    }
    final invalidExpenses = countInvalidExpenseRecords(period);
    if (invalidExpenses > 0) {
      parts.add(
        '$invalidExpenses invalid operating expense record${invalidExpenses == 1 ? '' : 's'}',
      );
    }
    final otherWarnings = period.warnings
        .where(
          (w) =>
              w.code != AccountingWarningCode.unknownLegacyBalanceDeduction &&
              w.code != AccountingWarningCode.unknownReturnedCogs &&
              w.code != AccountingWarningCode.invalidExpenseAmount,
        )
        .length;
    if (otherWarnings > 0) {
      parts.add(
        '$otherWarnings data-integrity warning${otherWarnings == 1 ? '' : 's'}',
      );
    }

    if (parts.isEmpty) {
      final totalInc = countTotalIncompleteRecords(period);
      if (totalInc > 0) {
        return '$totalInc record${totalInc == 1 ? '' : 's'} have incomplete accounting data; affected totals are shown as Incomplete rather than treated as zero.';
      }
      return 'Some records have incomplete historical accounting data; affected totals are shown as Incomplete.';
    }

    return 'Accounting incomplete due to ${parts.join(', ')}. Affected totals are marked Incomplete rather than silently treated as zero.';
  }
}
