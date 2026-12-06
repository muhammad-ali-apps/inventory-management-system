import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../utils/constants.dart';
import '../utils/costing_utils.dart';
import '../utils/stock_utils.dart';
import 'compatibility_models.dart';
import 'customer_model.dart';
import 'product_model.dart';
import 'purchase_model.dart';
import 'sale_model.dart';
import 'supplier_model.dart';

/// Date filter presets for the Dashboard.
enum DashboardDatePreset {
  today,
  last7Days,
  last30Days,
  thisMonth,
  allTime,
  custom,
}

extension DashboardDatePresetX on DashboardDatePreset {
  String get shortLabel {
    switch (this) {
      case DashboardDatePreset.today:
        return 'Today';
      case DashboardDatePreset.last7Days:
        return '7 Days';
      case DashboardDatePreset.last30Days:
        return '30 Days';
      case DashboardDatePreset.thisMonth:
        return 'This Month';
      case DashboardDatePreset.allTime:
        return 'All Time';
      case DashboardDatePreset.custom:
        return 'Custom';
    }
  }
}

/// Time-series bucket for the Sales & Purchase performance chart.
class DashboardChartBucket {
  final String label;
  final String tooltipTitle;
  final double salesTotal;
  final double netPurchasesTotal;
  final double grossPurchasesTotal;
  final double purchaseReturnsTotal;
  final int salesCount;
  final int purchasesCount;

  const DashboardChartBucket({
    required this.label,
    required this.tooltipTitle,
    required this.salesTotal,
    required this.netPurchasesTotal,
    required this.grossPurchasesTotal,
    required this.purchaseReturnsTotal,
    required this.salesCount,
    required this.purchasesCount,
  });

  double get netCashFlow => salesTotal - netPurchasesTotal;
}

/// Ranked accessory sales item derived from real non-returned sales.
class TopSellingProductStat {
  final String key;
  final int? productId;
  final String productName;
  final String? brand;
  final int unitsSold;
  final double revenue;
  final double profit;

  const TopSellingProductStat({
    required this.key,
    this.productId,
    required this.productName,
    this.brand,
    required this.unitsSold,
    required this.revenue,
    required this.profit,
  });
}

/// Brand-level performance computed from real `Product.brand` and sales.
class BrandPerformanceStat {
  final String brand;
  final int productCount;
  final int totalStockUnits;
  final double stockValue;
  final int unitsSold;
  final double revenue;
  final double profit;

  const BrandPerformanceStat({
    required this.brand,
    required this.productCount,
    required this.totalStockUnits,
    required this.stockValue,
    required this.unitsSold,
    required this.revenue,
    required this.profit,
  });
}

/// Category-wise stock breakdown computed strictly from real `products` and
/// `accessory_categories` (purchase-cost valuation, unit count, low-stock count).
class CategoryStockStat {
  final String categoryName;
  final String groupType; // 'mobile', 'laptop', 'other'
  final int productCount;
  final int totalUnits;
  final int lowStockCount;
  final double costValue;

  const CategoryStockStat({
    required this.categoryName,
    required this.groupType,
    required this.productCount,
    required this.totalUnits,
    required this.lowStockCount,
    required this.costValue,
  });

  bool get isUncategorized => categoryName.trim().toLowerCase() == 'uncategorized';

  String get groupLabel {
    switch (groupType) {
      case 'mobile':
        return 'Mobile Accessories';
      case 'laptop':
        return 'Laptop Accessories';
      default:
        return isUncategorized ? 'Unassigned' : 'General';
    }
  }
}

/// Return classification for a purchase in Recent Transactions.
enum PurchaseReturnState {
  none,
  partiallyReturned,
  fullyReturned,
}

/// Unified transaction item for the Recent Transactions table.
enum DashboardTransactionType { sale, purchase }

class DashboardTransaction {
  final DashboardTransactionType type;
  final String referenceNo;
  final String itemSummary;
  final String partyName;
  final DateTime timestamp;
  final String paymentMethod;
  final String statusLabel;
  final double amount;
  final double? profit;
  final double returnedAmount;
  final bool isReturnedSale;
  final PurchaseReturnState purchaseReturnState;
  final Sale? sale;
  final Purchase? purchase;

  const DashboardTransaction({
    required this.type,
    required this.referenceNo,
    required this.itemSummary,
    required this.partyName,
    required this.timestamp,
    required this.paymentMethod,
    required this.statusLabel,
    required this.amount,
    this.profit,
    this.returnedAmount = 0.0,
    this.isReturnedSale = false,
    this.purchaseReturnState = PurchaseReturnState.none,
    this.sale,
    this.purchase,
  });
}

/// Real operational notification derived from SQLite data.
enum DashboardAlertSeverity { critical, warning, info }

class DashboardNotificationItem {
  final String title;
  final String subtitle;
  final String actionLabel;
  final DashboardAlertSeverity severity;
  final String route;
  final Product? productToRestock;

  const DashboardNotificationItem({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.severity,
    required this.route,
    this.productToRestock,
  });
}

/// Lightweight search result item from already-loaded real records.
enum GlobalSearchCategory { product, customer, supplier, sale, purchase }

class GlobalSearchResult {
  final GlobalSearchCategory category;
  final String title;
  final String subtitle;
  final String? trailing;
  final Product? product;
  final Customer? customer;
  final Supplier? supplier;
  final Sale? sale;
  final Purchase? purchase;

  const GlobalSearchResult({
    required this.category,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.product,
    this.customer,
    this.supplier,
    this.sale,
    this.purchase,
  });
}

/// Complete computed view-model snapshot for the Mobile & Laptop Accessories Dashboard.
class DashboardViewData {
  // Date range context
  final DashboardDatePreset preset;
  final DateTimeRange? activeRange;
  final String rangeDescription;

  // KPI 1: Today's Sales (always today, excludes returned sales)
  final double todaySales;
  final double todaySalesProfit;
  final int todaySalesCount;

  // Period Sales (date-range filtered, excludes returned sales)
  final double periodSales;
  final double periodSalesProfit;
  final int periodSalesCount;
  final double? salesTrendPercent;

  // Period Net Purchases (date-range filtered, Gross - Purchase Returns)
  final double periodNetPurchases;
  final double periodGrossPurchases;
  final double periodPurchaseReturns;
  final int periodPurchasesCount;
  final double? purchasesTrendPercent;

  // Current Inventory (date-range independent)
  final int totalProducts;
  final int inStockCount;
  final int lowStockCount;
  final int outOfStockCount;
  final int totalStockUnits;
  final double inventoryCostValue;
  final double inventoryRetailValue;
  final double inventoryEstimatedMargin;

  // Chart buckets
  final List<DashboardChartBucket> chartBuckets;

  // Alerts (current inventory — date-range independent)
  final List<Product> outOfStockProducts;
  final List<Product> lowStockOnlyProducts;
  final List<Product> allAlertProducts;

  // Recent Transactions (most recent Sales + Purchases)
  final List<DashboardTransaction> recentTransactions;

  // Top-Selling Accessories (date-range filtered, reconciled profit)
  final List<TopSellingProductStat> topSellingProducts;

  // Accessories Analytics
  final List<BrandPerformanceStat> brandPerformance;
  final List<CategoryStockStat> categoryStock;

  // Outstanding Balances (current point-in-time balances)
  final double totalReceivables;
  final double totalPayables;
  final List<Customer> receivableCustomers;
  final List<Supplier> payableSuppliers;

  // Header Notifications
  final List<DashboardNotificationItem> notifications;

  const DashboardViewData({
    required this.preset,
    required this.activeRange,
    required this.rangeDescription,
    required this.todaySales,
    required this.todaySalesProfit,
    required this.todaySalesCount,
    required this.periodSales,
    required this.periodSalesProfit,
    required this.periodSalesCount,
    required this.salesTrendPercent,
    required this.periodNetPurchases,
    required this.periodGrossPurchases,
    required this.periodPurchaseReturns,
    required this.periodPurchasesCount,
    required this.purchasesTrendPercent,
    required this.totalProducts,
    required this.inStockCount,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.totalStockUnits,
    required this.inventoryCostValue,
    required this.inventoryRetailValue,
    required this.inventoryEstimatedMargin,
    required this.chartBuckets,
    required this.outOfStockProducts,
    required this.lowStockOnlyProducts,
    required this.allAlertProducts,
    required this.recentTransactions,
    required this.topSellingProducts,
    required this.brandPerformance,
    required this.categoryStock,
    required this.totalReceivables,
    required this.totalPayables,
    required this.receivableCustomers,
    required this.payableSuppliers,
    required this.notifications,
  });
}

/// Currency & compact number formatting helpers for the Dashboard.
class DashboardFormatters {
  static final NumberFormat _intCurrency = NumberFormat('#,##0');
  static final NumberFormat _decCurrency = NumberFormat('#,##0.00');
  static final DateFormat _shortDate = DateFormat('dd MMM yyyy');
  static final DateFormat _dayMonth = DateFormat('dd MMM');
  static final DateFormat _monthYear = DateFormat('MMM yy');
  static final DateFormat _dateTime = DateFormat('dd MMM, hh:mm a');

  static String currency(double amount, {bool showDecimals = false}) {
    final symbol = AppStrings.currency;
    final prefix = amount < 0 ? '-$symbol ' : '$symbol ';
    final absVal = amount.abs();
    return '$prefix${showDecimals ? _decCurrency.format(absVal) : _intCurrency.format(absVal)}';
  }

  static String compactAxis(double value) {
    final absVal = value.abs();
    final sign = value < 0 ? '-' : '';
    if (absVal >= 1000000) {
      return '$sign${(absVal / 1000000).toStringAsFixed(absVal >= 10000000 ? 0 : 1)}M';
    }
    if (absVal >= 1000) {
      return '$sign${(absVal / 1000).toStringAsFixed(absVal >= 100000 ? 0 : 1)}k';
    }
    return '$sign${absVal.toStringAsFixed(0)}';
  }

  static String shortDate(DateTime dt) => _shortDate.format(dt);
  static String dayMonth(DateTime dt) => _dayMonth.format(dt);
  static String monthYear(DateTime dt) => _monthYear.format(dt);
  static String dateTime(DateTime dt) => _dateTime.format(dt);
}

/// Pure in-memory analytics & search engine built strictly over real SQLite records.
class DashboardAnalytics {
  static DateTime _startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime _endOfDay(DateTime d) =>
      DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

  static DateTimeRange? resolveRange(
    DashboardDatePreset preset, {
    DateTimeRange? customRange,
    DateTime? referenceNow,
  }) {
    final now = referenceNow ?? DateTime.now();
    final todayEnd = _endOfDay(now);

    switch (preset) {
      case DashboardDatePreset.today:
        return DateTimeRange(start: _startOfDay(now), end: todayEnd);
      case DashboardDatePreset.last7Days:
        final start = _startOfDay(now.subtract(const Duration(days: 6)));
        return DateTimeRange(start: start, end: todayEnd);
      case DashboardDatePreset.last30Days:
        final start = _startOfDay(now.subtract(const Duration(days: 29)));
        return DateTimeRange(start: start, end: todayEnd);
      case DashboardDatePreset.thisMonth:
        final start = DateTime(now.year, now.month, 1);
        return DateTimeRange(start: start, end: todayEnd);
      case DashboardDatePreset.allTime:
        return null;
      case DashboardDatePreset.custom:
        if (customRange == null) {
          final start = _startOfDay(now.subtract(const Duration(days: 29)));
          return DateTimeRange(start: start, end: todayEnd);
        }
        return DateTimeRange(
          start: _startOfDay(customRange.start),
          end: _endOfDay(customRange.end),
        );
    }
  }

  static DateTimeRange? _previousRange(
    DashboardDatePreset preset,
    DateTimeRange? activeRange,
  ) {
    if (activeRange == null || preset == DashboardDatePreset.allTime) {
      return null;
    }
    if (preset == DashboardDatePreset.thisMonth) {
      final prevMonthStart =
          DateTime(activeRange.start.year, activeRange.start.month - 1, 1);
      final prevMonthEnd = _endOfDay(
        DateTime(activeRange.start.year, activeRange.start.month, 0),
      );
      return DateTimeRange(start: prevMonthStart, end: prevMonthEnd);
    }
    final days = activeRange.end.difference(activeRange.start).inDays + 1;
    final prevEnd =
        _endOfDay(activeRange.start.subtract(const Duration(days: 1)));
    final prevStart =
        _startOfDay(activeRange.start.subtract(Duration(days: days)));
    return DateTimeRange(start: prevStart, end: prevEnd);
  }

  static bool _inRange(DateTime dt, DateTimeRange? range) {
    if (range == null) return true;
    return !dt.isBefore(range.start) && !dt.isAfter(range.end);
  }

  static double? _trendPercent(double current, double previous) {
    if (previous == 0) return null;
    return ((current - previous) / previous.abs()) * 100.0;
  }

  static String _describeRange(
    DashboardDatePreset preset,
    DateTimeRange? range,
  ) {
    if (preset == DashboardDatePreset.allTime || range == null) {
      return 'All recorded activity';
    }
    if (preset == DashboardDatePreset.today) {
      return DashboardFormatters.shortDate(range.start);
    }
    return '${DashboardFormatters.dayMonth(range.start)} – ${DashboardFormatters.shortDate(range.end)}';
  }

  static DashboardViewData compute({
    required DashboardDatePreset preset,
    DateTimeRange? customRange,
    required List<Product> products,
    required List<Product> lowStockProducts,
    required List<AccessoryCategory> managedCategories,
    required List<Sale> sales,
    required List<Purchase> purchases,
    required List<PurchaseReturn> purchaseReturns,
    required List<Customer> udhaarCustomers,
    required List<Supplier> suppliers,
    required double inventoryCostValue,
    required double inventoryRetailValue,
    required double totalReceivables,
    required double totalPayables,
    Map<int, List<SellableProductVariant>> variantsMap = const {},
    DateTime? referenceNow,
  }) {
    final now = referenceNow ?? DateTime.now();
    final activeRange = resolveRange(
      preset,
      customRange: customRange,
      referenceNow: now,
    );
    final prevRange = _previousRange(preset, activeRange);

    // 0. Today's Sales (always today, excludes returned sales)
    final todayRange =
        DateTimeRange(start: _startOfDay(now), end: _endOfDay(now));
    double todaySales = 0.0;
    double todaySalesProfit = 0.0;
    int todaySalesCount = 0;
    for (final s in sales) {
      if (s.isReturned == 0 && _inRange(s.saleDate, todayRange)) {
        todaySales += s.totalAmount;
        todaySalesProfit += s.profit;
        todaySalesCount++;
      }
    }

    // 1. Period Sales (non-returned sales within selected date range)
    final periodValidSales = sales
        .where((s) => s.isReturned == 0 && _inRange(s.saleDate, activeRange))
        .toList();
    double periodSales = 0.0;
    double periodSalesProfit = 0.0;
    for (final s in periodValidSales) {
      periodSales += s.totalAmount;
      periodSalesProfit += s.profit;
    }

    double? salesTrend;
    if (prevRange != null) {
      double prevSales = 0.0;
      for (final s in sales) {
        if (s.isReturned == 0 && _inRange(s.saleDate, prevRange)) {
          prevSales += s.totalAmount;
        }
      }
      salesTrend = _trendPercent(periodSales, prevSales);
    }

    // 2. Net Purchases (Gross Purchases minus Purchase Returns in range)
    final periodPurchasesList =
        purchases.where((p) => _inRange(p.purchaseDate, activeRange)).toList();
    final periodReturnsList = purchaseReturns
        .where((r) => _inRange(r.returnDate, activeRange))
        .toList();

    double periodGrossPurchases = 0.0;
    for (final p in periodPurchasesList) {
      periodGrossPurchases += p.totalAmount;
    }
    double periodPurchaseReturns = 0.0;
    for (final r in periodReturnsList) {
      periodPurchaseReturns += r.totalAmount;
    }
    final periodNetPurchases = periodGrossPurchases - periodPurchaseReturns;

    double? purchasesTrend;
    if (prevRange != null) {
      double prevGross = 0.0;
      for (final p in purchases) {
        if (_inRange(p.purchaseDate, prevRange)) prevGross += p.totalAmount;
      }
      double prevReturns = 0.0;
      for (final r in purchaseReturns) {
        if (_inRange(r.returnDate, prevRange)) prevReturns += r.totalAmount;
      }
      purchasesTrend = _trendPercent(periodNetPurchases, prevGross - prevReturns);
    }

    // 3. Current Inventory (strictly date-range independent, variant-aware stock & cost)
    int effStock(Product p) => StockUtils.effectiveStock(
      p,
      p.id != null
          ? (variantsMap[p.id!] ?? const <SellableProductVariant>[])
          : const <SellableProductVariant>[],
    );

    final outOfStockProducts =
        products.where((p) => StockUtils.isOutOfStock(effStock(p))).toList()
          ..sort((a, b) => a.name.compareTo(b.name));
    final lowStockOnlyProducts = products
        .where((p) => StockUtils.isLowStock(effStock(p), p.minStockLevel))
        .toList()
      ..sort((a, b) => effStock(a).compareTo(effStock(b)));

    final allAlertProducts = <Product>[
      ...outOfStockProducts,
      ...lowStockOnlyProducts,
    ];
    if (allAlertProducts.isEmpty && lowStockProducts.isNotEmpty) {
      allAlertProducts.addAll(lowStockProducts);
    }

    final int inStockCount = products
        .where((p) => StockUtils.isHealthyStock(effStock(p), p.minStockLevel))
        .length;
    final int totalStockUnits = products.fold<int>(
      0,
      (sum, p) {
        final q = effStock(p);
        return sum + (q > 0 ? q : 0);
      },
    );
    final double inventoryEstimatedMargin =
        inventoryRetailValue - inventoryCostValue;

    // 4. Chart Buckets
    final chartBuckets = _buildChartBuckets(
      preset: preset,
      activeRange: activeRange,
      validSales: periodValidSales,
      periodPurchases: periodPurchasesList,
      periodPurchaseReturns: periodReturnsList,
      now: now,
    );

    // 5. Recent Transactions
    final Map<int, double> returnedByPurchaseId = {};
    for (final ret in purchaseReturns) {
      if (ret.purchaseId != null) {
        returnedByPurchaseId[ret.purchaseId!] =
            (returnedByPurchaseId[ret.purchaseId!] ?? 0.0) + ret.totalAmount;
      }
    }

    final List<DashboardTransaction> combined = [];
    for (final s in sales.take(20)) {
      final inv = (s.invoiceNo != null && s.invoiceNo!.trim().isNotEmpty)
          ? s.invoiceNo!.trim()
          : (s.id != null ? 'INV-${s.id.toString().padLeft(5, '0')}' : 'INV');
      final isRet = s.isReturned == 1;
      combined.add(
        DashboardTransaction(
          type: DashboardTransactionType.sale,
          referenceNo: inv,
          itemSummary: s.productName,
          partyName: (s.customerName != null && s.customerName!.trim().isNotEmpty)
              ? s.customerName!.trim()
              : 'Walk-in Customer',
          timestamp: s.saleDate,
          paymentMethod: s.paymentMethod,
          statusLabel: isRet ? 'Returned' : s.paymentStatus,
          amount: s.totalAmount,
          profit: s.profit,
          isReturnedSale: isRet,
          sale: s,
        ),
      );
    }

    for (final p in purchases.take(20)) {
      final returnedAmt =
          p.id != null ? (returnedByPurchaseId[p.id!] ?? 0.0) : 0.0;
      PurchaseReturnState returnState = PurchaseReturnState.none;
      String status = p.paymentStatus;
      if (returnedAmt > 0.009) {
        if (p.totalAmount > 0 && returnedAmt >= p.totalAmount - 0.01) {
          returnState = PurchaseReturnState.fullyReturned;
          status = 'Fully Returned';
        } else {
          returnState = PurchaseReturnState.partiallyReturned;
          status = 'Partially Returned';
        }
      }

      String itemSummary;
      if (p.items.isEmpty) {
        itemSummary = 'Stock Purchase';
      } else if (p.items.length == 1) {
        itemSummary = '${p.items.first.productName} (${p.items.first.quantity})';
      } else {
        itemSummary =
            '${p.items.first.productName} +${p.items.length - 1} items';
      }

      combined.add(
        DashboardTransaction(
          type: DashboardTransactionType.purchase,
          referenceNo: p.invoiceNo.trim().isNotEmpty
              ? p.invoiceNo.trim()
              : (p.id != null ? 'PO-${p.id.toString().padLeft(5, '0')}' : 'PO'),
          itemSummary: itemSummary,
          partyName: p.supplierName.trim().isNotEmpty
              ? p.supplierName.trim()
              : 'Supplier',
          timestamp: p.purchaseDate,
          paymentMethod: p.paymentMethod,
          statusLabel: status,
          amount: p.totalAmount,
          returnedAmount: returnedAmt,
          purchaseReturnState: returnState,
          purchase: p,
        ),
      );
    }

    combined.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final recentTransactions = combined.take(15).toList();

    // 6. Top-Selling Accessories & Brand Performance
    final topSellingProducts =
        _computeTopSellingProducts(periodValidSales, products);
    final brandPerformance = _computeBrandPerformance(
      products,
      topSellingProducts,
      variantsMap: variantsMap,
    );

    // 7. Category-wise Stock
    final categoryStock = _computeCategoryStock(
      products,
      managedCategories,
      variantsMap: variantsMap,
    );

    // 8. Outstanding Balances
    final receivableCustomers = List<Customer>.from(udhaarCustomers)
      ..sort((a, b) => b.outstandingBalance.compareTo(a.outstandingBalance));
    final payableSuppliers = suppliers.where((s) => s.balance > 0).toList()
      ..sort((a, b) => b.balance.compareTo(a.balance));

    // 9. Notifications
    final notifications = _buildNotifications(
      outOfStockProducts: outOfStockProducts,
      lowStockOnlyProducts: lowStockOnlyProducts,
      totalReceivables: totalReceivables,
      receivableCount: receivableCustomers.length,
      totalPayables: totalPayables,
      payableCount: payableSuppliers.length,
    );

    return DashboardViewData(
      preset: preset,
      activeRange: activeRange,
      rangeDescription: _describeRange(preset, activeRange),
      todaySales: todaySales,
      todaySalesProfit: todaySalesProfit,
      todaySalesCount: todaySalesCount,
      periodSales: periodSales,
      periodSalesProfit: periodSalesProfit,
      periodSalesCount: periodValidSales.length,
      salesTrendPercent: salesTrend,
      periodNetPurchases: periodNetPurchases,
      periodGrossPurchases: periodGrossPurchases,
      periodPurchaseReturns: periodPurchaseReturns,
      periodPurchasesCount: periodPurchasesList.length,
      purchasesTrendPercent: purchasesTrend,
      totalProducts: products.length,
      inStockCount: inStockCount,
      lowStockCount: lowStockOnlyProducts.length,
      outOfStockCount: outOfStockProducts.length,
      totalStockUnits: totalStockUnits,
      inventoryCostValue: inventoryCostValue,
      inventoryRetailValue: inventoryRetailValue,
      inventoryEstimatedMargin: inventoryEstimatedMargin,
      chartBuckets: chartBuckets,
      outOfStockProducts: outOfStockProducts,
      lowStockOnlyProducts: lowStockOnlyProducts,
      allAlertProducts: allAlertProducts,
      recentTransactions: recentTransactions,
      topSellingProducts: topSellingProducts,
      brandPerformance: brandPerformance,
      categoryStock: categoryStock,
      totalReceivables: totalReceivables,
      totalPayables: totalPayables,
      receivableCustomers: receivableCustomers,
      payableSuppliers: payableSuppliers,
      notifications: notifications,
    );
  }

  static List<CategoryStockStat> _computeCategoryStock(
    List<Product> products,
    List<AccessoryCategory> managedCategories, {
    Map<int, List<SellableProductVariant>> variantsMap = const {},
  }) {
    final Map<String, String> groupByLowerName = {
      for (final c in managedCategories) c.name.trim().toLowerCase(): c.groupType,
    };

    final Map<String, _MutableCategoryAgg> aggMap = {};
    for (final p in products) {
      final rawCat = (p.category?.trim().isNotEmpty ?? false)
          ? p.category!.trim()
          : 'Uncategorized';
      final lower = rawCat.toLowerCase();
      final String groupType;
      if (rawCat == 'Uncategorized') {
        if (p.deviceType == 'mobile') {
          groupType = 'mobile';
        } else if (p.deviceType == 'laptop') {
          groupType = 'laptop';
        } else {
          groupType = 'other';
        }
      } else {
        groupType = groupByLowerName[lower] ??
            (lower.contains('laptop') ||
                    lower.contains('keyboard') ||
                    lower.contains('ram') ||
                    lower.contains('ssd') ||
                    lower.contains('hub')
                ? 'laptop'
                : (p.deviceType == 'laptop' ? 'laptop' : 'mobile'));
      }

      final agg = aggMap.putIfAbsent(
        rawCat,
        () => _MutableCategoryAgg(rawCat, groupType),
      );
      agg.productCount++;
      final pVariants = p.id != null
          ? (variantsMap[p.id!] ?? const <SellableProductVariant>[])
          : const <SellableProductVariant>[];
      final rawEffQty = StockUtils.effectiveStock(p, pVariants);
      final qty = rawEffQty > 0 ? rawEffQty : 0;
      agg.totalUnits += qty;
      agg.costValue += CostingUtils.calculateProductInventoryCostValue(
        product: p,
        variants: pVariants,
      );
      if (StockUtils.isOutOfStock(rawEffQty) ||
          StockUtils.isLowStock(rawEffQty, p.minStockLevel)) {
        agg.lowStockCount++;
      }
    }

    final list = aggMap.values
        .map(
          (a) => CategoryStockStat(
            categoryName: a.categoryName,
            groupType: a.groupType,
            productCount: a.productCount,
            totalUnits: a.totalUnits,
            lowStockCount: a.lowStockCount,
            costValue: a.costValue,
          ),
        )
        .toList();

    list.sort((a, b) {
      final valCmp = b.costValue.compareTo(a.costValue);
      if (valCmp != 0) return valCmp;
      return b.totalUnits.compareTo(a.totalUnits);
    });
    return list;
  }

  static List<BrandPerformanceStat> _computeBrandPerformance(
    List<Product> products,
    List<TopSellingProductStat> topProducts, {
    Map<int, List<SellableProductVariant>> variantsMap = const {},
  }) {
    final Map<int, String> brandByProductId = {};
    final Map<String, String> brandByProductName = {};
    final Map<String, _MutableBrandAgg> map = {};

    for (final p in products) {
      final rawBrand = p.brand?.trim() ?? '';
      if (rawBrand.isEmpty) continue;
      if (p.id != null) brandByProductId[p.id!] = rawBrand;
      brandByProductName[p.name.trim().toLowerCase()] = rawBrand;

      final agg = map.putIfAbsent(rawBrand, () => _MutableBrandAgg(rawBrand));
      agg.productCount++;
      final pVariants = p.id != null
          ? (variantsMap[p.id!] ?? const <SellableProductVariant>[])
          : const <SellableProductVariant>[];
      final rawEffQty = StockUtils.effectiveStock(p, pVariants);
      final qty = rawEffQty > 0 ? rawEffQty : 0;
      agg.totalStockUnits += qty;
      agg.stockValue += CostingUtils.calculateProductInventoryCostValue(
        product: p,
        variants: pVariants,
      );
    }

    for (final stat in topProducts) {
      String? brand;
      if (stat.productId != null) {
        brand = brandByProductId[stat.productId!];
      }
      brand ??= brandByProductName[stat.productName.trim().toLowerCase()];
      if (brand == null || brand.isEmpty) continue;

      final agg = map.putIfAbsent(brand, () => _MutableBrandAgg(brand!));
      agg.unitsSold += stat.unitsSold;
      agg.revenue += stat.revenue;
      agg.profit += stat.profit;
    }

    final result = map.values
        .map(
          (a) => BrandPerformanceStat(
            brand: a.brand,
            productCount: a.productCount,
            totalStockUnits: a.totalStockUnits,
            stockValue: a.stockValue,
            unitsSold: a.unitsSold,
            revenue: a.revenue,
            profit: a.profit,
          ),
        )
        .toList();

    result.sort((a, b) {
      final revCmp = b.revenue.compareTo(a.revenue);
      if (revCmp != 0) return revCmp;
      final stockCmp = b.stockValue.compareTo(a.stockValue);
      if (stockCmp != 0) return stockCmp;
      return b.totalStockUnits.compareTo(a.totalStockUnits);
    });
    return result;
  }

  /// Aggregates top-selling accessories with proportional discount allocation
  /// and exact profit reconciliation against `sale.profit`.
  static List<TopSellingProductStat> _computeTopSellingProducts(
    List<Sale> validSales,
    List<Product> products,
  ) {
    final Map<int, String> brandById = {};
    final Map<String, String> brandByName = {};
    for (final p in products) {
      final b = p.brand?.trim() ?? '';
      if (b.isEmpty) continue;
      if (p.id != null) brandById[p.id!] = b;
      brandByName[p.name.trim().toLowerCase()] = b;
    }

    final Map<String, _MutableProductAgg> aggMap = {};

    for (final sale in validSales) {
      final items = sale.cartItems;
      if (items.isNotEmpty) {
        final double cartSubtotal =
            items.fold<double>(0.0, (sum, it) => sum + it.subtotal);
        final double rawItemsProfit =
            items.fold<double>(0.0, (sum, it) => sum + it.profit);
        final double profitAdjustment = sale.profit - rawItemsProfit;

        for (final item in items) {
          final double weight = cartSubtotal > 0
              ? (item.subtotal / cartSubtotal)
              : (1.0 / items.length);
          final double allocatedDiscount = sale.discount * weight;
          final double itemNetRevenue = item.subtotal - allocatedDiscount;
          final double itemReconciledProfit =
              item.profit + (profitAdjustment * weight);

          final String key = item.productId > 0
              ? 'id_${item.productId}'
              : 'name_${item.productName.trim().toLowerCase()}';
          final existing = aggMap.putIfAbsent(
            key,
            () => _MutableProductAgg(
              key: key,
              productId: item.productId > 0 ? item.productId : null,
              productName: item.productName.trim().isNotEmpty
                  ? item.productName.trim()
                  : 'Unnamed Accessory',
            ),
          );
          existing.unitsSold += item.quantity;
          existing.revenue += itemNetRevenue;
          existing.profit += itemReconciledProfit;
        }
      } else {
        final String key = sale.productId > 0
            ? 'id_${sale.productId}'
            : 'name_${sale.productName.trim().toLowerCase()}';
        final existing = aggMap.putIfAbsent(
          key,
          () => _MutableProductAgg(
            key: key,
            productId: sale.productId > 0 ? sale.productId : null,
            productName: sale.productName.trim().isNotEmpty
                ? sale.productName.trim()
                : 'General Accessory',
          ),
        );
        existing.unitsSold += sale.quantity;
        existing.revenue += sale.totalAmount;
        existing.profit += sale.profit;
      }
    }

    final results = aggMap.values.map((a) {
      final brand = (a.productId != null ? brandById[a.productId!] : null) ??
          brandByName[a.productName.trim().toLowerCase()];
      return TopSellingProductStat(
        key: a.key,
        productId: a.productId,
        productName: a.productName,
        brand: brand,
        unitsSold: a.unitsSold,
        revenue: a.revenue,
        profit: a.profit,
      );
    }).toList();

    results.sort((a, b) => b.revenue.compareTo(a.revenue));
    return results;
  }

  static List<DashboardChartBucket> _buildChartBuckets({
    required DashboardDatePreset preset,
    required DateTimeRange? activeRange,
    required List<Sale> validSales,
    required List<Purchase> periodPurchases,
    required List<PurchaseReturn> periodPurchaseReturns,
    required DateTime now,
  }) {
    if (preset == DashboardDatePreset.today) {
      final dayStart = _startOfDay(now);
      const labels = ['12a–4a', '4a–8a', '8a–12p', '12p–4p', '4p–8p', '8p–12a'];
      final buckets = <DashboardChartBucket>[];
      for (int i = 0; i < 6; i++) {
        final bStart = dayStart.add(Duration(hours: i * 4));
        final bEnd = dayStart
            .add(Duration(hours: (i + 1) * 4))
            .subtract(const Duration(milliseconds: 1));
        buckets.add(
          _bucketForWindow(
            label: labels[i],
            tooltipTitle:
                '${DashboardFormatters.dayMonth(dayStart)} (${labels[i]})',
            start: bStart,
            end: bEnd,
            sales: validSales,
            purchases: periodPurchases,
            returns: periodPurchaseReturns,
          ),
        );
      }
      return buckets;
    }

    if (preset == DashboardDatePreset.allTime || activeRange == null) {
      DateTime? earliest;
      for (final s in validSales) {
        if (earliest == null || s.saleDate.isBefore(earliest)) {
          earliest = s.saleDate;
        }
      }
      for (final p in periodPurchases) {
        if (earliest == null || p.purchaseDate.isBefore(earliest)) {
          earliest = p.purchaseDate;
        }
      }
      final DateTime endMonth = DateTime(now.year, now.month, 1);
      DateTime startMonth = earliest != null
          ? DateTime(earliest.year, earliest.month, 1)
          : DateTime(now.year, now.month - 5, 1);

      final int monthDiff = (endMonth.year - startMonth.year) * 12 +
          (endMonth.month - startMonth.month);
      if (monthDiff > 11) {
        startMonth = DateTime(endMonth.year, endMonth.month - 11, 1);
      } else if (monthDiff < 5) {
        startMonth = DateTime(endMonth.year, endMonth.month - 5, 1);
      }

      final buckets = <DashboardChartBucket>[];
      DateTime cursor = startMonth;
      while (!cursor.isAfter(endMonth)) {
        final mStart = DateTime(cursor.year, cursor.month, 1);
        final mEnd = _endOfDay(DateTime(cursor.year, cursor.month + 1, 0));
        buckets.add(
          _bucketForWindow(
            label: DashboardFormatters.monthYear(mStart),
            tooltipTitle: DateFormat('MMMM yyyy').format(mStart),
            start: mStart,
            end: mEnd,
            sales: validSales,
            purchases: periodPurchases,
            returns: periodPurchaseReturns,
          ),
        );
        cursor = DateTime(cursor.year, cursor.month + 1, 1);
      }
      return buckets;
    }

    final totalDays = activeRange.end.difference(activeRange.start).inDays + 1;

    if (totalDays <= 10) {
      final buckets = <DashboardChartBucket>[];
      for (int i = 0; i < totalDays; i++) {
        final day = _startOfDay(activeRange.start.add(Duration(days: i)));
        final label = totalDays <= 7
            ? DateFormat('E').format(day)
            : DashboardFormatters.dayMonth(day);
        buckets.add(
          _bucketForWindow(
            label: label,
            tooltipTitle: DashboardFormatters.shortDate(day),
            start: day,
            end: _endOfDay(day),
            sales: validSales,
            purchases: periodPurchases,
            returns: periodPurchaseReturns,
          ),
        );
      }
      return buckets;
    }

    if (totalDays <= 90) {
      final int stepDays = totalDays <= 31 ? 3 : (totalDays <= 60 ? 6 : 9);
      final buckets = <DashboardChartBucket>[];
      DateTime cursor = _startOfDay(activeRange.start);
      while (!cursor.isAfter(activeRange.end)) {
        DateTime bucketEndDay = cursor.add(Duration(days: stepDays - 1));
        if (bucketEndDay.isAfter(activeRange.end)) {
          bucketEndDay = _startOfDay(activeRange.end);
        }
        final label = DashboardFormatters.dayMonth(cursor);
        final tooltip = cursor.isAtSameMomentAs(bucketEndDay)
            ? DashboardFormatters.shortDate(cursor)
            : '${DashboardFormatters.dayMonth(cursor)} – ${DashboardFormatters.dayMonth(bucketEndDay)}';
        buckets.add(
          _bucketForWindow(
            label: label,
            tooltipTitle: tooltip,
            start: cursor,
            end: _endOfDay(bucketEndDay),
            sales: validSales,
            purchases: periodPurchases,
            returns: periodPurchaseReturns,
          ),
        );
        cursor = bucketEndDay.add(const Duration(days: 1));
      }
      return buckets;
    }

    final buckets = <DashboardChartBucket>[];
    DateTime cursor =
        DateTime(activeRange.start.year, activeRange.start.month, 1);
    final endMonth = DateTime(activeRange.end.year, activeRange.end.month, 1);
    while (!cursor.isAfter(endMonth)) {
      final mStart =
          cursor.isBefore(activeRange.start) ? activeRange.start : cursor;
      final naturalEnd = _endOfDay(DateTime(cursor.year, cursor.month + 1, 0));
      final mEnd =
          naturalEnd.isAfter(activeRange.end) ? activeRange.end : naturalEnd;
      buckets.add(
        _bucketForWindow(
          label: DashboardFormatters.monthYear(cursor),
          tooltipTitle: DateFormat('MMMM yyyy').format(cursor),
          start: mStart,
          end: mEnd,
          sales: validSales,
          purchases: periodPurchases,
          returns: periodPurchaseReturns,
        ),
      );
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
    return buckets;
  }

  static DashboardChartBucket _bucketForWindow({
    required String label,
    required String tooltipTitle,
    required DateTime start,
    required DateTime end,
    required List<Sale> sales,
    required List<Purchase> purchases,
    required List<PurchaseReturn> returns,
  }) {
    double salesTotal = 0.0;
    int salesCount = 0;
    for (final s in sales) {
      if (!s.saleDate.isBefore(start) && !s.saleDate.isAfter(end)) {
        salesTotal += s.totalAmount;
        salesCount++;
      }
    }

    double grossPurchases = 0.0;
    int purchasesCount = 0;
    for (final p in purchases) {
      if (!p.purchaseDate.isBefore(start) && !p.purchaseDate.isAfter(end)) {
        grossPurchases += p.totalAmount;
        purchasesCount++;
      }
    }

    double returnsTotal = 0.0;
    for (final r in returns) {
      if (!r.returnDate.isBefore(start) && !r.returnDate.isAfter(end)) {
        returnsTotal += r.totalAmount;
      }
    }

    return DashboardChartBucket(
      label: label,
      tooltipTitle: tooltipTitle,
      salesTotal: salesTotal,
      netPurchasesTotal: grossPurchases - returnsTotal,
      grossPurchasesTotal: grossPurchases,
      purchaseReturnsTotal: returnsTotal,
      salesCount: salesCount,
      purchasesCount: purchasesCount,
    );
  }

  static List<DashboardNotificationItem> _buildNotifications({
    required List<Product> outOfStockProducts,
    required List<Product> lowStockOnlyProducts,
    required double totalReceivables,
    required int receivableCount,
    required double totalPayables,
    required int payableCount,
  }) {
    final items = <DashboardNotificationItem>[];

    for (final p in outOfStockProducts.take(4)) {
      items.add(
        DashboardNotificationItem(
          title: '${p.name} is out of stock',
          subtitle: '0 ${p.unit} remaining (Min level: ${p.minStockLevel})',
          actionLabel: 'Restock',
          severity: DashboardAlertSeverity.critical,
          route: '/low_stocks',
          productToRestock: p,
        ),
      );
    }
    if (outOfStockProducts.length > 4) {
      items.add(
        DashboardNotificationItem(
          title: '${outOfStockProducts.length - 4} more out-of-stock items',
          subtitle: 'Review all zero-stock accessories immediately',
          actionLabel: 'View Alerts',
          severity: DashboardAlertSeverity.critical,
          route: '/low_stocks',
        ),
      );
    }

    for (final p in lowStockOnlyProducts.take(3)) {
      items.add(
        DashboardNotificationItem(
          title: 'Low stock: ${p.name}',
          subtitle:
              '${p.currentQuantity} / ${p.minStockLevel} ${p.unit} remaining',
          actionLabel: 'Restock',
          severity: DashboardAlertSeverity.warning,
          route: '/low_stocks',
          productToRestock: p,
        ),
      );
    }

    if (totalReceivables > 0) {
      items.add(
        DashboardNotificationItem(
          title: 'Pending Customer Receivables',
          subtitle:
              '${DashboardFormatters.currency(totalReceivables)} across $receivableCount customer(s)',
          actionLabel: 'Open Khata',
          severity: DashboardAlertSeverity.info,
          route: '/customers',
        ),
      );
    }

    if (totalPayables > 0) {
      items.add(
        DashboardNotificationItem(
          title: 'Supplier Payables Due',
          subtitle:
              '${DashboardFormatters.currency(totalPayables)} owed to $payableCount supplier(s)',
          actionLabel: 'Purchases',
          severity: DashboardAlertSeverity.warning,
          route: '/purchases',
        ),
      );
    }

    return items;
  }

  /// Lightweight in-memory search strictly over already-loaded real records.
  static List<GlobalSearchResult> searchLoadedData({
    required String query,
    required List<Product> products,
    required Map<int, List<DeviceModel>> compatibilityMap,
    required List<Customer> customers,
    required List<Supplier> suppliers,
    required List<Sale> sales,
    required List<Purchase> purchases,
    int maxResults = 12,
  }) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];

    final results = <GlobalSearchResult>[];

    int prodCount = 0;
    for (final p in products) {
      if (prodCount >= 4) break;
      final compatModels =
          p.id != null ? (compatibilityMap[p.id!] ?? const <DeviceModel>[]) : const <DeviceModel>[];
      final matchesCompat = compatModels.any(
        (m) =>
            m.name.toLowerCase().contains(q) ||
            m.brandName.toLowerCase().contains(q),
      );
      final matches = p.name.toLowerCase().contains(q) ||
          (p.sku?.toLowerCase().contains(q) ?? false) ||
          (p.barcode?.toLowerCase().contains(q) ?? false) ||
          (p.category?.toLowerCase().contains(q) ?? false) ||
          (p.brand?.toLowerCase().contains(q) ?? false) ||
          matchesCompat;
      if (matches) {
        results.add(
          GlobalSearchResult(
            category: GlobalSearchCategory.product,
            title: p.name,
            subtitle:
                'Stock: ${p.currentQuantity} ${p.unit}${p.sku != null && p.sku!.isNotEmpty ? ' • SKU: ${p.sku}' : ''}',
            trailing: DashboardFormatters.currency(p.sellingPrice),
            product: p,
          ),
        );
        prodCount++;
      }
    }

    int custCount = 0;
    for (final c in customers) {
      if (custCount >= 3) break;
      final matches = c.name.toLowerCase().contains(q) ||
          (c.phone?.toLowerCase().contains(q) ?? false);
      if (matches) {
        results.add(
          GlobalSearchResult(
            category: GlobalSearchCategory.customer,
            title: c.name,
            subtitle: c.phone?.isNotEmpty == true ? c.phone! : 'Customer account',
            trailing: c.outstandingBalance > 0
                ? 'Due ${DashboardFormatters.currency(c.outstandingBalance)}'
                : 'Cleared',
            customer: c,
          ),
        );
        custCount++;
      }
    }

    int supCount = 0;
    for (final s in suppliers) {
      if (supCount >= 2) break;
      final matches = s.name.toLowerCase().contains(q) ||
          (s.company?.toLowerCase().contains(q) ?? false) ||
          (s.phone?.toLowerCase().contains(q) ?? false);
      if (matches) {
        results.add(
          GlobalSearchResult(
            category: GlobalSearchCategory.supplier,
            title: s.name,
            subtitle: s.company?.isNotEmpty == true ? s.company! : 'Supplier',
            trailing: s.balance > 0
                ? 'Payable ${DashboardFormatters.currency(s.balance)}'
                : 'Settled',
            supplier: s,
          ),
        );
        supCount++;
      }
    }

    int saleCount = 0;
    for (final s in sales) {
      if (saleCount >= 3) break;
      final inv = s.invoiceNo ?? (s.id != null ? 'INV-${s.id}' : '');
      final matches = inv.toLowerCase().contains(q) ||
          s.productName.toLowerCase().contains(q) ||
          (s.customerName?.toLowerCase().contains(q) ?? false);
      if (matches) {
        results.add(
          GlobalSearchResult(
            category: GlobalSearchCategory.sale,
            title: '$inv • ${s.productName}',
            subtitle:
                '${s.customerName ?? 'Walk-in'} • ${DashboardFormatters.dateTime(s.saleDate)}',
            trailing: DashboardFormatters.currency(s.totalAmount),
            sale: s,
          ),
        );
        saleCount++;
      }
    }

    for (final p in purchases) {
      if (results.length >= maxResults) break;
      final matches = p.invoiceNo.toLowerCase().contains(q) ||
          p.supplierName.toLowerCase().contains(q);
      if (matches) {
        results.add(
          GlobalSearchResult(
            category: GlobalSearchCategory.purchase,
            title:
                '${p.invoiceNo.isNotEmpty ? p.invoiceNo : 'PO-${p.id ?? ''}'} • ${p.supplierName}',
            subtitle:
                '${p.items.length} item(s) • ${DashboardFormatters.dateTime(p.purchaseDate)}',
            trailing: DashboardFormatters.currency(p.totalAmount),
            purchase: p,
          ),
        );
      }
    }

    return results.take(maxResults).toList();
  }
}

class _MutableProductAgg {
  final String key;
  final int? productId;
  final String productName;
  int unitsSold = 0;
  double revenue = 0.0;
  double profit = 0.0;

  _MutableProductAgg({
    required this.key,
    this.productId,
    required this.productName,
  });
}

class _MutableBrandAgg {
  final String brand;
  int productCount = 0;
  int totalStockUnits = 0;
  double stockValue = 0.0;
  int unitsSold = 0;
  double revenue = 0.0;
  double profit = 0.0;

  _MutableBrandAgg(this.brand);
}

class _MutableCategoryAgg {
  final String categoryName;
  final String groupType;
  int productCount = 0;
  int totalUnits = 0;
  int lowStockCount = 0;
  double costValue = 0.0;

  _MutableCategoryAgg(this.categoryName, this.groupType);
}
