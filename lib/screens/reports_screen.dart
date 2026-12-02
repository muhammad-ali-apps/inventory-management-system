import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../core/theme/app_theme.dart';
import '../database/investment_repository.dart';
import '../database/product_repository.dart';
import '../database/sale_repository.dart';
import '../models/dashboard_models.dart';
import '../models/investment_model.dart';
import '../models/sale_model.dart';
import '../services/invoice_service.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/erp_empty_state.dart';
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
  final SaleRepository _saleRepo = SaleRepository();
  final InvoiceService _invoiceService = InvoiceService();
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

  // Chart hover state
  int? _hoveredBucketIndex;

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
  // Date Range & Accounting Computations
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
      // 6 four-hour blocks for Today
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

      // If all sales fall in a single month, show daily buckets for that month instead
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
      // Weekly buckets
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

    // Monthly buckets for long custom ranges (> 120 days)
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
        final customer = (sale.customerName ?? 'walk-in customer').toLowerCase();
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
      final initialRange =
          _customDateRange ??
          DateTimeRange(
            start: _startOfDay(now).subtract(const Duration(days: 29)),
            end: _startOfDay(now),
          );
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime(now.year + 1, 12, 31),
        initialDateRange: initialRange,
        helpText: 'Select Reporting Date Range',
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
  // Preserved Export Functionality (Excel / CSV & PDF Report)
  // ---------------------------------------------------------------------------

  Future<void> _exportToCsv() async {
    try {
      final buffer = StringBuffer();
      buffer.writeln('INVENTORY & SALES REPORT');
      buffer.writeln('Shop Name,"${ShopProfileService().shopName}"');
      buffer.writeln('Reporting Period,"$_activePeriodLabel"');
      buffer.writeln(
        'Generated On,"${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}"',
      );
      buffer.writeln('');
      buffer.writeln('FINANCIAL SUMMARY');
      buffer.writeln('Metric,Amount (${AppStrings.currency})');
      buffer.writeln('Gross Sales,"${_totalRevenue.toStringAsFixed(2)}"');
      buffer.writeln(
        'Cost of Goods Sold (COGS),"${_totalCost.toStringAsFixed(2)}"',
      );
      buffer.writeln('Gross Profit,"${_grossProfit.toStringAsFixed(2)}"');
      buffer.writeln(
        'Operating Expenses,"${_totalExpenses.toStringAsFixed(2)}"',
      );
      buffer.writeln(
        'Estimated Net Profit,"${_netProfit.toStringAsFixed(2)}"',
      );
      buffer.writeln('Completed Sales,"$_totalOrders"');
      buffer.writeln('Units Sold,"$_totalUnitsSold"');
      buffer.writeln(
        'Total Inventory Cost Value,"${_inventoryCostValue.toStringAsFixed(2)}"',
      );
      buffer.writeln(
        'Estimated Selling Value,"${_inventoryRetailValue.toStringAsFixed(2)}"',
      );
      buffer.writeln(
        'Potential Gross Margin,"${(_inventoryRetailValue - _inventoryCostValue).toStringAsFixed(2)}"',
      );
      buffer.writeln('');
      buffer.writeln('SALES TRANSACTIONS');
      buffer.writeln(
        'Invoice No,Date,Customer Name,Items,Quantity,Total Amount,Discount,Paid,Due,Profit,Payment Method,Payment Status',
      );

      for (final s in _periodSales) {
        final inv = InvoiceService.getInvoiceNumber(s);
        final date = DateFormat('yyyy-MM-dd HH:mm').format(s.saleDate);
        final cust = (s.customerName?.trim().isNotEmpty == true)
            ? s.customerName!.replaceAll('"', '""')
            : 'Walk-in Customer';
        final prod = s.productName.replaceAll('"', '""');
        buffer.writeln(
          '"$inv","$date","$cust","$prod",${s.quantity},${s.totalAmount},${s.discount},${s.paidAmount},${s.dueAmount},${s.profit},"${s.paymentMethod}","${_paymentStatusLabel(s)}"',
        );
      }

      final dir = await getApplicationDocumentsDirectory();
      final fileName =
          'SalesReport_${_timeRange}_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv';
      final file = File('${dir.path}/$fileName');
      await file.writeAsString(buffer.toString());

      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          title: const Row(
            children: [
              Icon(
                Icons.check_circle_outline_rounded,
                color: AppColors.success,
                size: 20,
              ),
              SizedBox(width: 8),
              Text('Excel / CSV Exported', style: AppTheme.cardTitleStyle),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Your CSV report has been saved successfully:',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: AppTheme.subtlePanelDecoration(),
                  child: SelectableText(
                    file.path,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'You can open this file directly in Microsoft Excel, Google Sheets, or WPS Office.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error exporting CSV: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _exportToPdf() async {
    try {
      final pdf = pw.Document();
      final profile = ShopProfileService();

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(32),
          build: (pw.Context context) {
            return [
              // Header
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        profile.shopName.toUpperCase(),
                        style: pw.TextStyle(
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#0B1728'),
                        ),
                      ),
                      pw.Text(
                        profile.shopAddress,
                        style: pw.TextStyle(
                          fontSize: 9,
                          color: PdfColor.fromHex('#475569'),
                        ),
                      ),
                      pw.Text(
                        'Phone: ${profile.shopPhone}',
                        style: pw.TextStyle(
                          fontSize: 9,
                          color: PdfColor.fromHex('#475569'),
                        ),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'FINANCIAL & INVENTORY REPORT',
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#2563EB'),
                        ),
                      ),
                      pw.Text(
                        'Period: $_activePeriodLabel',
                        style: pw.TextStyle(
                          fontSize: 9,
                          color: PdfColor.fromHex('#0F172A'),
                        ),
                      ),
                      pw.Text(
                        'Generated: ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}',
                        style: pw.TextStyle(
                          fontSize: 8,
                          color: PdfColor.fromHex('#475569'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 16),
              pw.Divider(color: PdfColor.fromHex('#E2E8F0')),
              pw.SizedBox(height: 12),

              // Financial & Inventory Summary Table
              pw.Text(
                'FINANCIAL & INVENTORY SUMMARY',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColor.fromHex('#0B1728'),
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Table(
                border: pw.TableBorder.all(color: PdfColor.fromHex('#E2E8F0')),
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex('#0B1728'),
                    ),
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text(
                          'Metric',
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 9,
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text(
                          'Value (${AppStrings.currency})',
                          textAlign: pw.TextAlign.right,
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 9,
                          ),
                        ),
                      ),
                    ],
                  ),
                  _buildPdfTableRow(
                    'Gross Sales',
                    DashboardFormatters.currency(_totalRevenue),
                  ),
                  _buildPdfTableRow(
                    'Cost of Goods Sold (COGS)',
                    DashboardFormatters.currency(_totalCost),
                  ),
                  _buildPdfTableRow(
                    'Gross Profit on Sales',
                    DashboardFormatters.currency(_grossProfit),
                  ),
                  _buildPdfTableRow(
                    'Operating Expenses',
                    DashboardFormatters.currency(_totalExpenses),
                  ),
                  _buildPdfTableRow(
                    'Estimated Net Profit',
                    DashboardFormatters.currency(_netProfit),
                    isBold: true,
                  ),
                  _buildPdfTableRow(
                    'Completed Sales / Units Sold',
                    '$_totalOrders order(s) • $_totalUnitsSold unit(s)',
                  ),
                  _buildPdfTableRow(
                    'Total Inventory Cost Value',
                    DashboardFormatters.currency(_inventoryCostValue),
                  ),
                  _buildPdfTableRow(
                    'Estimated Selling Value',
                    DashboardFormatters.currency(_inventoryRetailValue),
                  ),
                  _buildPdfTableRow(
                    'Potential Gross Margin',
                    DashboardFormatters.currency(
                      _inventoryRetailValue - _inventoryCostValue,
                    ),
                  ),
                  _buildPdfTableRow(
                    'Products / Low Stock Items',
                    '$_totalProductsCount total ($_lowStockCount low stock)',
                  ),
                ],
              ),

              pw.SizedBox(height: 20),

              // Sales Transactions
              pw.Text(
                'SALES TRANSACTIONS (${_periodSales.length})',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColor.fromHex('#0B1728'),
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Table(
                border: pw.TableBorder.all(color: PdfColor.fromHex('#E2E8F0')),
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex('#F1F5F9'),
                    ),
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Invoice #',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 8,
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Date',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 8,
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Customer',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 8,
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Items',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 8,
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Total',
                          textAlign: pw.TextAlign.right,
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 8,
                          ),
                        ),
                      ),
                    ],
                  ),
                  ..._periodSales
                      .take(30)
                      .map(
                        (s) => pw.TableRow(
                          children: [
                            pw.Padding(
                              padding: const pw.EdgeInsets.all(4),
                              child: pw.Text(
                                InvoiceService.getInvoiceNumber(s),
                                style: const pw.TextStyle(fontSize: 7.5),
                              ),
                            ),
                            pw.Padding(
                              padding: const pw.EdgeInsets.all(4),
                              child: pw.Text(
                                _shortDayFmt.format(s.saleDate),
                                style: const pw.TextStyle(fontSize: 7.5),
                              ),
                            ),
                            pw.Padding(
                              padding: const pw.EdgeInsets.all(4),
                              child: pw.Text(
                                (s.customerName?.trim().isNotEmpty == true)
                                    ? s.customerName!
                                    : 'Walk-in',
                                style: const pw.TextStyle(fontSize: 7.5),
                              ),
                            ),
                            pw.Padding(
                              padding: const pw.EdgeInsets.all(4),
                              child: pw.Text(
                                s.productName,
                                style: const pw.TextStyle(fontSize: 7.5),
                              ),
                            ),
                            pw.Padding(
                              padding: const pw.EdgeInsets.all(4),
                              child: pw.Text(
                                DashboardFormatters.currency(s.totalAmount),
                                textAlign: pw.TextAlign.right,
                                style: pw.TextStyle(
                                  fontSize: 7.5,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ];
          },
        ),
      );

      final pdfBytes = await pdf.save();
      await Printing.layoutPdf(
        onLayout: (PdfPageFormat format) async => pdfBytes,
        name:
            'Report_${_timeRange}_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error generating PDF report: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  pw.TableRow _buildPdfTableRow(
    String label,
    String value, {
    bool isBold = false,
  }) {
    return pw.TableRow(
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            label,
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            value,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: isBold ? PdfColor.fromHex('#2563EB') : null,
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 1: Page Header
  // ---------------------------------------------------------------------------

  Widget _buildPageHeader(BuildContext context) {
    final bool isWide = MediaQuery.of(context).size.width >= 900;
    final bool showCompactActions = MediaQuery.of(context).size.width < 760;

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
              onPressed: () => Scaffold.maybeOf(context)?.openDrawer(),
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
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                    letterSpacing: -0.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1),
                Text(
                  'Financial performance, inventory valuation, sales trends and transaction history.',
                  style: TextStyle(
                    fontSize: 11.5,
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
            onPressed: _exportToCsv,
            icon: const Icon(Icons.table_chart_outlined, size: 16),
            label: Text(showCompactActions ? 'CSV' : 'Excel / CSV Export'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.secondary,
              side: const BorderSide(color: AppColors.cardBorder),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: const Size(0, 36),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _exportToPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
            label: Text(showCompactActions ? 'PDF' : 'PDF Report'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              minimumSize: const Size(0, 36),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 2: Reporting Period Selector
  // ---------------------------------------------------------------------------

  Widget _buildReportingPeriodBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: AppTheme.cardDecoration(),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.date_range_outlined,
                size: 17,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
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
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildPeriodButton('daily', 'Today'),
              _buildPeriodButton('weekly', 'Last 7 Days'),
              _buildPeriodButton('monthly', 'This Month'),
              _buildPeriodButton('all', 'All Time'),
              _buildPeriodButton(
                'custom',
                'Custom Date Range',
                icon: Icons.calendar_today_outlined,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodButton(String key, String label, {IconData? icon}) {
    final isSelected = _timeRange == key;
    return InkWell(
      onTap: () => _selectPeriod(key),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.secondary : AppColors.background,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? AppColors.secondary : AppColors.cardBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 13.5,
                color: isSelected ? Colors.white : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.white : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 3: Main Financial Summary (4 KPI Cards)
  // ---------------------------------------------------------------------------

  Widget _buildFinancialKpiRow() {
    final netMarginPct = _totalRevenue > 0
        ? ((_netProfit / _totalRevenue) * 100).toStringAsFixed(1)
        : null;

    final cards = [
      _buildKpiCard(
        label: 'Gross Sales',
        value: DashboardFormatters.currency(_totalRevenue),
        subtitle:
            '$_totalOrders completed sale${_totalOrders == 1 ? '' : 's'}',
        icon: Icons.payments_outlined,
        iconColor: AppColors.primary,
        iconBg: AppColors.primaryLight,
        valueColor: AppColors.secondary,
      ),
      _buildKpiCard(
        label: 'Cost of Goods Sold (COGS)',
        value: DashboardFormatters.currency(_totalCost),
        subtitle:
            'Cost of $_totalUnitsSold unit${_totalUnitsSold == 1 ? '' : 's'} sold',
        icon: Icons.inventory_2_outlined,
        iconColor: AppColors.navyMuted,
        iconBg: AppColors.surfaceSubtle,
        valueColor: AppColors.secondary,
      ),
      _buildKpiCard(
        label: 'Operating Expenses',
        value: DashboardFormatters.currency(_totalExpenses),
        subtitle: _operatingExpenseCount > 0
            ? '$_operatingExpenseCount expense record${_operatingExpenseCount == 1 ? '' : 's'}'
            : 'Rent, bills, salaries, maintenance',
        icon: Icons.receipt_long_outlined,
        iconColor: AppColors.warning,
        iconBg: AppColors.warningLight,
        valueColor: AppColors.secondary,
      ),
      _buildKpiCard(
        label: 'Estimated Net Profit',
        value: DashboardFormatters.currency(_netProfit),
        subtitle: netMarginPct != null
            ? 'Net margin: $netMarginPct%'
            : 'Gross profit minus expenses',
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
        if (constraints.maxWidth >= 860) {
          return Row(
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                Expanded(child: cards[i]),
                if (i < cards.length - 1) const SizedBox(width: 12),
              ],
            ],
          );
        }

        return Column(
          children: [
            Row(
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 10),
                Expanded(child: cards[1]),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: cards[2]),
                const SizedBox(width: 10),
                Expanded(child: cards[3]),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildKpiCard({
    required String label,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: AppTheme.cardDecoration(),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            ),
            child: Icon(icon, color: iconColor, size: 18),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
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
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: valueColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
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
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 4: Inventory Overview (Current Status, Independent of Date Range)
  // ---------------------------------------------------------------------------

  Widget _buildInventoryOverviewSection() {
    final potentialMargin = _inventoryRetailValue - _inventoryCostValue;
    final potentialMarginPct = _inventoryRetailValue > 0
        ? '${((potentialMargin / _inventoryRetailValue) * 100).toStringAsFixed(1)}% estimated margin'
        : 'Retail minus cost value';

    final items = [
      _buildInventoryMetricTile(
        label: 'Total Inventory Cost Value',
        value: DashboardFormatters.currency(_inventoryCostValue),
        subtitle: 'Stock valued at buying cost',
        valueColor: AppColors.secondary,
      ),
      _buildInventoryMetricTile(
        label: 'Estimated Selling Value',
        value: DashboardFormatters.currency(_inventoryRetailValue),
        subtitle: 'Stock valued at selling price',
        valueColor: AppColors.primary,
      ),
      _buildInventoryMetricTile(
        label: 'Potential Gross Margin',
        value: DashboardFormatters.currency(potentialMargin),
        subtitle: potentialMarginPct,
        valueColor: potentialMargin >= 0 ? AppColors.success : AppColors.danger,
      ),
      _buildInventoryMetricTile(
        label: 'Total Products',
        value: '$_totalProductsCount',
        subtitle: 'Active items in catalog',
        valueColor: AppColors.secondary,
      ),
      _buildInventoryMetricTile(
        label: 'Low Stock Items',
        value: '$_lowStockCount',
        subtitle: _lowStockCount > 0
            ? 'Items needing restock'
            : 'All stock levels healthy',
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Inventory Overview', style: AppTheme.cardTitleStyle),
                    Text(
                      'Current stock valuation and catalog status (independent of selected reporting period).',
                      style: AppTheme.cardSubtitleStyle,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 900) {
                return Row(
                  children: [
                    for (int i = 0; i < items.length; i++) ...[
                      Expanded(child: items[i]),
                      if (i < items.length - 1) const SizedBox(width: 10),
                    ],
                  ],
                );
              }

              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: items
                    .map(
                      (tile) => SizedBox(
                        width: constraints.maxWidth >= 560
                            ? math.max(150.0, (constraints.maxWidth - 20) / 3)
                            : math.max(140.0, (constraints.maxWidth - 10) / 2),
                        child: tile,
                      ),
                    )
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildInventoryMetricTile({
    required String label,
    required String value,
    required String subtitle,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: AppTheme.subtlePanelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: valueColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 5: Sales Analytics (Trend Chart + Top-Selling Products & Performance)
  // ---------------------------------------------------------------------------

  Widget _buildSalesAnalyticsSection() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final trendCard = _buildSalesTrendCard();
        final performanceCard = _buildTopProductsAndPerformanceCard();

        if (constraints.maxWidth >= 960) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 7, child: trendCard),
              const SizedBox(width: 12),
              Expanded(flex: 5, child: performanceCard),
            ],
          );
        }

        return Column(
          children: [
            trendCard,
            const SizedBox(height: 12),
            performanceCard,
          ],
        );
      },
    );
  }

  Widget _buildSalesTrendCard() {
    final hasSales = _trendBuckets.any((b) => b.salesAmount > 0);
    final hovered =
        (_hoveredBucketIndex != null &&
            _hoveredBucketIndex! >= 0 &&
            _hoveredBucketIndex! < _trendBuckets.length)
        ? _trendBuckets[_hoveredBucketIndex!]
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
                    const Text('Sales Trend', style: AppTheme.cardTitleStyle),
                    Text(
                      'Gross sales distribution across $_activePeriodLabel',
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
          const SizedBox(height: 14),
          if (!hasSales)
            const ErpEmptyState(
              icon: Icons.show_chart_rounded,
              title: 'No sales trend data in this period',
              description:
                  'Sales completed during the selected reporting period will appear here.',
            )
          else
            SizedBox(
              height: 224,
              width: double.infinity,
              child: LayoutBuilder(
                builder: (context, box) {
                  const leftAxis = 52.0;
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
                      size: Size(box.maxWidth, 224),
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

  Widget _buildTopProductsAndPerformanceCard() {
    final avgOrderValue = _totalOrders > 0 ? _totalRevenue / _totalOrders : 0.0;
    final grossMarginPct = _totalRevenue > 0
        ? (_grossProfit / _totalRevenue) * 100
        : 0.0;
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
                Icons.analytics_outlined,
                size: 18,
                color: AppColors.secondary,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sales Performance & Top Products',
                      style: AppTheme.cardTitleStyle,
                    ),
                    Text(
                      'Key volume metrics and best-selling items in period.',
                      style: AppTheme.cardSubtitleStyle,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Sales Performance Strip (3 compact metrics)
          Row(
            children: [
              Expanded(
                child: _buildCompactStat(
                  label: 'Units Sold',
                  value: '$_totalUnitsSold',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildCompactStat(
                  label: 'Avg. Order Value',
                  value: DashboardFormatters.currency(avgOrderValue),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildCompactStat(
                  label: 'Gross Margin',
                  value: '${grossMarginPct.toStringAsFixed(1)}%',
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),
          const Text(
            'TOP-SELLING PRODUCTS',
            style: AppTheme.tableHeaderStyle,
          ),
          const SizedBox(height: 8),

          if (_topProducts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No product sales recorded in this period.',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ),
            )
          else
            Column(
              children: [
                for (int i = 0; i < _topProducts.length; i++) ...[
                  _buildTopProductItem(
                    rank: i + 1,
                    item: _topProducts[i],
                    maxRevenue: maxProductRev,
                  ),
                  if (i < _topProducts.length - 1) const SizedBox(height: 10),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildCompactStat({required String label, required String value}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: AppTheme.subtlePanelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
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
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.secondary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildTopProductItem({
    required int rank,
    required _TopProductRow item,
    required double maxRevenue,
  }) {
    final ratio = maxRevenue > 0 ? (item.revenue / maxRevenue).clamp(0.0, 1.0) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SizedBox(
              width: 20,
              child: Text(
                '$rank.',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textMuted,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Expanded(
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
            const SizedBox(width: 8),
            Text(
              '${item.unitsSold} sold',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              DashboardFormatters.currency(item.revenue),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 5,
            backgroundColor: AppColors.surfaceSubtle,
            valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
          ),
        ),
      ],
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
            padding: const EdgeInsets.all(16),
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
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sales Transactions (${_tableSales.length})',
                          style: AppTheme.cardTitleStyle,
                        ),
                        Text(
                          'Completed invoices within $_activePeriodLabel',
                          style: AppTheme.cardSubtitleStyle,
                        ),
                      ],
                    ),
                  ],
                );

                final controls = Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: constraints.maxWidth >= 780 ? 250 : 210,
                      height: 36,
                      child: TextField(
                        controller: _searchController,
                        onChanged: (val) {
                          _searchQuery = val;
                          _applyTableFilters();
                        },
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textPrimary,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Search invoice, customer or item...',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 16,
                            color: AppColors.textMuted,
                          ),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 15,
                                  ),
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _searchController.clear();
                                    _searchQuery = '';
                                    _applyTableFilters();
                                  },
                                )
                              : null,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 145,
                      height: 36,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('rep-pay-$_paymentFilter'),
                        initialValue: _paymentFilter,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 0,
                          ),
                        ),
                        items: const [
                          'All Payments',
                          'Paid',
                          'Partial',
                          'Unpaid',
                        ]
                            .map(
                              (status) => DropdownMenuItem(
                                value: status,
                                child: Text(
                                  status,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            _paymentFilter = val;
                            _applyTableFilters();
                          }
                        },
                      ),
                    ),
                    if (_hasTableFilters)
                      TextButton(
                        onPressed: _clearTableFilters,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 32),
                        ),
                        child: const Text(
                          'Clear',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                );

                if (constraints.maxWidth >= 820) {
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: titleBlock),
                      const SizedBox(width: 12),
                      controls,
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleBlock,
                    const SizedBox(height: 10),
                    controls,
                  ],
                );
              },
            ),
          ),

          const Divider(height: 1, color: AppColors.cardBorder),

          // Empty State or Desktop Table
          if (_periodSales.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: ErpEmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'No sales transactions in this period',
                description:
                    'Create a sale to start tracking revenue, profit and invoice history.',
                actionLabel: 'Create New Sale',
                onAction: () {
                  Navigator.pushNamed(context, '/add_sale').then((_) {
                    if (mounted) _loadReports();
                  });
                },
              ),
            )
          else if (_tableSales.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: ErpEmptyState(
                icon: Icons.search_off_rounded,
                title: 'No matching transactions found',
                description:
                    'Try adjusting your invoice search or payment status filter.',
                actionLabel: 'Clear Filters',
                onAction: _clearTableFilters,
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final tableWidth = constraints.maxWidth < 960
                    ? 960.0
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
                            color: AppColors.surfaceSubtle,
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
                                  'INVOICE NUMBER',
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
                                  'TOTAL AMOUNT',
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
                                flex: 11,
                                child: Text(
                                  'PAYMENT STATUS',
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
        hoverColor: AppColors.surfaceSubtle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              // Invoice Number
              Expanded(
                flex: 14,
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

              // Date
              Expanded(
                flex: 13,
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

              // Customer
              Expanded(
                flex: 16,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    customerName,
                    style: const TextStyle(
                      fontSize: 12.5,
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
                  padding: const EdgeInsets.only(right: 8),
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
                    color: AppColors.textPrimary,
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

              // Payment Status
              Expanded(
                flex: 11,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      status,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: statusFg,
                      ),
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
                      size: 18,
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
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildReportingPeriodBar(),
                  const SizedBox(height: 12),
                  _buildFinancialKpiRow(),
                  const SizedBox(height: 12),
                  _buildInventoryOverviewSection(),
                  const SizedBox(height: 12),
                  _buildSalesAnalyticsSection(),
                  const SizedBox(height: 12),
                  _buildSalesTransactionsSection(),
                ],
              ),
            ),
    );
  }
}

/// Clean custom-painted bar chart for Gross Sales across the selected period.
class _SalesTrendChartPainter extends CustomPainter {
  final List<_TrendBucket> buckets;
  final int? hoveredIndex;

  static const double _leftAxis = 52.0;
  static const double _rightPad = 12.0;
  static const double _topPad = 14.0;
  static const double _bottomAxis = 26.0;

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
      ..color = AppColors.cardBorder
      ..strokeWidth = 1;

    // 4 horizontal gridlines & Y-axis labels
    const tickCount = 4;
    for (int i = 0; i <= tickCount; i++) {
      final ratio = i / tickCount;
      final y = plotBottom - (plotHeight * ratio);
      canvas.drawLine(Offset(plotLeft, y), Offset(plotRight, y), gridPaint);

      final val = yMax * ratio;
      final tp = TextPainter(
        text: TextSpan(
          text: _formatAxisTick(val),
          style: const TextStyle(
            fontSize: 10,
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
    final barWidth = math.min(34.0, math.max(6.0, slotWidth * 0.56));
    final maxLabels = math.max(2, (plotWidth / 58).floor());
    final labelStep = math.max(1, (buckets.length / maxLabels).ceil());

    for (int i = 0; i < buckets.length; i++) {
      final bucket = buckets[i];
      final isHovered = hoveredIndex == i;
      final centerX = plotLeft + (slotWidth * i) + (slotWidth / 2);

      if (isHovered) {
        final hoverBg = Paint()
          ..color = AppColors.surfaceSubtle.withValues(alpha: 0.75);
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
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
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
              fontSize: 10,
              fontWeight: isHovered ? FontWeight.w700 : FontWeight.w500,
              color: isHovered ? AppColors.secondary : AppColors.textMuted,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout(maxWidth: 64);

        final dx = (centerX - tp.width / 2)
            .clamp(plotLeft, math.max(plotLeft, plotRight - tp.width))
            .toDouble();
        tp.paint(canvas, Offset(dx, plotBottom + 6));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SalesTrendChartPainter oldDelegate) {
    return oldDelegate.buckets != buckets ||
        oldDelegate.hoveredIndex != hoveredIndex;
  }
}
