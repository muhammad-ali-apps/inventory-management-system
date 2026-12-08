import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:path_provider/path_provider.dart';
import '../core/theme/app_theme.dart';
import '../database/database_helper.dart';
import '../database/investment_repository.dart';
import '../database/product_repository.dart';
import '../database/purchase_repository.dart';
import '../database/sale_repository.dart';
import '../models/dashboard_models.dart';
import '../models/investment_model.dart';
import '../models/purchase_model.dart';
import '../models/sale_model.dart';
import '../models/sale_return_model.dart';
import '../services/invoice_service.dart';
import '../services/report_pdf_service.dart';
import '../utils/accounting_display_utils.dart';
import '../utils/constants.dart';
import '../utils/sales_accounting_utils.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/custom_date_range_dialog.dart';
import '../widgets/responsive_scaffold.dart';

class _TrendBucket {
  final String label;
  final String tooltipTitle;
  final double? salesAmount;
  final double verifiedBasisSalesAmount;
  final bool isComplete;
  final int incompleteCount;
  final int ordersCount;

  const _TrendBucket({
    required this.label,
    required this.tooltipTitle,
    required this.salesAmount,
    required this.verifiedBasisSalesAmount,
    required this.isComplete,
    required this.incompleteCount,
    required this.ordersCount,
  });

  double get plotSalesAmount => salesAmount ?? verifiedBasisSalesAmount;
}

class _TopProductRow {
  final String productName;
  final int? unitsSold;
  final int verifiedBasisUnitsSold;
  final double? revenue;
  final double verifiedBasisRevenue;
  final bool isQuantityComplete;
  final bool isRevenueComplete;

  const _TopProductRow({
    required this.productName,
    required this.unitsSold,
    required this.verifiedBasisUnitsSold,
    required this.revenue,
    required this.verifiedBasisRevenue,
    required this.isQuantityComplete,
    required this.isRevenueComplete,
  });
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  /// Builds a [ReportPdfData] snapshot using a pre-computed [activeRange] and
  /// [periodLabel] so PDF sections stay strictly aligned with on-screen
  /// analytics even if midnight passes between computation and export.
  static ReportPdfData buildPdfDataFromSnapshot({
    required DateTimeRange? activeRange,
    required String periodLabel,
    required DateTime generatedAt,
    required PeriodSalesAccountingResult salesAccounting,
    required double inventoryCostValue,
    required double inventoryRetailValue,
    required int totalProductsCount,
    required int lowStockCount,
    required List<ReportChartPoint> trendPoints,
    required List<ReportTopProduct> topProducts,
    required List<Sale> allPeriodSales,
    required List<SaleReturn> allSaleReturns,
    required List<Purchase> allPurchases,
    required List<PurchaseReturn> allPurchaseReturns,
    required List<Investment> allInvestments,
    required List<ReportCustomerPayment> periodCustomerPayments,
  }) {
    bool inRange(DateTime date) {
      if (activeRange == null) return true;
      return !date.isBefore(activeRange.start) &&
          !date.isAfter(activeRange.end);
    }

    final periodPurchases = allPurchases
        .where((p) => inRange(p.purchaseDate))
        .toList();
    final periodPurchaseReturns = allPurchaseReturns
        .where((r) => inRange(r.returnDate))
        .toList();
    final periodSaleReturns = allSaleReturns
        .where((r) => inRange(r.returnDate))
        .toList();
    final periodInvestments = allInvestments
        .where(
          (inv) =>
              (inv.type == 'expense' || inv.type == 'other') &&
              inRange(inv.date),
        )
        .toList();

    return ReportPdfData(
      periodLabel: periodLabel,
      generatedAt: generatedAt,
      salesAccounting: salesAccounting,
      inventoryCostValue: inventoryCostValue,
      inventoryRetailValue: inventoryRetailValue,
      totalProductsCount: totalProductsCount,
      lowStockCount: lowStockCount,
      trendPoints: trendPoints,
      topProducts: topProducts,
      allPeriodSales: allPeriodSales,
      periodSaleReturns: periodSaleReturns,
      periodPurchases: periodPurchases,
      periodPurchaseReturns: periodPurchaseReturns,
      periodInvestments: periodInvestments,
      periodCustomerPayments: periodCustomerPayments,
    );
  }

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen>
    with AppShellTabRefreshMixin<ReportsScreen> {
  @override
  String get shellTabRoute => '/reports';

  @override
  void onShellTabRefreshed() => _loadReports(showFullLoader: false);

  static final DateFormat _dateFmt = DateFormat('dd MMM yyyy');
  static final DateFormat _timeFmt = DateFormat('hh:mm a');
  static final DateFormat _shortDayFmt = DateFormat('dd MMM');
  static final DateFormat _monthYearFmt = DateFormat('MMM yyyy');

  final ProductRepository _productRepo = ProductRepository();
  final InvestmentRepository _investmentRepo = InvestmentRepository();
  final PurchaseRepository _purchaseRepo = PurchaseRepository();
  final SaleRepository _saleRepo = SaleRepository();
  final InvoiceService _invoiceService = InvoiceService();
  final ReportPdfService _reportPdfService = ReportPdfService();
  final TextEditingController _searchController = TextEditingController();

  // Reporting period: 'daily', 'weekly', 'monthly', 'all', 'custom'
  String _timeRange = 'monthly';
  DateTimeRange? _customDateRange;
  bool _hasComputedAnalytics = false;
  DateTimeRange? _computedActiveRange;
  String _computedPeriodLabel = '';

  // Cached source data from SQLite
  List<Sale> _allSales = [];
  List<SaleReturn> _allSaleReturns = [];
  List<Investment> _allInvestments = [];

  // Period-filtered datasets & canonical accounting results
  PeriodSalesAccountingResult _periodAccounting =
      SalesAccountingUtils.computePeriodAccounting(
        sales: const [],
        saleReturns: const [],
      );
  List<Sale> _allPeriodSales = [];
  List<SaleAccountingResult> _activeSaleResults = [];
  List<SaleAccountingResult> _tableSaleResults = [];
  List<_TrendBucket> _trendBuckets = [];
  List<_TopProductRow> _topProducts = [];

  // Current inventory snapshot (independent of reporting period)
  double _inventoryCostValue = 0.0;
  double _inventoryRetailValue = 0.0;
  int _totalProductsCount = 0;
  int _lowStockCount = 0;

  // Table search, filter & expansion
  String _searchQuery = '';
  String _paymentFilter = 'All Payments'; // All Payments, Paid, Partial, Unpaid
  bool _showAllTransactions = false;

  // Chart hover & PDF action state
  int? _hoveredBucketIndex;
  bool _isOpeningPdf = false;
  bool _isDownloadingPdf = false;

  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadReports(showFullLoader: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Date Range & Accounting Computations (Preserved Unchanged)
  // ---------------------------------------------------------------------------

  DateTime _startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime _endOfDay(DateTime d) =>
      DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

  DateTimeRange? _resolveActiveDateRange(DateTime now) {
    final todayStart = _startOfDay(now);
    final todayEnd = _endOfDay(now);
    switch (_timeRange) {
      case 'daily':
        return DateTimeRange(start: todayStart, end: todayEnd);
      case 'weekly':
        return DateTimeRange(
          start: todayStart.subtract(const Duration(days: 6)),
          end: todayEnd,
        );
      case 'monthly':
        return DateTimeRange(
          start: DateTime(now.year, now.month, 1),
          end: todayEnd,
        );
      case 'custom':
        if (_customDateRange != null) {
          return DateTimeRange(
            start: _startOfDay(_customDateRange!.start),
            end: _endOfDay(_customDateRange!.end),
          );
        }
        return DateTimeRange(
          start: DateTime(now.year, now.month, 1),
          end: todayEnd,
        );
      case 'all':
      default:
        return null;
    }
  }

  bool _isInRange(DateTime date, DateTimeRange? range) {
    if (range == null) return true;
    return !date.isBefore(range.start) && !date.isAfter(range.end);
  }

  String _formatPeriodLabel(DateTime now) {
    switch (_timeRange) {
      case 'daily':
        return 'Today (${_dateFmt.format(now)})';
      case 'weekly':
        final start = _startOfDay(now).subtract(const Duration(days: 6));
        return 'Last 7 Days (${_shortDayFmt.format(start)} – ${_dateFmt.format(now)})';
      case 'monthly':
        return 'This Month (${_monthYearFmt.format(now)})';
      case 'custom':
        if (_customDateRange != null) {
          return '${_dateFmt.format(_customDateRange!.start)} – ${_dateFmt.format(_customDateRange!.end)}';
        }
        return 'Custom Date Range';
      case 'all':
      default:
        return 'All Time';
    }
  }

  String get _activePeriodLabel => _computedPeriodLabel.isNotEmpty
      ? _computedPeriodLabel
      : _formatPeriodLabel(DateTime.now());

  String get _customRangeButtonLabel {
    if (_timeRange == 'custom' && _customDateRange != null) {
      final start = _shortDayFmt.format(_customDateRange!.start);
      final end = _shortDayFmt.format(_customDateRange!.end);
      return start == end ? start : '$start – $end';
    }
    return 'Custom Date Range';
  }

  String _paymentStatusLabel(SaleAccountingResult acc) {
    return AccountingDisplayUtils.formatPaymentStatus(
      acc.effectivePaymentStatus,
      useShortPartial: true,
    );
  }

  Future<void> _loadReports({bool showFullLoader = false}) async {
    if (showFullLoader) {
      setState(() => _isLoading = true);
    }

    try {
      final results = await Future.wait<dynamic>([
        _saleRepo.getAllSales(),
        _saleRepo.getAllSaleReturns(),
        _investmentRepo.getAllInvestments(),
        _productRepo.getTotalStockValue(),
        _productRepo.getTotalRetailValue(),
        _productRepo.getAllProducts(),
        _productRepo.getLowStockProducts(),
      ]);

      if (!mounted) return;
      final sales = results[0] as List<Sale>;
      final saleReturns = results[1] as List<SaleReturn>;
      final investments = results[2] as List<Investment>;
      final inventoryCost = results[3] as double;
      final inventoryRetail = results[4] as double;
      final products = results[5] as List;
      final lowStock = results[6] as List;

      _allSales = sales;
      _allSaleReturns = saleReturns;
      _allInvestments = investments;
      _inventoryCostValue = inventoryCost;
      _inventoryRetailValue = inventoryRetail;
      _totalProductsCount = products.length;
      _lowStockCount = lowStock.length;

      _recomputeAnalytics();
    } catch (e) {
      debugPrint('Error loading reports: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _recomputeAnalytics() {
    final now = DateTime.now();
    final activeRange = _resolveActiveDateRange(now);
    final periodLabel = _formatPeriodLabel(now);

    // Canonical Schema v9 period accounting (Policy 1A sale-date netting,
    // Policy 2A strict independent completeness, Policy 3A pre-tax revenue &
    // gross/net profit excluding tax).
    final periodAccounting = SalesAccountingUtils.computePeriodAccounting(
      sales: _allSales,
      saleReturns: _allSaleReturns,
      investments: _allInvestments,
      startDate: activeRange?.start,
      endDate: activeRange?.end,
    );

    final allPeriodSales = _allSales
        .where((s) => _isInRange(s.saleDate, activeRange))
        .toList(growable: false);

    final activeSaleResults = periodAccounting.saleResults
        .where((r) => !r.isFullyReturned)
        .toList(growable: false);

    // Variant-aware top-selling products via canonical engine (Decision #3)
    final itemNetStats = SalesAccountingUtils.computeItemNetStats(
      sales: _allSales,
      saleReturns: _allSaleReturns,
      startDate: activeRange?.start,
      endDate: activeRange?.end,
    );

    final topProducts = <_TopProductRow>[];
    for (final stat in itemNetStats) {
      final bool isNetZeroComplete =
          stat.isQuantityComplete &&
          (stat.netQuantity ?? 0) <= 0 &&
          stat.isRevenueComplete &&
          (stat.netPreTaxRevenue ?? 0.0) <= SalesAccountingUtils.epsilon;
      if (isNetZeroComplete) continue;

      topProducts.add(
        _TopProductRow(
          productName: stat.displayName,
          unitsSold: stat.netQuantity,
          verifiedBasisUnitsSold: stat.verifiedBasisNetQuantity,
          revenue: stat.netPreTaxRevenue,
          verifiedBasisRevenue: stat.verifiedBasisNetPreTaxRevenue,
          isQuantityComplete: stat.isQuantityComplete,
          isRevenueComplete: stat.isRevenueComplete,
        ),
      );
    }
    topProducts.sort(
      (a, b) => (b.revenue ?? b.verifiedBasisRevenue).compareTo(
        a.revenue ?? a.verifiedBasisRevenue,
      ),
    );

    final buckets = _buildTrendBuckets(activeSaleResults, activeRange, now);

    setState(() {
      _hasComputedAnalytics = true;
      _computedActiveRange = activeRange;
      _computedPeriodLabel = periodLabel;
      _periodAccounting = periodAccounting;
      _allPeriodSales = allPeriodSales;
      _activeSaleResults = activeSaleResults;
      _trendBuckets = buckets;
      _topProducts = topProducts.take(5).toList();
      _hoveredBucketIndex = null;
      _showAllTransactions = false;
      _isLoading = false;
    });

    _applyTableFilters();
  }

  _TrendBucket _aggregateBucket({
    required String label,
    required String tooltipTitle,
    required Iterable<SaleAccountingResult> sales,
  }) {
    double verifiedTotal = 0.0;
    bool complete = true;
    int incompleteCount = 0;
    int count = 0;
    for (final r in sales) {
      count++;
      if (r.isRevenueComplete && r.netPreTaxRevenue != null) {
        verifiedTotal += r.netPreTaxRevenue!;
      } else {
        complete = false;
        incompleteCount++;
      }
    }
    return _TrendBucket(
      label: label,
      tooltipTitle: tooltipTitle,
      salesAmount: complete ? verifiedTotal : null,
      verifiedBasisSalesAmount: verifiedTotal,
      isComplete: complete,
      incompleteCount: incompleteCount,
      ordersCount: count,
    );
  }

  List<_TrendBucket> _buildTrendBuckets(
    List<SaleAccountingResult> sales,
    DateTimeRange? range,
    DateTime now,
  ) {
    if (_timeRange == 'daily') {
      const labels = [
        '12a–4a',
        '4a–8a',
        '8a–12p',
        '12p–4p',
        '4p–8p',
        '8p–12a',
      ];
      final grouped = List.generate(6, (_) => <SaleAccountingResult>[]);
      for (final s in sales) {
        final slot = (s.sale.saleDate.hour ~/ 4).clamp(0, 5);
        grouped[slot].add(s);
      }
      return List.generate(
        6,
        (i) => _aggregateBucket(
          label: labels[i],
          tooltipTitle: '${_shortDayFmt.format(now)} (${labels[i]})',
          sales: grouped[i],
        ),
      );
    }

    if (_timeRange == 'all') {
      if (sales.isEmpty) return const [];
      DateTime minDate = sales.first.sale.saleDate;
      DateTime maxDate = sales.first.sale.saleDate;
      for (final s in sales) {
        if (s.sale.saleDate.isBefore(minDate)) minDate = s.sale.saleDate;
        if (s.sale.saleDate.isAfter(maxDate)) maxDate = s.sale.saleDate;
      }

      final startMonth = DateTime(minDate.year, minDate.month, 1);
      final endMonth = DateTime(maxDate.year, maxDate.month, 1);
      final months = <DateTime>[];
      DateTime cursor = startMonth;
      while (!cursor.isAfter(endMonth) && months.length < 24) {
        months.add(cursor);
        cursor = DateTime(cursor.year, cursor.month + 1, 1);
      }

      if (months.length == 1) {
        return _buildDailyBuckets(
          sales,
          DateTime(minDate.year, minDate.month, 1),
          _endOfDay(maxDate),
        );
      }

      final grouped = <String, List<SaleAccountingResult>>{};
      for (final s in sales) {
        final key = '${s.sale.saleDate.year}-${s.sale.saleDate.month}';
        grouped.putIfAbsent(key, () => []).add(s);
      }
      final shortMonthFmt = DateFormat('MMM yy');
      return months.map((m) {
        final key = '${m.year}-${m.month}';
        return _aggregateBucket(
          label: shortMonthFmt.format(m),
          tooltipTitle: _monthYearFmt.format(m),
          sales: grouped[key] ?? const <SaleAccountingResult>[],
        );
      }).toList();
    }

    final effectiveRange =
        range ??
        DateTimeRange(
          start: DateTime(now.year, now.month, 1),
          end: _endOfDay(now),
        );
    final totalDays =
        effectiveRange.end.difference(effectiveRange.start).inDays + 1;

    if (totalDays <= 31) {
      return _buildDailyBuckets(sales, effectiveRange.start, effectiveRange.end);
    }

    if (totalDays <= 120) {
      final buckets = <_TrendBucket>[];
      DateTime cursor = _startOfDay(effectiveRange.start);
      final endDay = _startOfDay(effectiveRange.end);
      while (!cursor.isAfter(endDay)) {
        final weekEnd = cursor.add(const Duration(days: 6));
        final cappedEnd = weekEnd.isAfter(endDay) ? endDay : weekEnd;
        final endMoment = _endOfDay(cappedEnd);
        final inWeek = sales.where(
          (s) =>
              !s.sale.saleDate.isBefore(cursor) &&
              !s.sale.saleDate.isAfter(endMoment),
        );
        buckets.add(
          _aggregateBucket(
            label: _shortDayFmt.format(cursor),
            tooltipTitle:
                '${_shortDayFmt.format(cursor)} – ${_shortDayFmt.format(cappedEnd)}',
            sales: inWeek,
          ),
        );
        cursor = cursor.add(const Duration(days: 7));
      }
      return buckets;
    }

    final months = <DateTime>[];
    DateTime cursor = DateTime(
      effectiveRange.start.year,
      effectiveRange.start.month,
      1,
    );
    final endMonth = DateTime(
      effectiveRange.end.year,
      effectiveRange.end.month,
      1,
    );
    while (!cursor.isAfter(endMonth) && months.length < 24) {
      months.add(cursor);
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
    final grouped = <String, List<SaleAccountingResult>>{};
    for (final s in sales) {
      final key = '${s.sale.saleDate.year}-${s.sale.saleDate.month}';
      grouped.putIfAbsent(key, () => []).add(s);
    }
    final shortMonthFmt = DateFormat('MMM yy');
    return months.map((m) {
      final key = '${m.year}-${m.month}';
      return _aggregateBucket(
        label: shortMonthFmt.format(m),
        tooltipTitle: _monthYearFmt.format(m),
        sales: grouped[key] ?? const <SaleAccountingResult>[],
      );
    }).toList();
  }

  List<_TrendBucket> _buildDailyBuckets(
    List<SaleAccountingResult> sales,
    DateTime start,
    DateTime end,
  ) {
    final startDay = _startOfDay(start);
    final endDay = _startOfDay(end);
    final grouped = <String, List<SaleAccountingResult>>{};

    for (final s in sales) {
      final d = s.sale.saleDate;
      final key = '${d.year}-${d.month}-${d.day}';
      grouped.putIfAbsent(key, () => []).add(s);
    }

    final buckets = <_TrendBucket>[];
    DateTime cursor = startDay;
    while (!cursor.isAfter(endDay)) {
      final key = '${cursor.year}-${cursor.month}-${cursor.day}';
      buckets.add(
        _aggregateBucket(
          label: _shortDayFmt.format(cursor),
          tooltipTitle: _dateFmt.format(cursor),
          sales: grouped[key] ?? const <SaleAccountingResult>[],
        ),
      );
      cursor = cursor.add(const Duration(days: 1));
    }
    return buckets;
  }

  void _applyTableFilters() {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _activeSaleResults.where((acc) {
      final sale = acc.sale;
      if (_paymentFilter != 'All Payments') {
        if (_paymentStatusLabel(acc) != _paymentFilter) return false;
      }
      if (q.isNotEmpty) {
        final inv = InvoiceService.getInvoiceNumber(sale).toLowerCase();
        final customer = (sale.customerName ?? 'walk-in customer')
            .toLowerCase();
        final matchesItems = sale.cartItems.any(
          (i) => i.productName.toLowerCase().contains(q),
        );
        final matches =
            inv.contains(q) ||
            customer.contains(q) ||
            sale.productName.toLowerCase().contains(q) ||
            matchesItems;
        if (!matches) return false;
      }
      return true;
    }).toList();

    setState(() {
      _tableSaleResults = filtered;
    });
  }

  bool get _hasTableFilters =>
      _searchQuery.trim().isNotEmpty || _paymentFilter != 'All Payments';

  void _clearTableFilters() {
    _searchController.clear();
    _searchQuery = '';
    _paymentFilter = 'All Payments';
    _applyTableFilters();
  }

  Future<void> _selectPeriod(String key) async {
    if (key == 'custom') {
      final now = DateTime.now();
      final today = _startOfDay(now);
      final initialRange =
          _customDateRange ??
          DateTimeRange(
            start: today.subtract(const Duration(days: 29)),
            end: today,
          );
      final picked = await CustomDateRangeDialog.show(
        context,
        firstDate: DateTime(2020),
        lastDate: DateTime(now.year + 1, 12, 31),
        initialRange: initialRange,
      );
      if (picked != null && mounted) {
        _customDateRange = picked;
        _timeRange = 'custom';
        _recomputeAnalytics();
      }
      return;
    }

    if (_timeRange == key) return;
    _timeRange = key;
    _recomputeAnalytics();
  }

  // ---------------------------------------------------------------------------
  // PDF Report Generation & Browser View
  // ---------------------------------------------------------------------------

  Future<List<ReportCustomerPayment>> _loadCustomerPaymentsInRange(
    DateTimeRange? activeRange,
  ) async {
    try {
      final db = await DatabaseHelper().database;
      final rows = await db.rawQuery('''
        SELECT
          cp.amount,
          cp.payment_method,
          cp.payment_date,
          cp.notes,
          COALESCE(c.name, 'Customer') AS customer_name
        FROM customer_payments cp
        LEFT JOIN customers c ON c.id = cp.customer_id
        ORDER BY cp.payment_date DESC
      ''');

      final list = <ReportCustomerPayment>[];
      for (final row in rows) {
        final rawDate = row['payment_date']?.toString();
        final parsedDate = rawDate != null ? DateTime.tryParse(rawDate) : null;
        if (parsedDate == null || !_isInRange(parsedDate, activeRange)) {
          continue;
        }
        list.add(
          ReportCustomerPayment(
            customerName: row['customer_name']?.toString() ?? 'Customer',
            amount: (row['amount'] as num?)?.toDouble() ?? 0.0,
            paymentMethod: row['payment_method']?.toString() ?? 'Cash',
            paymentDate: parsedDate,
            notes: row['notes']?.toString(),
          ),
        );
      }
      return list;
    } catch (e) {
      debugPrint('Error loading customer payments for PDF: $e');
      return const [];
    }
  }

  Future<({Uint8List bytes, String fileName})> _generateReportPdfBytes() async {
    final now = DateTime.now();
    final activeRange = _hasComputedAnalytics
        ? _computedActiveRange
        : _resolveActiveDateRange(now);
    final periodLabel = _computedPeriodLabel.isNotEmpty
        ? _computedPeriodLabel
        : _formatPeriodLabel(now);

    final extraResults = await Future.wait<dynamic>([
      _purchaseRepo.getAllPurchases(),
      _purchaseRepo.getAllPurchaseReturns(),
      _loadCustomerPaymentsInRange(activeRange),
    ]);

    final allPurchases = extraResults[0] as List<Purchase>;
    final allPurchaseReturns = extraResults[1] as List<PurchaseReturn>;
    final periodCustomerPayments =
        extraResults[2] as List<ReportCustomerPayment>;

    // Reuse the exact on-screen canonical PeriodSalesAccountingResult, cached
    // active date range / period label, and variant-aware top products to
    // guarantee strict on-screen vs PDF parity even across midnight rollover.
    final reportData = ReportsScreen.buildPdfDataFromSnapshot(
      activeRange: activeRange,
      periodLabel: periodLabel,
      generatedAt: now,
      salesAccounting: _periodAccounting,
      inventoryCostValue: _inventoryCostValue,
      inventoryRetailValue: _inventoryRetailValue,
      totalProductsCount: _totalProductsCount,
      lowStockCount: _lowStockCount,
      trendPoints: _trendBuckets
          .map(
            (b) => ReportChartPoint(
              label: b.label,
              title: b.tooltipTitle,
              amount: b.salesAmount,
              verifiedBasisAmount: b.verifiedBasisSalesAmount,
              isComplete: b.isComplete,
              ordersCount: b.ordersCount,
            ),
          )
          .toList(),
      topProducts: _topProducts
          .map(
            (p) => ReportTopProduct(
              productName: p.productName,
              unitsSold: p.unitsSold,
              verifiedBasisUnitsSold: p.verifiedBasisUnitsSold,
              revenue: p.revenue,
              verifiedBasisRevenue: p.verifiedBasisRevenue,
              isQuantityComplete: p.isQuantityComplete,
              isRevenueComplete: p.isRevenueComplete,
            ),
          )
          .toList(),
      allPeriodSales: _allPeriodSales,
      allSaleReturns: _allSaleReturns,
      allPurchases: allPurchases,
      allPurchaseReturns: allPurchaseReturns,
      allInvestments: _allInvestments,
      periodCustomerPayments: periodCustomerPayments,
    );

    final pdfBytes = await _reportPdfService.generateReportPdf(reportData);
    final fileName =
        'BusinessReport_${_timeRange}_${DateFormat('yyyyMMdd_HHmmss').format(now)}.pdf';
    return (bytes: pdfBytes, fileName: fileName);
  }

  Future<void> _openPdfInBrowser() async {
    if (_isOpeningPdf || _isDownloadingPdf) return;
    setState(() => _isOpeningPdf = true);

    try {
      final generated = await _generateReportPdfBytes();
      final tempDir = await getTemporaryDirectory();
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}${generated.fileName}',
      );
      await file.writeAsBytes(generated.bytes, flush: true);

      await _launchPdfInBrowser(file);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error opening PDF in browser: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isOpeningPdf = false);
      }
    }
  }

  Future<void> _downloadPdf() async {
    if (_isDownloadingPdf || _isOpeningPdf) return;
    setState(() => _isDownloadingPdf = true);

    try {
      final generated = await _generateReportPdfBytes();
      final downloadsDir = await getDownloadsDirectory();

      final Uri? savedUri = await FilePicker.saveFile(
        dialogTitle: 'Download Business Report PDF',
        fileName: generated.fileName,
        bytes: generated.bytes,
        mimeType: 'application/pdf',
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        initialDirectory: downloadsDir?.path,
      );

      if (savedUri == null || !mounted) return;

      // Ensure the file exists on disk if the desktop picker only returns the chosen path.
      File? savedFile;
      if (savedUri.scheme == 'file') {
        savedFile = File.fromUri(savedUri);
        if (!await savedFile.exists() || await savedFile.length() == 0) {
          await savedFile.writeAsBytes(generated.bytes, flush: true);
        }
      }

      if (!mounted) return;
      final savedName = savedUri.pathSegments.isNotEmpty
          ? savedUri.pathSegments.last
          : generated.fileName;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('PDF saved: $savedName'),
          backgroundColor: AppColors.success,
          action: savedFile != null
              ? SnackBarAction(
                  label: 'Open',
                  textColor: Colors.white,
                  onPressed: () => _launchPdfInBrowser(savedFile!),
                )
              : null,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error downloading PDF: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isDownloadingPdf = false);
      }
    }
  }

  Future<void> _launchPdfInBrowser(File file) async {
    final fileUri = Uri.file(file.path).toString();

    if (Platform.isWindows) {
      final browserAlias = await _detectWindowsDefaultBrowser();
      if (browserAlias != null) {
        final res = await Process.run('cmd', [
          '/c',
          'start',
          '',
          browserAlias,
          fileUri,
        ]);
        if (res.exitCode == 0) return;
      }

      // Fallback to Microsoft Edge so the PDF still opens in a browser.
      final edgeRes = await Process.run('cmd', [
        '/c',
        'start',
        '',
        'msedge',
        fileUri,
      ]);
      if (edgeRes.exitCode == 0) return;

      // Final fallback to system default handler.
      await Process.run('rundll32', [
        'url.dll,FileProtocolHandler',
        file.path,
      ]);
      return;
    }

    if (Platform.isMacOS) {
      await Process.run('open', [file.path]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [file.path]);
    }
  }

  Future<String?> _detectWindowsDefaultBrowser() async {
    try {
      final result = await Process.run('reg', [
        'query',
        r'HKCU\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice',
        '/v',
        'ProgId',
      ]);
      if (result.exitCode != 0) return null;
      final out = (result.stdout as String).toLowerCase();
      if (out.contains('chrome')) return 'chrome';
      if (out.contains('msedge')) return 'msedge';
      if (out.contains('firefox')) return 'firefox';
      if (out.contains('brave')) return 'brave';
      if (out.contains('opera')) return 'opera';
      return null;
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Section 1: Page Header
  // ---------------------------------------------------------------------------

  Widget _buildPageHeader(BuildContext context) {
    final bool isWide = MediaQuery.of(context).size.width >= 900;

    return Container(
      height: 68,
      padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 14),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          bottom: BorderSide(color: AppColors.cardBorder, width: 1),
        ),
      ),
      child: Row(
        children: [
          if (!isWide) ...[
            IconButton(
              icon: const Icon(Icons.menu_rounded, color: AppColors.secondary),
              tooltip: 'Open Navigation',
              onPressed: () {
                final shell = AppShellScope.readOf(context);
                if (shell != null) {
                  shell.openDrawer();
                } else {
                  Scaffold.maybeOf(context)?.openDrawer();
                }
              },
            ),
            const SizedBox(width: 4),
          ],
          const Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reports & Business Analytics',
                  style: TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                    letterSpacing: -0.25,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1),
                Text(
                  'Review sales performance, expenses, inventory value and transaction history.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: (_isDownloadingPdf || _isOpeningPdf)
                ? null
                : _downloadPdf,
            icon: const Icon(Icons.download_outlined, size: 16),
            label: Text(_isDownloadingPdf ? 'Saving...' : 'Download PDF'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.secondary,
              side: const BorderSide(color: AppColors.cardBorder),
              backgroundColor: AppColors.surface,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              minimumSize: const Size(0, 36),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: (_isOpeningPdf || _isDownloadingPdf)
                ? null
                : _openPdfInBrowser,
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
            label: Text(_isOpeningPdf ? 'Opening...' : 'PDF View'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              minimumSize: const Size(0, 36),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 2: Compact Reporting Period Selector
  // ---------------------------------------------------------------------------

  Widget _buildReportingPeriodBar() {
    final bool isCustomActive = _timeRange == 'custom';

    final periodLabelBlock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: AppColors.surfaceSubtle,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          ),
          child: const Icon(
            Icons.date_range_outlined,
            size: 16,
            color: AppColors.secondary,
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Reporting Period',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
              ),
            ),
            Text(
              _activePeriodLabel,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    );

    final segmentedPresets = Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildPeriodSegment('daily', 'Today'),
          _buildPeriodSegment('weekly', 'Last 7 Days'),
          _buildPeriodSegment('monthly', 'This Month'),
          _buildPeriodSegment('all', 'All Time'),
        ],
      ),
    );

    final customRangeBtn = InkWell(
      onTap: () => _selectPeriod('custom'),
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: isCustomActive ? AppColors.primaryLight : AppColors.background,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(
            color: isCustomActive ? AppColors.primary : AppColors.cardBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.calendar_today_outlined,
              size: 13.5,
              color: isCustomActive
                  ? AppColors.primaryDark
                  : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              _customRangeButtonLabel,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: isCustomActive ? FontWeight.w700 : FontWeight.w500,
                color: isCustomActive
                    ? AppColors.primaryDark
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: AppTheme.cardDecoration(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 880) {
            return Row(
              children: [
                Expanded(child: periodLabelBlock),
                const SizedBox(width: 12),
                segmentedPresets,
                const SizedBox(width: 8),
                customRangeBtn,
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              periodLabelBlock,
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    segmentedPresets,
                    const SizedBox(width: 8),
                    customRangeBtn,
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPeriodSegment(String key, String label) {
    final bool active = _timeRange == key;
    return InkWell(
      onTap: () => _selectPeriod(key),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 3: Financial Summary (4 Consistent Canonical KPI Cards)
  // ---------------------------------------------------------------------------

  Widget _buildIncompleteAccountingBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 18,
            color: AppColors.warning,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              AccountingDisplayUtils.buildPeriodWarningSummary(
                _periodAccounting,
              ),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFinancialSummarySection() {
    final p = _periodAccounting;
    final bool salesIncomplete =
        !p.isRevenueComplete || p.netPreTaxRevenue == null;
    final bool cogsIncomplete = !p.isCogsComplete || p.netCogs == null;
    final bool expensesIncomplete = p.operatingExpenses == null;
    final bool netProfitIncomplete = !p.isProfitComplete || p.netProfit == null;

    final int incRevCount =
        AccountingDisplayUtils.countIncompleteRevenueSales(p);
    final int incCogsCount = AccountingDisplayUtils.countIncompleteCogsSales(p);
    final int incExpCount =
        AccountingDisplayUtils.countInvalidExpenseRecords(p);
    final int incNetProfitCount =
        AccountingDisplayUtils.countIncompleteNetProfitRecords(p);

    final netMarginPct =
        (!salesIncomplete && !netProfitIncomplete && p.netPreTaxRevenue! > 0)
        ? ((p.netProfit! / p.netPreTaxRevenue!) * 100).toStringAsFixed(1)
        : null;

    final cards = [
      _buildFinancialKpiCard(
        label: 'Net Sales (Pre-Tax)',
        value: salesIncomplete
            ? AccountingDisplayUtils.incompleteLabel
            : DashboardFormatters.currency(p.netPreTaxRevenue!),
        subtitle: salesIncomplete
            ? AccountingDisplayUtils.verifiedBasisCurrencyNote(
                p.verifiedBasisNetPreTaxRevenue,
                incRevCount,
              )
            : (p.periodReturnActivityCount > 0
                  ? 'Pre-tax after returns • ${p.periodReturnActivityCount} return(s) in period'
                  : 'Pre-tax net revenue in period'),
        icon: Icons.payments_outlined,
        iconColor: salesIncomplete ? AppColors.warning : AppColors.primary,
        iconBg: salesIncomplete ? AppColors.warningLight : AppColors.primaryLight,
        valueColor: salesIncomplete ? AppColors.warning : AppColors.secondary,
        showWarningIcon: salesIncomplete,
      ),
      _buildFinancialKpiCard(
        label: 'Net COGS',
        value: cogsIncomplete
            ? AccountingDisplayUtils.incompleteLabel
            : DashboardFormatters.currency(p.netCogs!),
        subtitle: cogsIncomplete
            ? AccountingDisplayUtils.verifiedBasisCurrencyNote(
                p.verifiedBasisNetCogs,
                incCogsCount,
              )
            : 'Direct cost after returned COGS',
        icon: Icons.inventory_2_outlined,
        iconColor: cogsIncomplete ? AppColors.warning : AppColors.navyMuted,
        iconBg: cogsIncomplete
            ? AppColors.warningLight
            : AppColors.surfaceSubtle,
        valueColor: cogsIncomplete ? AppColors.warning : AppColors.secondary,
        showWarningIcon: cogsIncomplete,
      ),
      _buildFinancialKpiCard(
        label: 'Operating Expenses',
        value: expensesIncomplete
            ? AccountingDisplayUtils.incompleteLabel
            : DashboardFormatters.currency(p.operatingExpenses!),
        subtitle: expensesIncomplete
            ? AccountingDisplayUtils.verifiedBasisCurrencyNote(
                p.verifiedBasisOperatingExpenses,
                incExpCount,
              )
            : (p.operatingExpenseCount > 0
                  ? '${p.operatingExpenseCount} recorded expense${p.operatingExpenseCount == 1 ? '' : 's'}'
                  : 'No expenses in period'),
        icon: Icons.receipt_long_outlined,
        iconColor: AppColors.warning,
        iconBg: AppColors.warningLight,
        valueColor: expensesIncomplete
            ? AppColors.warning
            : AppColors.secondary,
        showWarningIcon: expensesIncomplete,
      ),
      _buildFinancialKpiCard(
        label: 'Net Profit',
        value: netProfitIncomplete
            ? AccountingDisplayUtils.incompleteLabel
            : DashboardFormatters.currency(p.netProfit!),
        subtitle: netProfitIncomplete
            ? AccountingDisplayUtils.verifiedBasisCurrencyNote(
                p.verifiedBasisNetProfit,
                incNetProfitCount,
              )
            : (netMarginPct != null
                  ? '$netMarginPct% net margin • Pre-tax minus COGS & expenses'
                  : 'Pre-tax sales minus COGS & expenses'),
        icon: netProfitIncomplete
            ? Icons.warning_amber_rounded
            : (p.netProfit! >= 0
                  ? Icons.trending_up_rounded
                  : Icons.trending_down_rounded),
        iconColor: netProfitIncomplete
            ? AppColors.warning
            : (p.netProfit! >= 0 ? AppColors.success : AppColors.danger),
        iconBg: netProfitIncomplete
            ? AppColors.warningLight
            : (p.netProfit! >= 0
                  ? AppColors.successLight
                  : AppColors.dangerLight),
        valueColor: netProfitIncomplete
            ? AppColors.warning
            : (p.netProfit! >= 0 ? AppColors.success : AppColors.danger),
        showWarningIcon: netProfitIncomplete,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < cards.length; i++) ...[
                  Expanded(child: cards[i]),
                  if (i < cards.length - 1) const SizedBox(width: 12),
                ],
              ],
            ),
          );
        }

        return Column(
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cards[0]),
                  const SizedBox(width: 10),
                  Expanded(child: cards[1]),
                ],
              ),
            ),
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cards[2]),
                  const SizedBox(width: 10),
                  Expanded(child: cards[3]),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFinancialKpiCard({
    required String label,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required Color valueColor,
    bool showWarningIcon = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
      decoration: AppTheme.cardDecoration(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            ),
            child: Icon(icon, color: iconColor, size: 18.5),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    if (showWarningIcon) ...[
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 16,
                        color: AppColors.warning,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        value,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: valueColor,
                          letterSpacing: -0.25,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: showWarningIcon
                        ? AppColors.warning
                        : AppColors.textMuted,
                    fontWeight: showWarningIcon
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 4: Inventory Overview (5 Compact, Evenly Spaced Cards)
  // ---------------------------------------------------------------------------

  Widget _buildInventoryOverviewSection() {
    final potentialMargin = _inventoryRetailValue - _inventoryCostValue;
    final potentialMarginPct = _inventoryRetailValue > 0
        ? '${((potentialMargin / _inventoryRetailValue) * 100).toStringAsFixed(1)}% est. • Not realized profit'
        : 'Estimate • Not realized profit';

    final cards = [
      _buildInventoryCard(
        label: 'Stock Cost Value',
        value: DashboardFormatters.currency(_inventoryCostValue),
        subtitle: 'Valued at buying cost',
        icon: Icons.inventory_outlined,
        iconColor: AppColors.secondary,
        valueColor: AppColors.secondary,
      ),
      _buildInventoryCard(
        label: 'Potential Sales Value',
        value: DashboardFormatters.currency(_inventoryRetailValue),
        subtitle: 'Valued at selling price',
        icon: Icons.sell_outlined,
        iconColor: AppColors.primary,
        valueColor: AppColors.secondary,
      ),
      _buildInventoryCard(
        label: 'Potential Margin',
        value: DashboardFormatters.currency(potentialMargin),
        subtitle: potentialMarginPct,
        icon: Icons.auto_graph_rounded,
        iconColor: AppColors.info,
        valueColor: potentialMargin >= 0 ? AppColors.primaryDark : AppColors.danger,
        badgeLabel: 'Estimate',
      ),
      _buildInventoryCard(
        label: 'Total Products',
        value: '$_totalProductsCount',
        subtitle: 'Items in active catalog',
        icon: Icons.category_outlined,
        iconColor: AppColors.secondary,
        valueColor: AppColors.secondary,
      ),
      _buildInventoryCard(
        label: 'Low Stock Items',
        value: '$_lowStockCount',
        subtitle: _lowStockCount > 0
            ? 'Needs restocking'
            : 'Stock levels healthy',
        icon: Icons.warning_amber_rounded,
        iconColor: _lowStockCount > 0 ? AppColors.warning : AppColors.success,
        valueColor: _lowStockCount > 0 ? AppColors.warning : AppColors.success,
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.warehouse_outlined,
                size: 17,
                color: AppColors.secondary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Inventory Overview', style: AppTheme.cardTitleStyle),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: const Text(
                  'Current Stock Snapshot',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 960) {
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (int i = 0; i < cards.length; i++) ...[
                        Expanded(child: cards[i]),
                        if (i < cards.length - 1) const SizedBox(width: 10),
                      ],
                    ],
                  ),
                );
              }

              if (constraints.maxWidth >= 600) {
                return Column(
                  children: [
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: cards[0]),
                          const SizedBox(width: 10),
                          Expanded(child: cards[1]),
                          const SizedBox(width: 10),
                          Expanded(child: cards[2]),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: cards[3]),
                          const SizedBox(width: 10),
                          Expanded(child: cards[4]),
                        ],
                      ),
                    ),
                  ],
                );
              }

              return Column(
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: cards[0]),
                        const SizedBox(width: 10),
                        Expanded(child: cards[1]),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: cards[2]),
                        const SizedBox(width: 10),
                        Expanded(child: cards[3]),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  cards[4],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildInventoryCard({
    required String label,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color valueColor,
    String? badgeLabel,
  }) {
    final bool isEstimate = badgeLabel != null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: isEstimate
            ? AppColors.infoLight.withValues(alpha: 0.45)
            : AppColors.background,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(
          color: isEstimate
              ? AppColors.info.withValues(alpha: 0.25)
              : AppColors.cardBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: iconColor),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (badgeLabel != null) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5.5,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.infoLight,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: AppColors.info.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    badgeLabel,
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.info,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: valueColor,
              letterSpacing: -0.2,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 10.5,
              color: isEstimate ? AppColors.textSecondary : AppColors.textMuted,
              fontStyle: isEstimate ? FontStyle.italic : FontStyle.normal,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 5: Sales Analytics (Spacious Trend + Performance + Top Products)
  // ---------------------------------------------------------------------------

  Widget _buildSalesAnalyticsSection() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final trendCard = _buildSalesTrendAndPerformanceCard();
        final topProductsCard = _buildTopSellingProductsCard();

        if (constraints.maxWidth >= 980) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 7, child: trendCard),
              const SizedBox(width: 12),
              Expanded(flex: 5, child: topProductsCard),
            ],
          );
        }

        return Column(
          children: [
            trendCard,
            const SizedBox(height: 12),
            topProductsCard,
          ],
        );
      },
    );
  }

  Widget _buildSalesTrendAndPerformanceCard() {
    final p = _periodAccounting;
    final hasSales = _trendBuckets.any(
      (b) => b.plotSalesAmount > 0 || b.ordersCount > 0,
    );
    final hovered =
        (_hoveredBucketIndex != null &&
            _hoveredBucketIndex! >= 0 &&
            _hoveredBucketIndex! < _trendBuckets.length)
        ? _trendBuckets[_hoveredBucketIndex!]
        : null;

    final int activeOrders = p.activeSalesCount;
    final double? avgOrderValue =
        (p.netPreTaxRevenue != null)
        ? (activeOrders > 0 ? p.netPreTaxRevenue! / activeOrders : 0.0)
        : null;
    final double? grossMarginPct =
        (p.netPreTaxRevenue != null && p.grossProfit != null)
        ? (p.netPreTaxRevenue! > 0
              ? (p.grossProfit! / p.netPreTaxRevenue!) * 100
              : 0.0)
        : null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.bar_chart_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sales Trend & Performance',
                      style: AppTheme.cardTitleStyle,
                    ),
                    Text(
                      'Net pre-tax sales distribution for $_activePeriodLabel',
                      style: AppTheme.cardSubtitleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (hovered != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: hovered.isComplete
                        ? AppColors.primaryLight
                        : AppColors.warningLight,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                      color: (hovered.isComplete
                              ? AppColors.primary
                              : AppColors.warning)
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    hovered.salesAmount != null
                        ? '${hovered.tooltipTitle}: ${DashboardFormatters.currency(hovered.salesAmount!)} (${hovered.ordersCount})'
                        : '${hovered.tooltipTitle}: Incomplete (verified: ${DashboardFormatters.currency(hovered.verifiedBasisSalesAmount)}, ${hovered.incompleteCount} inc.)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: hovered.isComplete
                          ? AppColors.secondary
                          : AppColors.warning,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Compact Sales Performance Strip (4 canonical metrics)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: AppTheme.subtlePanelDecoration(),
            child: LayoutBuilder(
              builder: (context, stripConstraints) {
                final stats = [
                  _buildPerformanceMetric('Active Sales', '$activeOrders'),
                  _buildPerformanceMetric(
                    'Net Units Sold',
                    AccountingDisplayUtils.formatCountOrIncomplete(p.netUnits),
                    isWarning: p.netUnits == null,
                  ),
                  _buildPerformanceMetric(
                    'Avg. Order Value',
                    AccountingDisplayUtils.formatCurrencyOrIncomplete(
                      avgOrderValue,
                    ),
                    isWarning: avgOrderValue == null,
                  ),
                  _buildPerformanceMetric(
                    'Gross Margin',
                    grossMarginPct == null
                        ? AccountingDisplayUtils.incompleteLabel
                        : '${grossMarginPct.toStringAsFixed(1)}%',
                    isWarning: grossMarginPct == null,
                  ),
                ];

                if (stripConstraints.maxWidth >= 460) {
                  return Row(
                    children: [
                      for (int i = 0; i < stats.length; i++) ...[
                        Expanded(child: stats[i]),
                        if (i < stats.length - 1)
                          Container(
                            width: 1,
                            height: 28,
                            margin: const EdgeInsets.symmetric(horizontal: 10),
                            color: AppColors.cardBorder,
                          ),
                      ],
                    ],
                  );
                }

                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: stats[0]),
                        const SizedBox(width: 12),
                        Expanded(child: stats[1]),
                      ],
                    ),
                    const Divider(height: 14, color: AppColors.cardBorder),
                    Row(
                      children: [
                        Expanded(child: stats[2]),
                        const SizedBox(width: 12),
                        Expanded(child: stats[3]),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),

          const SizedBox(height: 14),

          if (!hasSales)
            _buildCompactEmptyPanel(
              icon: Icons.show_chart_rounded,
              title: 'No Sales Data in This Period',
              description:
                  'Completed sales during the selected period will appear in this chart.',
              minHeight: 200,
            )
          else
            SizedBox(
              height: 248,
              width: double.infinity,
              child: LayoutBuilder(
                builder: (context, box) {
                  const leftAxis = 54.0;
                  const rightPad = 12.0;
                  final plotWidth = math.max(
                    1.0,
                    box.maxWidth - leftAxis - rightPad,
                  );

                  return MouseRegion(
                    onExit: (_) {
                      if (_hoveredBucketIndex != null) {
                        setState(() => _hoveredBucketIndex = null);
                      }
                    },
                    onHover: (event) {
                      final dx = event.localPosition.dx - leftAxis;
                      if (dx < 0 || dx > plotWidth || _trendBuckets.isEmpty) {
                        if (_hoveredBucketIndex != null) {
                          setState(() => _hoveredBucketIndex = null);
                        }
                        return;
                      }
                      final slotW = plotWidth / _trendBuckets.length;
                      final idx = (dx / slotW).floor().clamp(
                        0,
                        _trendBuckets.length - 1,
                      );
                      if (idx != _hoveredBucketIndex) {
                        setState(() => _hoveredBucketIndex = idx);
                      }
                    },
                    child: CustomPaint(
                      size: Size(box.maxWidth, 248),
                      painter: _SalesTrendChartPainter(
                        buckets: _trendBuckets,
                        hoveredIndex: _hoveredBucketIndex,
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPerformanceMetric(
    String label,
    String value, {
    bool isWarning = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: isWarning ? AppColors.warning : AppColors.secondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildTopSellingProductsCard() {
    final maxProductRev = _topProducts.isNotEmpty
        ? (_topProducts.first.revenue ?? _topProducts.first.verifiedBasisRevenue)
        : 0.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.workspace_premium_outlined,
                size: 18,
                color: AppColors.secondary,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Top-Selling Products',
                      style: AppTheme.cardTitleStyle,
                    ),
                    Text(
                      'Highest sales items in the selected period.',
                      style: AppTheme.cardSubtitleStyle,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (_topProducts.isEmpty)
            _buildCompactEmptyPanel(
              icon: Icons.inventory_2_outlined,
              title: 'No Product Sales Yet',
              description:
                  'Top-selling products will appear once sales are recorded.',
              minHeight: 266,
            )
          else ...[
            // Clean Column Header Row
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: const Row(
                children: [
                  SizedBox(
                    width: 26,
                    child: Text('#', style: AppTheme.tableHeaderStyle),
                  ),
                  Expanded(
                    child: Text('PRODUCT', style: AppTheme.tableHeaderStyle),
                  ),
                  SizedBox(
                    width: 68,
                    child: Text(
                      'UNITS',
                      textAlign: TextAlign.right,
                      style: AppTheme.tableHeaderStyle,
                    ),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(
                      'SALES',
                      textAlign: TextAlign.right,
                      style: AppTheme.tableHeaderStyle,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Column(
              children: [
                for (int i = 0; i < _topProducts.length; i++) ...[
                  _buildTopProductRow(
                    rank: i + 1,
                    item: _topProducts[i],
                    maxRevenue: maxProductRev,
                  ),
                  if (i < _topProducts.length - 1)
                    const Divider(height: 14, color: AppColors.cardBorder),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTopProductRow({
    required int rank,
    required _TopProductRow item,
    required double maxRevenue,
  }) {
    final bool revIncomplete = !item.isRevenueComplete || item.revenue == null;
    final bool qtyIncomplete =
        !item.isQuantityComplete || item.unitsSold == null;
    final double metricRev = item.revenue ?? item.verifiedBasisRevenue;
    final ratio = maxRevenue > 0
        ? (metricRev / maxRevenue).clamp(0.0, 1.0)
        : 0.0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 26,
                child: Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: rank == 1
                        ? AppColors.primaryLight
                        : AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    '$rank',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: rank == 1
                          ? AppColors.primaryDark
                          : AppColors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.productName,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (revIncomplete)
                        Text(
                          'Verified basis: ${DashboardFormatters.currency(item.verifiedBasisRevenue)}',
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.warning,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: 68,
                child: Text(
                  qtyIncomplete
                      ? AccountingDisplayUtils.incompleteLabel
                      : '${item.unitsSold}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: qtyIncomplete ? 11 : 12,
                    fontWeight: qtyIncomplete
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: qtyIncomplete
                        ? AppColors.warning
                        : AppColors.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              SizedBox(
                width: 96,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (revIncomplete) ...[
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 12.5,
                        color: AppColors.warning,
                      ),
                      const SizedBox(width: 2),
                    ],
                    Flexible(
                      child: Text(
                        revIncomplete
                            ? AccountingDisplayUtils.incompleteLabel
                            : DashboardFormatters.currency(item.revenue!),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: revIncomplete
                              ? AppColors.warning
                              : AppColors.secondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 26),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 4.5,
                backgroundColor: AppColors.surfaceSubtle,
                valueColor: AlwaysStoppedAnimation<Color>(
                  revIncomplete
                      ? AppColors.warning
                      : (rank == 1
                            ? AppColors.primary
                            : AppColors.primary.withValues(alpha: 0.55)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 6: Sales Transactions Table
  // ---------------------------------------------------------------------------

  Widget _buildSalesTransactionsSection() {
    final visibleRows = _showAllTransactions
        ? _tableSaleResults
        : _tableSaleResults.take(25).toList();

    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Header + Search & Payment Filter
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final titleBlock = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.receipt_long_outlined,
                      size: 18,
                      color: AppColors.secondary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Sales Transactions',
                                style: AppTheme.cardTitleStyle,
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7.5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceSubtle,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${_tableSaleResults.length}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textSecondary,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 1),
                          Text(
                            'Completed invoices within $_activePeriodLabel',
                            style: AppTheme.cardSubtitleStyle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                );

                final searchField = SizedBox(
                  height: 36,
                  child: TextField(
                    controller: _searchController,
                    textAlignVertical: TextAlignVertical.center,
                    onChanged: (val) {
                      _searchQuery = val;
                      _applyTableFilters();
                    },
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search invoice, customer or item...',
                      hintStyle: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 16.5,
                        color: AppColors.textMuted,
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 15),
                              tooltip: 'Clear search',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                _searchQuery = '';
                                _applyTableFilters();
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: AppColors.background,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 0,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                        borderSide: const BorderSide(
                          color: AppColors.cardBorder,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                        borderSide: const BorderSide(
                          color: AppColors.cardBorder,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                        borderSide: const BorderSide(
                          color: AppColors.primary,
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                );

                final paymentFilterControl = SizedBox(
                  width: 146,
                  child: _ReportCompactDropdown(
                    value: _paymentFilter,
                    options: const [
                      'All Payments',
                      'Paid',
                      'Partial',
                      'Unpaid',
                    ],
                    onChanged: (val) {
                      _paymentFilter = val;
                      _applyTableFilters();
                    },
                  ),
                );

                final clearBtn = InkWell(
                  onTap: _clearTableFilters,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.refresh_rounded,
                          size: 13.5,
                          color: AppColors.primaryDark,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'Clear',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                );

                if (constraints.maxWidth >= 820) {
                  return Row(
                    children: [
                      Expanded(child: titleBlock),
                      const SizedBox(width: 12),
                      SizedBox(width: 270, child: searchField),
                      const SizedBox(width: 8),
                      paymentFilterControl,
                      if (_hasTableFilters) ...[
                        const SizedBox(width: 8),
                        clearBtn,
                      ],
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    titleBlock,
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: searchField),
                        const SizedBox(width: 8),
                        paymentFilterControl,
                        if (_hasTableFilters) ...[
                          const SizedBox(width: 8),
                          clearBtn,
                        ],
                      ],
                    ),
                  ],
                );
              },
            ),
          ),

          const Divider(height: 1, color: AppColors.cardBorder),

          // Empty State or Desktop Table
          if (_activeSaleResults.isEmpty)
            _buildCompactEmptyPanel(
              icon: Icons.receipt_long_outlined,
              title: 'No Sales Transactions in This Period',
              description:
                  'Active sales during the selected period will appear here.',
              actionLabel: 'Create New Sale',
              actionIcon: Icons.add_rounded,
              isPrimaryAction: true,
              onAction: () {
                Navigator.pushNamed(context, '/add_sale').then((_) {
                  if (mounted) _loadReports();
                });
              },
              minHeight: 190,
            )
          else if (_tableSaleResults.isEmpty)
            _buildCompactEmptyPanel(
              icon: Icons.search_off_rounded,
              title: 'No Matching Transactions Found',
              description:
                  'Try adjusting your search or payment status filter.',
              actionLabel: 'Clear Filters',
              actionIcon: Icons.refresh_rounded,
              onAction: _clearTableFilters,
              minHeight: 180,
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final tableWidth = constraints.maxWidth < 940
                    ? 940.0
                    : constraints.maxWidth;

                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: tableWidth,
                    child: Column(
                      children: [
                        // Table Header
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: const BoxDecoration(
                            color: AppColors.background,
                            border: Border(
                              bottom: BorderSide(
                                color: AppColors.cardBorder,
                                width: 1,
                              ),
                            ),
                          ),
                          child: const Row(
                            children: [
                              Expanded(
                                flex: 14,
                                child: Text(
                                  'INVOICE NO.',
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 13,
                                child: Text(
                                  'DATE',
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 16,
                                child: Text(
                                  'CUSTOMER',
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 21,
                                child: Text(
                                  'ITEMS',
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 13,
                                child: Text(
                                  'NET SALES',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 11,
                                child: Text(
                                  'PROFIT',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 12,
                                child: Text(
                                  'STATUS',
                                  textAlign: TextAlign.center,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              SizedBox(
                                width: 64,
                                child: Text(
                                  'ACTION',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Table Rows
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: visibleRows.length,
                          separatorBuilder: (_, __) => const Divider(
                            height: 1,
                            color: AppColors.cardBorder,
                          ),
                          itemBuilder: (context, idx) =>
                              _buildTransactionRow(visibleRows[idx]),
                        ),

                        // Pagination Footer if > 25 rows
                        if (_tableSaleResults.length > 25) ...[
                          const Divider(height: 1, color: AppColors.cardBorder),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Showing ${visibleRows.length} of ${_tableSaleResults.length} transactions',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.textSecondary,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    setState(
                                      () => _showAllTransactions =
                                          !_showAllTransactions,
                                    );
                                  },
                                  child: Text(
                                    _showAllTransactions
                                        ? 'Show recent 25'
                                        : 'Show all ${_tableSaleResults.length}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildTransactionRow(SaleAccountingResult acc) {
    final sale = acc.sale;
    final invoiceNo = InvoiceService.getInvoiceNumber(sale);
    final status = _paymentStatusLabel(acc);
    final Color statusFg;
    final Color statusBg;
    if (status == 'Paid') {
      statusFg = AppColors.success;
      statusBg = AppColors.successLight;
    } else if (status == 'Partial' || status == 'Incomplete') {
      statusFg = AppColors.warning;
      statusBg = AppColors.warningLight;
    } else {
      statusFg = AppColors.danger;
      statusBg = AppColors.dangerLight;
    }

    final customerName = (sale.customerName?.trim().isNotEmpty == true)
        ? sale.customerName!.trim()
        : 'Walk-in Customer';
    final bool revIncomplete =
        !acc.isRevenueComplete || acc.netPreTaxRevenue == null;
    final bool profitIncomplete =
        !acc.isProfitComplete || acc.grossProfit == null;

    return Material(
      color: AppColors.surface,
      child: InkWell(
        onTap: () => _invoiceService.openInvoicePreview(context, sale),
        hoverColor: AppColors.surfaceHover,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              // Invoice Number
              Expanded(
                flex: 14,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        invoiceNo,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.secondary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (acc.isPartiallyReturned)
                        const Text(
                          'Partial Return',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: AppColors.warning,
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // Date
              Expanded(
                flex: 13,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _dateFmt.format(sale.saleDate),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _timeFmt.format(sale.saleDate),
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.textMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),

              // Customer
              Expanded(
                flex: 16,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    customerName,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),

              // Items
              Expanded(
                flex: 21,
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        sale.productName,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        acc.netQuantity == null
                            ? 'Units: Incomplete • ${sale.paymentMethod}'
                            : (acc.returnedQuantity > 0
                                  ? '${acc.netQuantity} net (${acc.returnedQuantity} ret) • ${sale.paymentMethod}'
                                  : '${acc.netQuantity} unit${acc.netQuantity == 1 ? '' : 's'} • ${sale.paymentMethod}'),
                        style: TextStyle(
                          fontSize: 10.5,
                          color: acc.netQuantity == null
                              ? AppColors.warning
                              : AppColors.textMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),

              // Net Pre-Tax Revenue
              Expanded(
                flex: 13,
                child: Text(
                  revIncomplete
                      ? AccountingDisplayUtils.incompleteLabel
                      : DashboardFormatters.currency(acc.netPreTaxRevenue!),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: revIncomplete
                        ? AppColors.warning
                        : AppColors.secondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),

              // Net Gross Profit
              Expanded(
                flex: 11,
                child: Text(
                  profitIncomplete
                      ? AccountingDisplayUtils.incompleteLabel
                      : DashboardFormatters.currency(acc.grossProfit!),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: profitIncomplete
                        ? AppColors.warning
                        : (acc.grossProfit! >= 0
                              ? AppColors.success
                              : AppColors.danger),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),

              // Payment Status Pill
              Expanded(
                flex: 12,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8.5,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 5.5,
                          height: 5.5,
                          decoration: BoxDecoration(
                            color: statusFg,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          status,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: statusFg,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Action
              SizedBox(
                width: 64,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    icon: const Icon(
                      Icons.visibility_outlined,
                      size: 17.5,
                      color: AppColors.textSecondary,
                    ),
                    tooltip: 'View Invoice',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: () =>
                        _invoiceService.openInvoicePreview(context, sale),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactEmptyPanel({
    required IconData icon,
    required String title,
    required String description,
    String? actionLabel,
    IconData? actionIcon,
    bool isPrimaryAction = false,
    VoidCallback? onAction,
    double minHeight = 160,
  }) {
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(minHeight: minHeight),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Icon(icon, size: 20, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              description,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 12),
              if (isPrimaryAction)
                ElevatedButton.icon(
                  onPressed: onAction,
                  icon: Icon(actionIcon ?? Icons.add_rounded, size: 15),
                  label: Text(actionLabel),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 34),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: onAction,
                  icon: Icon(actionIcon ?? Icons.refresh_rounded, size: 15),
                  label: Text(actionLabel),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryDark,
                    side: const BorderSide(color: AppColors.cardBorder),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 34),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      title: 'Reports & Business Analytics',
      currentRoute: '/reports',
      showAppBar: false,
      customHeader: _buildPageHeader(context),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildReportingPeriodBar(),
                  const SizedBox(height: 14),
                  _buildFinancialSummarySection(),
                  if (AccountingDisplayUtils.hasAnyIncompleteDimension(
                    _periodAccounting,
                  )) ...[
                    const SizedBox(height: 10),
                    _buildIncompleteAccountingBanner(),
                  ],
                  const SizedBox(height: 14),
                  _buildInventoryOverviewSection(),
                  const SizedBox(height: 14),
                  _buildSalesAnalyticsSection(),
                  const SizedBox(height: 14),
                  _buildSalesTransactionsSection(),
                ],
              ),
            ),
    );
  }
}

/// Compact desktop-friendly dropdown using OverlayPortal so menus render
/// cleanly without clipping or overlapping controls.
class _ReportCompactDropdown extends StatefulWidget {
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  const _ReportCompactDropdown({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  State<_ReportCompactDropdown> createState() => _ReportCompactDropdownState();
}

class _ReportCompactDropdownState extends State<_ReportCompactDropdown> {
  final OverlayPortalController _overlayController = OverlayPortalController();
  final LayerLink _layerLink = LayerLink();
  final Object _tapRegionGroupId = Object();
  bool _isOpen = false;
  bool _isHovered = false;

  void _toggleMenu() {
    if (_isOpen) {
      _closeMenu();
    } else {
      _overlayController.show();
      setState(() => _isOpen = true);
    }
  }

  void _closeMenu() {
    if (!_isOpen) return;
    _overlayController.hide();
    if (mounted) {
      setState(() => _isOpen = false);
    }
  }

  Widget _buildOverlay(BuildContext context) {
    final RenderBox? renderBox = this.context.findRenderObject() as RenderBox?;
    final double menuWidth = renderBox?.size.width ?? 150;

    return Positioned(
      width: menuWidth,
      child: CompositedTransformFollower(
        link: _layerLink,
        showWhenUnlinked: false,
        offset: const Offset(0, 40),
        child: TapRegion(
          groupId: _tapRegionGroupId,
          onTapOutside: (_) => _closeMenu(),
          child: Material(
            elevation: 6,
            shadowColor: AppColors.secondary.withValues(alpha: 0.12),
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.options.map((opt) {
                  final bool isSelected = opt == widget.value;
                  return InkWell(
                    onTap: () {
                      _closeMenu();
                      if (opt != widget.value) {
                        widget.onChanged(opt);
                      }
                    },
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    hoverColor: AppColors.surfaceHover,
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.primaryLight
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              opt,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isSelected
                                    ? AppColors.primaryDark
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                          if (isSelected) ...[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: AppColors.primary,
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isFiltered = widget.value != widget.options.first;
    return CompositedTransformTarget(
      link: _layerLink,
      child: TapRegion(
        groupId: _tapRegionGroupId,
        child: OverlayPortal(
          controller: _overlayController,
          overlayChildBuilder: _buildOverlay,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            child: GestureDetector(
              onTap: _toggleMenu,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: isFiltered
                      ? AppColors.primaryLight.withValues(alpha: 0.6)
                      : AppColors.background,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  border: Border.all(
                    color: _isOpen
                        ? AppColors.primary
                        : (isFiltered
                              ? AppColors.primary.withValues(alpha: 0.45)
                              : (_isHovered
                                    ? AppColors.borderStrong
                                    : AppColors.cardBorder)),
                    width: _isOpen ? 1.4 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isFiltered
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: isFiltered
                              ? AppColors.primaryDark
                              : AppColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _isOpen
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: isFiltered
                          ? AppColors.primaryDark
                          : AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean custom-painted bar chart for Gross Sales across the selected period.
class _SalesTrendChartPainter extends CustomPainter {
  final List<_TrendBucket> buckets;
  final int? hoveredIndex;

  static const double _leftAxis = 54.0;
  static const double _rightPad = 12.0;
  static const double _topPad = 16.0;
  static const double _bottomAxis = 28.0;

  const _SalesTrendChartPainter({
    required this.buckets,
    required this.hoveredIndex,
  });

  String _formatAxisTick(double v) {
    if (v <= 0) return '0';
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
    if (v >= 1000) {
      final k = v / 1000;
      return k >= 10 ? '${k.toStringAsFixed(0)}k' : '${k.toStringAsFixed(1)}k';
    }
    return v.toStringAsFixed(0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty) return;

    final plotLeft = _leftAxis;
    final plotRight = size.width - _rightPad;
    final plotTop = _topPad;
    final plotBottom = size.height - _bottomAxis;
    final plotWidth = math.max(1.0, plotRight - plotLeft);
    final plotHeight = math.max(1.0, plotBottom - plotTop);

    double maxVal = 0.0;
    for (final b in buckets) {
      if (b.plotSalesAmount > maxVal) maxVal = b.plotSalesAmount;
    }
    if (maxVal <= 0) maxVal = 100.0;
    final yMax = maxVal * 1.15;

    final gridPaint = Paint()
      ..color = AppColors.cardBorder.withValues(alpha: 0.75)
      ..strokeWidth = 1;

    final baselinePaint = Paint()
      ..color = AppColors.borderStrong
      ..strokeWidth = 1;

    // 4 horizontal gridlines & Y-axis labels
    const tickCount = 4;
    for (int i = 0; i <= tickCount; i++) {
      final ratio = i / tickCount;
      final y = plotBottom - (plotHeight * ratio);
      canvas.drawLine(
        Offset(plotLeft, y),
        Offset(plotRight, y),
        i == 0 ? baselinePaint : gridPaint,
      );

      final val = yMax * ratio;
      final tp = TextPainter(
        text: TextSpan(
          text: _formatAxisTick(val),
          style: const TextStyle(
            fontSize: 10.5,
            color: AppColors.textMuted,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: _leftAxis - 8);
      tp.paint(canvas, Offset(plotLeft - tp.width - 8, y - tp.height / 2));
    }

    // Bars & X-axis labels
    final slotWidth = plotWidth / buckets.length;
    final barWidth = math.min(36.0, math.max(6.0, slotWidth * 0.54));
    final maxLabels = math.max(2, (plotWidth / 60).floor());
    final labelStep = math.max(1, (buckets.length / maxLabels).ceil());

    for (int i = 0; i < buckets.length; i++) {
      final bucket = buckets[i];
      final isHovered = hoveredIndex == i;
      final centerX = plotLeft + (slotWidth * i) + (slotWidth / 2);

      if (isHovered) {
        final hoverBg = Paint()
          ..color = AppColors.primaryLight.withValues(alpha: 0.55);
        canvas.drawRect(
          Rect.fromLTWH(
            plotLeft + (slotWidth * i),
            plotTop,
            slotWidth,
            plotHeight,
          ),
          hoverBg,
        );
      }

      final plotted = bucket.plotSalesAmount;
      if (plotted > 0) {
        final barHeight = math.max(
          3.0,
          (plotted / yMax) * plotHeight,
        );
        final rect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            centerX - barWidth / 2,
            plotBottom - barHeight,
            barWidth,
            barHeight,
          ),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        );
        final barPaint = Paint()
          ..color = !bucket.isComplete
              ? AppColors.warning
              : (isHovered ? AppColors.secondary : AppColors.primary);
        canvas.drawRRect(rect, barPaint);
      }

      if (i % labelStep == 0 || i == buckets.length - 1) {
        final tp = TextPainter(
          text: TextSpan(
            text: bucket.label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: isHovered ? FontWeight.w700 : FontWeight.w500,
              color: isHovered ? AppColors.secondary : AppColors.textMuted,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout(maxWidth: 66);

        final dx = (centerX - tp.width / 2)
            .clamp(plotLeft, math.max(plotLeft, plotRight - tp.width))
            .toDouble();
        tp.paint(canvas, Offset(dx, plotBottom + 7));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SalesTrendChartPainter oldDelegate) {
    return oldDelegate.buckets != buckets ||
        oldDelegate.hoveredIndex != hoveredIndex;
  }
}
