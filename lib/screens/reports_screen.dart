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
import '../utils/constants.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/custom_date_range_dialog.dart';
import '../widgets/responsive_scaffold.dart';

class _TrendBucket {
  final String label;
  final String tooltipTitle;
  final double salesAmount;
  final int ordersCount;

  const _TrendBucket({
    required this.label,
    required this.tooltipTitle,
    required this.salesAmount,
    required this.ordersCount,
  });
}

class _TopProductRow {
  final String productName;
  final int unitsSold;
  final double revenue;

  const _TopProductRow({
    required this.productName,
    required this.unitsSold,
    required this.revenue,
  });
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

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

  // Cached source data from SQLite
  List<Sale> _allSales = [];
  List<Investment> _allInvestments = [];

  // Period-filtered datasets & KPIs
  List<Sale> _periodSales = [];
  List<Sale> _tableSales = [];
  List<_TrendBucket> _trendBuckets = [];
  List<_TopProductRow> _topProducts = [];

  double _totalRevenue = 0.0;
  double _totalCost = 0.0;
  double _grossProfit = 0.0;
  double _totalExpenses = 0.0;
  int _operatingExpenseCount = 0;
  double _netProfit = 0.0;
  int _totalOrders = 0;
  int _totalUnitsSold = 0;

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

  String get _activePeriodLabel {
    final now = DateTime.now();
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

  String get _customRangeButtonLabel {
    if (_timeRange == 'custom' && _customDateRange != null) {
      final start = _shortDayFmt.format(_customDateRange!.start);
      final end = _shortDayFmt.format(_customDateRange!.end);
      return start == end ? start : '$start – $end';
    }
    return 'Custom Date Range';
  }

  /// Computes true Cost of Goods Sold (COGS) for a single completed sale:
  /// uses item-level buyingPrice * quantity from cartItems when present (multi-item POS),
  /// falling back to sale.buyingPrice * sale.quantity for single-item sales.
  double _saleCogs(Sale sale) {
    final items = sale.cartItems;
    if (items.isNotEmpty) {
      return items.fold<double>(
        0.0,
        (sum, item) => sum + (item.buyingPrice * item.quantity),
      );
    }
    return sale.buyingPrice * sale.quantity;
  }

  String _paymentStatusLabel(Sale sale) {
    if (sale.dueAmount <= 0) return 'Paid';
    if (sale.paidAmount > 0) return 'Partial';
    return 'Unpaid';
  }

  Future<void> _loadReports({bool showFullLoader = false}) async {
    if (showFullLoader) {
      setState(() => _isLoading = true);
    }

    try {
      final results = await Future.wait<dynamic>([
        _saleRepo.getAllSales(),
        _investmentRepo.getAllInvestments(),
        _productRepo.getTotalStockValue(),
        _productRepo.getTotalRetailValue(),
        _productRepo.getAllProducts(),
        _productRepo.getLowStockProducts(),
      ]);

      if (!mounted) return;
      final sales = results[0] as List<Sale>;
      final investments = results[1] as List<Investment>;
      final inventoryCost = results[2] as double;
      final inventoryRetail = results[3] as double;
      final products = results[4] as List;
      final lowStock = results[5] as List;

      _allSales = sales;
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

    // Active (non-returned) sales within selected reporting period
    final periodSales = _allSales
        .where((s) => s.isReturned == 0 && _isInRange(s.saleDate, activeRange))
        .toList();

    // Operating expenses ONLY (type == 'expense'); exclude owner capital ('other')
    // and stock purchases ('product_purchase') so owner capital is never treated as expense.
    double periodExpenses = 0.0;
    int expenseCount = 0;
    for (final inv in _allInvestments) {
      if (inv.type == 'expense' && _isInRange(inv.date, activeRange)) {
        periodExpenses += inv.amount;
        expenseCount++;
      }
    }

    double revenue = 0.0;
    double cogs = 0.0;
    int units = 0;

    final productUnits = <String, int>{};
    final productRevenue = <String, double>{};

    for (final s in periodSales) {
      revenue += s.totalAmount;
      cogs += _saleCogs(s);
      units += s.quantity;

      final items = s.cartItems;
      if (items.isNotEmpty) {
        for (final item in items) {
          final key = item.productName.trim().isNotEmpty
              ? item.productName.trim()
              : 'Unnamed Item';
          productUnits[key] = (productUnits[key] ?? 0) + item.quantity;
          productRevenue[key] =
              (productRevenue[key] ?? 0.0) + (item.unitPrice * item.quantity);
        }
      } else {
        final key = s.productName.trim().isNotEmpty
            ? s.productName.trim()
            : 'Unnamed Item';
        productUnits[key] = (productUnits[key] ?? 0) + s.quantity;
        productRevenue[key] = (productRevenue[key] ?? 0.0) + s.totalAmount;
      }
    }

    final topProducts = productRevenue.entries
        .map(
          (e) => _TopProductRow(
            productName: e.key,
            unitsSold: productUnits[e.key] ?? 0,
            revenue: e.value,
          ),
        )
        .toList()
      ..sort((a, b) => b.revenue.compareTo(a.revenue));

    final grossProfit = revenue - cogs;
    final netProfit = grossProfit - periodExpenses;
    final buckets = _buildTrendBuckets(periodSales, activeRange, now);

    setState(() {
      _periodSales = periodSales;
      _totalRevenue = revenue;
      _totalCost = cogs;
      _grossProfit = grossProfit;
      _totalExpenses = periodExpenses;
      _operatingExpenseCount = expenseCount;
      _netProfit = netProfit;
      _totalOrders = periodSales.length;
      _totalUnitsSold = units;
      _trendBuckets = buckets;
      _topProducts = topProducts.take(5).toList();
      _hoveredBucketIndex = null;
      _showAllTransactions = false;
      _isLoading = false;
    });

    _applyTableFilters();
  }

  List<_TrendBucket> _buildTrendBuckets(
    List<Sale> sales,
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
      final totals = List<double>.filled(6, 0.0);
      final counts = List<int>.filled(6, 0);
      for (final s in sales) {
        final slot = (s.saleDate.hour ~/ 4).clamp(0, 5);
        totals[slot] += s.totalAmount;
        counts[slot] += 1;
      }
      return List.generate(
        6,
        (i) => _TrendBucket(
          label: labels[i],
          tooltipTitle: '${_shortDayFmt.format(now)} (${labels[i]})',
          salesAmount: totals[i],
          ordersCount: counts[i],
        ),
      );
    }

    if (_timeRange == 'all') {
      if (sales.isEmpty) return const [];
      DateTime minDate = sales.first.saleDate;
      DateTime maxDate = sales.first.saleDate;
      for (final s in sales) {
        if (s.saleDate.isBefore(minDate)) minDate = s.saleDate;
        if (s.saleDate.isAfter(maxDate)) maxDate = s.saleDate;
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

      final totals = <String, double>{};
      final counts = <String, int>{};
      for (final s in sales) {
        final key = '${s.saleDate.year}-${s.saleDate.month}';
        totals[key] = (totals[key] ?? 0.0) + s.totalAmount;
        counts[key] = (counts[key] ?? 0) + 1;
      }
      final shortMonthFmt = DateFormat('MMM yy');
      return months.map((m) {
        final key = '${m.year}-${m.month}';
        return _TrendBucket(
          label: shortMonthFmt.format(m),
          tooltipTitle: _monthYearFmt.format(m),
          salesAmount: totals[key] ?? 0.0,
          ordersCount: counts[key] ?? 0,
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
        double total = 0.0;
        int count = 0;
        for (final s in sales) {
          if (!s.saleDate.isBefore(cursor) && !s.saleDate.isAfter(endMoment)) {
            total += s.totalAmount;
            count++;
          }
        }
        buckets.add(
          _TrendBucket(
            label: _shortDayFmt.format(cursor),
            tooltipTitle:
                '${_shortDayFmt.format(cursor)} – ${_shortDayFmt.format(cappedEnd)}',
            salesAmount: total,
            ordersCount: count,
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
    final totals = <String, double>{};
    final counts = <String, int>{};
    for (final s in sales) {
      final key = '${s.saleDate.year}-${s.saleDate.month}';
      totals[key] = (totals[key] ?? 0.0) + s.totalAmount;
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final shortMonthFmt = DateFormat('MMM yy');
    return months.map((m) {
      final key = '${m.year}-${m.month}';
      return _TrendBucket(
        label: shortMonthFmt.format(m),
        tooltipTitle: _monthYearFmt.format(m),
        salesAmount: totals[key] ?? 0.0,
        ordersCount: counts[key] ?? 0,
      );
    }).toList();
  }

  List<_TrendBucket> _buildDailyBuckets(
    List<Sale> sales,
    DateTime start,
    DateTime end,
  ) {
    final startDay = _startOfDay(start);
    final endDay = _startOfDay(end);
    final totals = <String, double>{};
    final counts = <String, int>{};

    for (final s in sales) {
      final key = '${s.saleDate.year}-${s.saleDate.month}-${s.saleDate.day}';
      totals[key] = (totals[key] ?? 0.0) + s.totalAmount;
      counts[key] = (counts[key] ?? 0) + 1;
    }

    final buckets = <_TrendBucket>[];
    DateTime cursor = startDay;
    while (!cursor.isAfter(endDay)) {
      final key = '${cursor.year}-${cursor.month}-${cursor.day}';
      buckets.add(
        _TrendBucket(
          label: _shortDayFmt.format(cursor),
          tooltipTitle: _dateFmt.format(cursor),
          salesAmount: totals[key] ?? 0.0,
          ordersCount: counts[key] ?? 0,
        ),
      );
      cursor = cursor.add(const Duration(days: 1));
    }
    return buckets;
  }

  void _applyTableFilters() {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _periodSales.where((sale) {
      if (_paymentFilter != 'All Payments') {
        if (_paymentStatusLabel(sale) != _paymentFilter) return false;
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
      _tableSales = filtered;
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
    final activeRange = _resolveActiveDateRange(now);

    final extraResults = await Future.wait<dynamic>([
      _purchaseRepo.getAllPurchases(),
      _purchaseRepo.getAllPurchaseReturns(),
      _saleRepo.getAllSaleReturns(),
      _loadCustomerPaymentsInRange(activeRange),
    ]);

    final allPurchases = extraResults[0] as List<Purchase>;
    final allPurchaseReturns = extraResults[1] as List<PurchaseReturn>;
    final allSaleReturns = extraResults[2] as List<SaleReturn>;
    final periodCustomerPayments =
        extraResults[3] as List<ReportCustomerPayment>;

    final periodPurchases = allPurchases
        .where((p) => _isInRange(p.purchaseDate, activeRange))
        .toList();
    final periodPurchaseReturns = allPurchaseReturns
        .where((r) => _isInRange(r.returnDate, activeRange))
        .toList();
    final periodSaleReturns = allSaleReturns
        .where((r) => _isInRange(r.returnDate, activeRange))
        .toList();
    final periodInvestments = _allInvestments
        .where(
          (inv) =>
              (inv.type == 'expense' || inv.type == 'other') &&
              _isInRange(inv.date, activeRange),
        )
        .toList();

    final reportData = ReportPdfData(
      periodLabel: _activePeriodLabel,
      generatedAt: now,
      totalRevenue: _totalRevenue,
      totalCost: _totalCost,
      grossProfit: _grossProfit,
      totalExpenses: _totalExpenses,
      operatingExpenseCount: _operatingExpenseCount,
      netProfit: _netProfit,
      totalOrders: _totalOrders,
      totalUnitsSold: _totalUnitsSold,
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
              ordersCount: b.ordersCount,
            ),
          )
          .toList(),
      topProducts: _topProducts
          .map(
            (p) => ReportTopProduct(
              productName: p.productName,
              unitsSold: p.unitsSold,
              revenue: p.revenue,
            ),
          )
          .toList(),
      periodSales: _periodSales,
      periodSaleReturns: periodSaleReturns,
      periodPurchases: periodPurchases,
      periodPurchaseReturns: periodPurchaseReturns,
      periodInvestments: periodInvestments,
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
  // Section 3: Financial Summary (4 Consistent KPI Cards)
  // ---------------------------------------------------------------------------

  Widget _buildFinancialSummarySection() {
    final netMarginPct = _totalRevenue > 0
        ? ((_netProfit / _totalRevenue) * 100).toStringAsFixed(1)
        : null;

    final cards = [
      _buildFinancialKpiCard(
        label: 'Gross Sales',
        value: DashboardFormatters.currency(_totalRevenue),
        subtitle: 'Total sales revenue in period',
        icon: Icons.payments_outlined,
        iconColor: AppColors.primary,
        iconBg: AppColors.primaryLight,
        valueColor: AppColors.secondary,
      ),
      _buildFinancialKpiCard(
        label: 'Cost of Goods Sold (COGS)',
        value: DashboardFormatters.currency(_totalCost),
        subtitle: 'Direct cost of items sold',
        icon: Icons.inventory_2_outlined,
        iconColor: AppColors.navyMuted,
        iconBg: AppColors.surfaceSubtle,
        valueColor: AppColors.secondary,
      ),
      _buildFinancialKpiCard(
        label: 'Operating Expenses',
        value: DashboardFormatters.currency(_totalExpenses),
        subtitle: _operatingExpenseCount > 0
            ? '$_operatingExpenseCount recorded expense${_operatingExpenseCount == 1 ? '' : 's'}'
            : 'No expenses in period',
        icon: Icons.receipt_long_outlined,
        iconColor: AppColors.warning,
        iconBg: AppColors.warningLight,
        valueColor: AppColors.secondary,
      ),
      _buildFinancialKpiCard(
        label: 'Net Profit',
        value: DashboardFormatters.currency(_netProfit),
        subtitle: netMarginPct != null
            ? '$netMarginPct% net margin • After COGS & expenses'
            : 'Sales minus COGS & expenses',
        icon: _netProfit >= 0
            ? Icons.trending_up_rounded
            : Icons.trending_down_rounded,
        iconColor: _netProfit >= 0 ? AppColors.success : AppColors.danger,
        iconBg: _netProfit >= 0
            ? AppColors.successLight
            : AppColors.dangerLight,
        valueColor: _netProfit >= 0 ? AppColors.success : AppColors.danger,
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
                Text(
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
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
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
    final hasSales = _trendBuckets.any((b) => b.salesAmount > 0);
    final hovered =
        (_hoveredBucketIndex != null &&
            _hoveredBucketIndex! >= 0 &&
            _hoveredBucketIndex! < _trendBuckets.length)
        ? _trendBuckets[_hoveredBucketIndex!]
        : null;

    final avgOrderValue = _totalOrders > 0 ? _totalRevenue / _totalOrders : 0.0;
    final grossMarginPct = _totalRevenue > 0
        ? (_grossProfit / _totalRevenue) * 100
        : 0.0;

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
                      'Gross sales distribution for $_activePeriodLabel',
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
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Text(
                    '${hovered.tooltipTitle}: ${DashboardFormatters.currency(hovered.salesAmount)} (${hovered.ordersCount})',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.secondary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Compact Sales Performance Strip (4 non-duplicated metrics)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: AppTheme.subtlePanelDecoration(),
            child: LayoutBuilder(
              builder: (context, stripConstraints) {
                final stats = [
                  _buildPerformanceMetric('Completed Sales', '$_totalOrders'),
                  _buildPerformanceMetric('Units Sold', '$_totalUnitsSold'),
                  _buildPerformanceMetric(
                    'Avg. Order Value',
                    DashboardFormatters.currency(avgOrderValue),
                  ),
                  _buildPerformanceMetric(
                    'Gross Margin',
                    '${grossMarginPct.toStringAsFixed(1)}%',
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

  Widget _buildPerformanceMetric(String label, String value) {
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
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: AppColors.secondary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildTopSellingProductsCard() {
    final maxProductRev = _topProducts.isNotEmpty
        ? _topProducts.first.revenue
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
    final ratio = maxRevenue > 0
        ? (item.revenue / maxRevenue).clamp(0.0, 1.0)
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
                  child: Text(
                    item.productName,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              SizedBox(
                width: 68,
                child: Text(
                  '${item.unitsSold}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              SizedBox(
                width: 96,
                child: Text(
                  DashboardFormatters.currency(item.revenue),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
                  rank == 1
                      ? AppColors.primary
                      : AppColors.primary.withValues(alpha: 0.55),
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
        ? _tableSales
        : _tableSales.take(25).toList();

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
                                  '${_tableSales.length}',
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
          if (_periodSales.isEmpty)
            _buildCompactEmptyPanel(
              icon: Icons.receipt_long_outlined,
              title: 'No Sales Transactions in This Period',
              description:
                  'Completed sales during the selected period will appear here.',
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
          else if (_tableSales.isEmpty)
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
                                  'TOTAL',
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
                        if (_tableSales.length > 25) ...[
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
                                  'Showing ${visibleRows.length} of ${_tableSales.length} transactions',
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
                                        : 'Show all ${_tableSales.length}',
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

  Widget _buildTransactionRow(Sale sale) {
    final invoiceNo = InvoiceService.getInvoiceNumber(sale);
    final status = _paymentStatusLabel(sale);
    final Color statusFg;
    final Color statusBg;
    if (status == 'Paid') {
      statusFg = AppColors.success;
      statusBg = AppColors.successLight;
    } else if (status == 'Partial') {
      statusFg = AppColors.warning;
      statusBg = AppColors.warningLight;
    } else {
      statusFg = AppColors.danger;
      statusBg = AppColors.dangerLight;
    }

    final customerName = (sale.customerName?.trim().isNotEmpty == true)
        ? sale.customerName!.trim()
        : 'Walk-in Customer';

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
                  child: Text(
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
                        '${sale.quantity} unit${sale.quantity == 1 ? '' : 's'} • ${sale.paymentMethod}',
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

              // Total Amount
              Expanded(
                flex: 13,
                child: Text(
                  DashboardFormatters.currency(sale.totalAmount),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),

              // Profit
              Expanded(
                flex: 11,
                child: Text(
                  DashboardFormatters.currency(sale.profit),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: sale.profit >= 0
                        ? AppColors.success
                        : AppColors.danger,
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
      if (b.salesAmount > maxVal) maxVal = b.salesAmount;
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

      if (bucket.salesAmount > 0) {
        final barHeight = math.max(
          3.0,
          (bucket.salesAmount / yMax) * plotHeight,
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
          ..color = isHovered ? AppColors.secondary : AppColors.primary;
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
