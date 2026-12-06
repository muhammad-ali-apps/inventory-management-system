import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/cart_item_model.dart';
import '../models/dashboard_models.dart';
import '../models/investment_model.dart';
import '../models/purchase_model.dart';
import '../models/sale_model.dart';
import '../models/sale_return_model.dart';
import '../services/invoice_service.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';

class ReportChartPoint {
  final String label;
  final String title;
  final double amount;
  final int ordersCount;

  const ReportChartPoint({
    required this.label,
    required this.title,
    required this.amount,
    required this.ordersCount,
  });
}

class ReportTopProduct {
  final String productName;
  final int unitsSold;
  final double revenue;

  const ReportTopProduct({
    required this.productName,
    required this.unitsSold,
    required this.revenue,
  });
}

class ReportCustomerPayment {
  final String customerName;
  final double amount;
  final String paymentMethod;
  final DateTime paymentDate;
  final String? notes;

  const ReportCustomerPayment({
    required this.customerName,
    required this.amount,
    required this.paymentMethod,
    required this.paymentDate,
    this.notes,
  });
}

class ReportPdfData {
  final String periodLabel;
  final DateTime generatedAt;

  // Financial Summary
  final double totalRevenue;
  final double totalCost;
  final double grossProfit;
  final double totalExpenses;
  final int operatingExpenseCount;
  final double netProfit;
  final int totalOrders;
  final int totalUnitsSold;

  // Current Inventory Snapshot
  final double inventoryCostValue;
  final double inventoryRetailValue;
  final int totalProductsCount;
  final int lowStockCount;

  // Analytics & Activity Records in Period
  final List<ReportChartPoint> trendPoints;
  final List<ReportTopProduct> topProducts;
  final List<Sale> periodSales;
  final List<SaleReturn> periodSaleReturns;
  final List<Purchase> periodPurchases;
  final List<PurchaseReturn> periodPurchaseReturns;
  final List<Investment> periodInvestments;
  final List<ReportCustomerPayment> periodCustomerPayments;

  const ReportPdfData({
    required this.periodLabel,
    required this.generatedAt,
    required this.totalRevenue,
    required this.totalCost,
    required this.grossProfit,
    required this.totalExpenses,
    required this.operatingExpenseCount,
    required this.netProfit,
    required this.totalOrders,
    required this.totalUnitsSold,
    required this.inventoryCostValue,
    required this.inventoryRetailValue,
    required this.totalProductsCount,
    required this.lowStockCount,
    required this.trendPoints,
    required this.topProducts,
    required this.periodSales,
    required this.periodSaleReturns,
    required this.periodPurchases,
    required this.periodPurchaseReturns,
    required this.periodInvestments,
    required this.periodCustomerPayments,
  });
}

class _StockLine {
  final DateTime date;
  final String party;
  final String tag;
  final String itemName;
  final int quantity;
  final double amount;

  const _StockLine({
    required this.date,
    required this.party,
    required this.tag,
    required this.itemName,
    required this.quantity,
    required this.amount,
  });
}

class _ActivityLine {
  final DateTime date;
  final String type;
  final PdfColor badgeFg;
  final PdfColor badgeBg;
  final String party;
  final String details;
  final String amountText;
  final PdfColor amountColor;

  const _ActivityLine({
    required this.date,
    required this.type,
    required this.badgeFg,
    required this.badgeBg,
    required this.party,
    required this.details,
    required this.amountText,
    required this.amountColor,
  });
}

/// Generates a simple, clean, easy-to-read A4 Business Report PDF suitable for
/// non-technical shop owners to view in a browser or download and share.
class ReportPdfService {
  static final DateFormat _dateTimeFmt = DateFormat('dd MMM yyyy, hh:mm a');
  static final DateFormat _shortDateFmt = DateFormat('dd MMM yyyy');
  static final DateFormat _timeFmt = DateFormat('hh:mm a');

  // Clean light-first color palette
  static final PdfColor _navy = PdfColor.fromHex('#0B1728');
  static final PdfColor _primary = PdfColor.fromHex('#2563EB');
  static final PdfColor _primaryDark = PdfColor.fromHex('#1D4ED8');
  static final PdfColor _primaryLight = PdfColor.fromHex('#EFF6FF');
  static final PdfColor _textPrimary = PdfColor.fromHex('#0F172A');
  static final PdfColor _textSecondary = PdfColor.fromHex('#475569');
  static final PdfColor _textMuted = PdfColor.fromHex('#64748B');
  static final PdfColor _border = PdfColor.fromHex('#E2E8F0');
  static final PdfColor _borderStrong = PdfColor.fromHex('#CBD5E1');
  static final PdfColor _bgSubtle = PdfColor.fromHex('#F8FAFC');
  static final PdfColor _bgHeader = PdfColor.fromHex('#F1F5F9');
  static final PdfColor _success = PdfColor.fromHex('#059669');
  static final PdfColor _successLight = PdfColor.fromHex('#ECFDF5');
  static final PdfColor _warning = PdfColor.fromHex('#D97706');
  static final PdfColor _warningLight = PdfColor.fromHex('#FFFBEB');
  static final PdfColor _danger = PdfColor.fromHex('#E11D48');
  static final PdfColor _dangerLight = PdfColor.fromHex('#FFF1F2');
  static final PdfColor _info = PdfColor.fromHex('#0284C7');
  static final PdfColor _infoLight = PdfColor.fromHex('#F0F9FF');

  static String _safe(String text) {
    return text
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('•', '|')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('\u00A0', ' ');
  }

  static String _currency(double value) =>
      _safe(DashboardFormatters.currency(value));

  static String _paymentStatus(Sale sale) {
    if (sale.dueAmount <= 0) return 'Paid';
    if (sale.paidAmount > 0) return 'Partial';
    return 'Unpaid';
  }

  static String _purchasePaymentStatus(Purchase po) {
    if (po.dueAmount <= 0) return 'Paid';
    if (po.paidAmount > 0) return 'Partial';
    return 'Unpaid';
  }

  static String _formatAxisTick(double v) {
    if (v <= 0) return '0';
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
    if (v >= 1000) {
      final k = v / 1000;
      return k >= 10 ? '${k.toStringAsFixed(0)}k' : '${k.toStringAsFixed(1)}k';
    }
    return v.toStringAsFixed(0);
  }

  static String _formatSaleItems(Sale sale) {
    final items = sale.cartItems;
    if (items.isNotEmpty) {
      return items
          .map((item) => '${_safe(item.displayName)} x${item.quantity}')
          .join(', ');
    }
    return '${_safe(sale.productName)} x${sale.quantity}';
  }

  static List<PurchaseItem> _decodePurchaseReturnItems(String? jsonStr) {
    if (jsonStr == null || jsonStr.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map((m) => PurchaseItem.fromMap(m))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<Uint8List> generateReportPdf(ReportPdfData data) async {
    final pdf = pw.Document();
    final profile = ShopProfileService();
    final shopName = _safe(profile.shopName);
    final shopAddress = _safe(profile.shopAddress);
    final shopPhone = _safe(profile.shopPhone);
    final logoBytes = profile.logoBytes;
    final safePeriod = _safe(data.periodLabel);

    final stockInLines = _buildStockInLines(data);
    final stockOutLines = _buildStockOutLines(data);
    final totalStockIn = stockInLines.fold<int>(0, (s, e) => s + e.quantity);
    final totalStockOut = stockOutLines.fold<int>(0, (s, e) => s + e.quantity);
    final activities = _buildActivities(data);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        maxPages: 100,
        margin: const pw.EdgeInsets.fromLTRB(30, 28, 30, 36),
        footer: (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 10),
          padding: const pw.EdgeInsets.only(top: 6),
          decoration: pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: _border, width: 0.8)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                '$shopName  -  $safePeriod',
                style: pw.TextStyle(fontSize: 8, color: _textMuted),
              ),
              pw.Text(
                'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  color: _textSecondary,
                ),
              ),
            ],
          ),
        ),
        build: (pw.Context ctx) {
          return <pw.Widget>[
            // Clean Shop Header
            _buildHeader(
              shopName: shopName,
              shopAddress: shopAddress,
              shopPhone: shopPhone,
              logoBytes: logoBytes,
              initials: _safe(profile.initials),
              periodLabel: safePeriod,
              generatedAt: data.generatedAt,
            ),
            pw.SizedBox(height: 18),

            // 1. Business Overview
            _buildSectionTitle('1. Business Summary'),
            pw.SizedBox(height: 8),
            _buildOverviewCards(data),
            pw.SizedBox(height: 10),
            _buildPaymentSummaryBar(data),
            pw.SizedBox(height: 18),

            // 2. Sales Progress Chart + Top Items
            _buildSectionTitle('2. Sales Progress Chart'),
            pw.SizedBox(height: 8),
            _buildSalesChart(data.trendPoints, safePeriod),
            if (data.topProducts.isNotEmpty) ...[
              pw.SizedBox(height: 12),
              _buildSubTitle('Best-Selling Items'),
              pw.SizedBox(height: 6),
              _buildTopProductsTable(data.topProducts),
            ],
            pw.SizedBox(height: 18),

            // 3. Sales & Customer Payment Details
            _buildSectionTitle(
              '3. Sales Details (${data.periodSales.length} Bill${data.periodSales.length == 1 ? '' : 's'})',
            ),
            pw.SizedBox(height: 8),
            if (data.periodSales.isEmpty)
              _buildEmptyBox('No sales were recorded during this period.')
            else
              _buildSalesTable(data.periodSales),
            pw.SizedBox(height: 18),

            // 4. Stock Summary (Stock In & Stock Out)
            _buildSectionTitle('4. Stock Summary (Stock In & Stock Out)'),
            pw.SizedBox(height: 8),
            _buildStockSummaryBoxes(
              data: data,
              totalStockIn: totalStockIn,
              totalStockOut: totalStockOut,
            ),
            pw.SizedBox(height: 12),
            _buildSubTitle('Stock Came In (+$totalStockIn units)'),
            pw.SizedBox(height: 6),
            if (stockInLines.isEmpty)
              _buildEmptyBox('No stock came in during this period.')
            else
              _buildStockTable(stockInLines, isStockIn: true),
            pw.SizedBox(height: 12),
            _buildSubTitle('Stock Went Out (-$totalStockOut units)'),
            pw.SizedBox(height: 6),
            if (stockOutLines.isEmpty)
              _buildEmptyBox('No stock went out during this period.')
            else
              _buildStockTable(stockOutLines, isStockIn: false),
            pw.SizedBox(height: 18),

            // 5. All Business Activities
            _buildSectionTitle(
              '5. All Business Activity (${activities.length})',
            ),
            pw.SizedBox(height: 8),
            if (activities.isEmpty)
              _buildEmptyBox('No business activity recorded during this period.')
            else
              _buildActivityTable(activities),
          ];
        },
      ),
    );

    return pdf.save();
  }

  // ---------------------------------------------------------------------------
  // Header & Section Titles
  // ---------------------------------------------------------------------------

  pw.Widget _buildHeader({
    required String shopName,
    required String shopAddress,
    required String shopPhone,
    required Uint8List? logoBytes,
    required String initials,
    required String periodLabel,
    required DateTime generatedAt,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 12),
      decoration: pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _navy, width: 1.5)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Expanded(
            flex: 6,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (logoBytes != null && logoBytes.isNotEmpty)
                  pw.Container(
                    width: 40,
                    height: 40,
                    decoration: pw.BoxDecoration(
                      borderRadius: pw.BorderRadius.circular(6),
                      border: pw.Border.all(color: _border),
                    ),
                    child: pw.ClipRRect(
                      horizontalRadius: 6,
                      verticalRadius: 6,
                      child: pw.Image(
                        pw.MemoryImage(logoBytes),
                        fit: pw.BoxFit.contain,
                      ),
                    ),
                  )
                else
                  pw.Container(
                    width: 38,
                    height: 38,
                    alignment: pw.Alignment.center,
                    decoration: pw.BoxDecoration(
                      color: _navy,
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Text(
                      initials.isNotEmpty ? initials : 'SM',
                      style: pw.TextStyle(
                        fontSize: 13,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.white,
                      ),
                    ),
                  ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        shopName,
                        style: pw.TextStyle(
                          fontSize: 16,
                          fontWeight: pw.FontWeight.bold,
                          color: _navy,
                        ),
                      ),
                      if (shopAddress.isNotEmpty)
                        pw.Text(
                          shopAddress,
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            color: _textSecondary,
                          ),
                        ),
                      if (shopPhone.isNotEmpty)
                        pw.Text(
                          'Phone: $shopPhone',
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            color: _textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 12),
          pw.Expanded(
            flex: 5,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'SHOP BUSINESS REPORT',
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                    color: _primary,
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Text(
                  'Period: $periodLabel',
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: _navy,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  'Date: ${_dateTimeFmt.format(generatedAt)}',
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(fontSize: 8, color: _textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildSectionTitle(String title) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: pw.BoxDecoration(
        color: _bgHeader,
        border: pw.Border(
          left: pw.BorderSide(color: _primary, width: 3),
        ),
      ),
      child: pw.Text(
        _safe(title),
        style: pw.TextStyle(
          fontSize: 10.5,
          fontWeight: pw.FontWeight.bold,
          color: _navy,
        ),
      ),
    );
  }

  pw.Widget _buildSubTitle(String title) {
    return pw.Text(
      _safe(title),
      style: pw.TextStyle(
        fontSize: 9.5,
        fontWeight: pw.FontWeight.bold,
        color: _navy,
      ),
    );
  }

  pw.Widget _buildEmptyBox(String text) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: pw.BoxDecoration(
        color: _bgSubtle,
        borderRadius: pw.BorderRadius.circular(5),
        border: pw.Border.all(color: _border, width: 0.7),
      ),
      child: pw.Text(
        _safe(text),
        style: pw.TextStyle(fontSize: 8.5, color: _textMuted),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 1. Business Overview & Simple Payment Summary
  // ---------------------------------------------------------------------------

  pw.Widget _buildOverviewCards(ReportPdfData data) {
    return pw.Row(
      children: [
        pw.Expanded(
          child: _buildSimpleCard(
            title: 'Total Sales',
            value: _currency(data.totalRevenue),
            note: '${data.totalOrders} bills  |  ${data.totalUnitsSold} items',
            valueColor: _navy,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _buildSimpleCard(
            title: 'Item Cost',
            value: _currency(data.totalCost),
            note: 'Sales Profit: ${_currency(data.grossProfit)}',
            valueColor: _navy,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _buildSimpleCard(
            title: 'Shop Expenses',
            value: _currency(data.totalExpenses),
            note: '${data.operatingExpenseCount} expense record(s)',
            valueColor: _navy,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _buildSimpleCard(
            title: 'Net Profit',
            value: _currency(data.netProfit),
            note: data.netProfit >= 0 ? 'After cost & expenses' : 'Net loss',
            valueColor: data.netProfit >= 0 ? _success : _danger,
          ),
        ),
      ],
    );
  }

  pw.Widget _buildSimpleCard({
    required String title,
    required String value,
    required String note,
    required PdfColor valueColor,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _border, width: 0.8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            _safe(title),
            style: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: _textSecondary,
            ),
          ),
          pw.SizedBox(height: 5),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 12.5,
              fontWeight: pw.FontWeight.bold,
              color: valueColor,
            ),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            _safe(note),
            style: pw.TextStyle(fontSize: 7.5, color: _textMuted),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildPaymentSummaryBar(ReportPdfData data) {
    int paidCount = 0;
    int partialCount = 0;
    int unpaidCount = 0;
    double received = 0;
    double due = 0;

    for (final s in data.periodSales) {
      received += s.paidAmount;
      due += s.dueAmount;
      final st = _paymentStatus(s);
      if (st == 'Paid') {
        paidCount++;
      } else if (st == 'Partial') {
        partialCount++;
      } else {
        unpaidCount++;
      }
    }

    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: pw.BoxDecoration(
        color: _bgSubtle,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _border, width: 0.7),
      ),
      child: pw.Row(
        children: [
          pw.Expanded(
            child: _buildStatPair('Paid Bills', '$paidCount', _success),
          ),
          pw.Expanded(
            child: _buildStatPair('Partial Bills', '$partialCount', _warning),
          ),
          pw.Expanded(
            child: _buildStatPair('Unpaid Bills', '$unpaidCount', _danger),
          ),
          pw.Expanded(
            child: _buildStatPair(
              'Amount Received',
              _currency(received),
              _navy,
            ),
          ),
          pw.Expanded(
            child: _buildStatPair(
              'Remaining Due',
              _currency(due),
              due > 0 ? _danger : _textMuted,
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildStatPair(String label, String value, PdfColor color) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          _safe(label),
          style: pw.TextStyle(fontSize: 7.5, color: _textSecondary),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          _safe(value),
          style: pw.TextStyle(
            fontSize: 9.5,
            fontWeight: pw.FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 2. Simple Sales Progress Bar Chart & Best-Selling Items
  // ---------------------------------------------------------------------------

  pw.Widget _buildSalesChart(List<ReportChartPoint> points, String periodLabel) {
    final hasSales = points.any((p) => p.amount > 0);
    if (points.isEmpty || !hasSales) {
      return _buildEmptyBox(
        'No sales chart data available for $periodLabel.',
      );
    }

    double maxVal = 0;
    int peakIndex = 0;
    for (int i = 0; i < points.length; i++) {
      if (points[i].amount > maxVal) {
        maxVal = points[i].amount;
        peakIndex = i;
      }
    }
    final yMax = maxVal <= 0 ? 100.0 : maxVal * 1.18;
    const double plotHeight = 128.0;
    final bool showAllLabels = points.length <= 12;
    final int labelStep = math.max(1, (points.length / 9).ceil());
    final peak = points[peakIndex];

    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _border, width: 0.8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Sales by Date (${AppStrings.currency})',
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                  color: _navy,
                ),
              ),
              pw.Text(
                'Highest Day: ${_currency(peak.amount)} on ${_safe(peak.label)}',
                style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  color: _primaryDark,
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              // Y-Axis Labels
              pw.SizedBox(
                width: 40,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.SizedBox(
                      height: plotHeight,
                      child: pw.Column(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          for (int t = 4; t >= 0; t--)
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(right: 6),
                              child: pw.Text(
                                _formatAxisTick(yMax * (t / 4)),
                                style: pw.TextStyle(
                                  fontSize: 7,
                                  color: _textMuted,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    pw.SizedBox(height: 16),
                  ],
                ),
              ),
              // Chart Grid + Bars + X-Axis
              pw.Expanded(
                child: pw.Column(
                  children: [
                    pw.SizedBox(
                      height: plotHeight,
                      child: pw.Stack(
                        alignment: pw.Alignment.bottomLeft,
                        children: [
                          pw.Positioned.fill(
                            child: pw.Column(
                              mainAxisAlignment:
                                  pw.MainAxisAlignment.spaceBetween,
                              children: [
                                for (int g = 0; g < 5; g++)
                                  pw.Container(
                                    height: g == 4 ? 1.0 : 0.5,
                                    color: g == 4 ? _borderStrong : _border,
                                  ),
                              ],
                            ),
                          ),
                          pw.Positioned.fill(
                            child: pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: pw.Row(
                                crossAxisAlignment: pw.CrossAxisAlignment.end,
                                children: [
                                  for (int i = 0; i < points.length; i++)
                                    pw.Expanded(
                                      child: _buildChartBar(
                                        point: points[i],
                                        yMax: yMax,
                                        plotHeight: plotHeight,
                                        isPeak: i == peakIndex,
                                        showValue:
                                            showAllLabels || i == peakIndex,
                                        compact: points.length > 16,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    pw.SizedBox(height: 5),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4),
                      child: pw.Row(
                        children: [
                          for (int i = 0; i < points.length; i++)
                            pw.Expanded(
                              child: pw.Center(
                                child:
                                    (i % labelStep == 0 ||
                                        i == points.length - 1)
                                    ? pw.Text(
                                        _safe(points[i].label),
                                        style: pw.TextStyle(
                                          fontSize: points.length > 14
                                              ? 6.2
                                              : 7,
                                          fontWeight: i == peakIndex
                                              ? pw.FontWeight.bold
                                              : pw.FontWeight.normal,
                                          color: i == peakIndex
                                              ? _navy
                                              : _textMuted,
                                        ),
                                        maxLines: 1,
                                      )
                                    : pw.SizedBox(),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildChartBar({
    required ReportChartPoint point,
    required double yMax,
    required double plotHeight,
    required bool isPeak,
    required bool showValue,
    required bool compact,
  }) {
    final double usable = plotHeight - 16;
    final double barHeight = point.amount > 0
        ? math.max(4.0, (point.amount / yMax) * usable)
        : 0.0;

    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(horizontal: compact ? 1.0 : 3.0),
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.end,
        children: [
          if (point.amount > 0 && showValue) ...[
            pw.Text(
              _formatAxisTick(point.amount),
              style: pw.TextStyle(
                fontSize: 6.5,
                fontWeight: isPeak ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: isPeak ? _navy : _textSecondary,
              ),
              maxLines: 1,
            ),
            pw.SizedBox(height: 2),
          ],
          if (barHeight > 0)
            pw.Container(
              width: compact ? 7 : 18,
              height: barHeight,
              decoration: pw.BoxDecoration(
                color: isPeak ? _navy : _primary,
                borderRadius: const pw.BorderRadius.only(
                  topLeft: pw.Radius.circular(3),
                  topRight: pw.Radius.circular(3),
                ),
              ),
            )
          else
            pw.SizedBox(height: 1),
        ],
      ),
    );
  }

  pw.Widget _buildTopProductsTable(List<ReportTopProduct> products) {
    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.6),
      columnWidths: const {
        0: pw.FixedColumnWidth(28),
        1: pw.FlexColumnWidth(4.5),
        2: pw.FlexColumnWidth(1.3),
        3: pw.FlexColumnWidth(1.8),
      },
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _bgHeader),
          children: [
            _th('#'),
            _th('Product Name'),
            _th('Qty Sold', align: pw.TextAlign.right),
            _th('Total Sales', align: pw.TextAlign.right),
          ],
        ),
        for (int i = 0; i < products.length; i++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: i.isOdd ? _bgSubtle : PdfColors.white,
            ),
            children: [
              _td('${i + 1}', bold: true),
              _td(_safe(products[i].productName), bold: true),
              _td('${products[i].unitsSold}', align: pw.TextAlign.right),
              _td(
                _currency(products[i].revenue),
                align: pw.TextAlign.right,
                bold: true,
                color: _navy,
              ),
            ],
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 3. Sales Details Table (Clean 6 Columns)
  // ---------------------------------------------------------------------------

  pw.Widget _buildSalesTable(List<Sale> sales) {
    double sumTotal = 0;
    double sumPaid = 0;
    double sumDue = 0;
    for (final s in sales) {
      sumTotal += s.totalAmount;
      sumPaid += s.paidAmount;
      sumDue += s.dueAmount;
    }

    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.6),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.65),
        1: pw.FlexColumnWidth(1.8),
        2: pw.FlexColumnWidth(2.75),
        3: pw.FlexColumnWidth(1.25),
        4: pw.FlexColumnWidth(1.5),
        5: pw.FlexColumnWidth(1.25),
      },
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _navy),
          children: [
            _th('Bill # & Date', lightText: true),
            _th('Customer', lightText: true),
            _th('Items Sold', lightText: true),
            _th('Total', align: pw.TextAlign.right, lightText: true),
            _th('Paid / Due', align: pw.TextAlign.right, lightText: true),
            _th('Status', align: pw.TextAlign.center, lightText: true),
          ],
        ),
        for (int i = 0; i < sales.length; i++)
          _buildSaleRow(sales[i], isAlternate: i.isOdd),
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _bgHeader),
          children: [
            _td('TOTAL', bold: true, color: _navy),
            _td('${sales.length} bill(s)', color: _textSecondary),
            _td(''),
            _td(
              _currency(sumTotal),
              align: pw.TextAlign.right,
              bold: true,
              color: _navy,
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 5,
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'Paid: ${_currency(sumPaid)}',
                    style: pw.TextStyle(
                      fontSize: 7.5,
                      fontWeight: pw.FontWeight.bold,
                      color: _success,
                    ),
                  ),
                  if (sumDue > 0)
                    pw.Text(
                      'Due: ${_currency(sumDue)}',
                      style: pw.TextStyle(
                        fontSize: 7.5,
                        fontWeight: pw.FontWeight.bold,
                        color: _danger,
                      ),
                    ),
                ],
              ),
            ),
            _td(''),
          ],
        ),
      ],
    );
  }

  pw.TableRow _buildSaleRow(Sale sale, {required bool isAlternate}) {
    final invNo = _safe(InvoiceService.getInvoiceNumber(sale));
    final customerName = (sale.customerName?.trim().isNotEmpty == true)
        ? _safe(sale.customerName!.trim())
        : 'Walk-in Customer';
    final phone = (sale.customerPhone?.trim().isNotEmpty == true)
        ? _safe(sale.customerPhone!.trim())
        : null;
    final status = _paymentStatus(sale);

    final PdfColor fg;
    final PdfColor bg;
    if (status == 'Paid') {
      fg = _success;
      bg = _successLight;
    } else if (status == 'Partial') {
      fg = _warning;
      bg = _warningLight;
    } else {
      fg = _danger;
      bg = _dangerLight;
    }

    return pw.TableRow(
      decoration: pw.BoxDecoration(
        color: isAlternate ? _bgSubtle : PdfColors.white,
      ),
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5.5),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                invNo,
                style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  color: _navy,
                ),
              ),
              pw.SizedBox(height: 1),
              pw.Text(
                '${_shortDateFmt.format(sale.saleDate)}, ${_timeFmt.format(sale.saleDate)}',
                style: pw.TextStyle(fontSize: 7, color: _textMuted),
              ),
            ],
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5.5),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                customerName,
                style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  color: _textPrimary,
                ),
              ),
              if (phone != null) ...[
                pw.SizedBox(height: 1),
                pw.Text(
                  phone,
                  style: pw.TextStyle(fontSize: 7, color: _textMuted),
                ),
              ],
            ],
          ),
        ),
        _td(_formatSaleItems(sale)),
        _td(
          _currency(sale.totalAmount),
          align: pw.TextAlign.right,
          bold: true,
          color: _navy,
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5.5),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                'Paid: ${_currency(sale.paidAmount)}',
                style: pw.TextStyle(fontSize: 7.5, color: _textSecondary),
              ),
              if (sale.dueAmount > 0) ...[
                pw.SizedBox(height: 1),
                pw.Text(
                  'Due: ${_currency(sale.dueAmount)}',
                  style: pw.TextStyle(
                    fontSize: 7.5,
                    fontWeight: pw.FontWeight.bold,
                    color: _danger,
                  ),
                ),
              ],
            ],
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5.5),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              _badge(status, fg: fg, bg: bg),
              pw.SizedBox(height: 2),
              pw.Text(
                _safe(sale.paymentMethod),
                style: pw.TextStyle(fontSize: 7, color: _textMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Stock Summary (Stock Came In & Stock Went Out)
  // ---------------------------------------------------------------------------

  List<_StockLine> _buildStockInLines(ReportPdfData data) {
    final lines = <_StockLine>[];

    for (final po in data.periodPurchases) {
      if (po.items.isNotEmpty) {
        for (final item in po.items) {
          lines.add(
            _StockLine(
              date: po.purchaseDate,
              party: _safe(po.supplierName),
              tag: 'Purchase (${_safe(po.invoiceNo)})',
              itemName: _safe(item.displayName),
              quantity: item.quantity,
              amount: item.subtotal > 0
                  ? item.subtotal
                  : (item.costPrice * item.quantity),
            ),
          );
        }
      } else {
        lines.add(
          _StockLine(
            date: po.purchaseDate,
            party: _safe(po.supplierName),
            tag: 'Purchase (${_safe(po.invoiceNo)})',
            itemName: 'Stock Purchase',
            quantity: 0,
            amount: po.totalAmount,
          ),
        );
      }
    }

    for (final ret in data.periodSaleReturns) {
      final items = CartItem.decodeList(ret.itemsJson);
      if (items.isNotEmpty) {
        for (final item in items) {
          lines.add(
            _StockLine(
              date: ret.returnDate,
              party: _safe(ret.customerName),
              tag: 'Customer Return (${_safe(ret.invoiceNo)})',
              itemName: _safe(item.displayName),
              quantity: item.quantity,
              amount: item.subtotal,
            ),
          );
        }
      } else {
        lines.add(
          _StockLine(
            date: ret.returnDate,
            party: _safe(ret.customerName),
            tag: 'Customer Return (${_safe(ret.invoiceNo)})',
            itemName: 'Returned Item',
            quantity: 1,
            amount: ret.totalRefund,
          ),
        );
      }
    }

    lines.sort((a, b) => b.date.compareTo(a.date));
    return lines;
  }

  List<_StockLine> _buildStockOutLines(ReportPdfData data) {
    final lines = <_StockLine>[];

    for (final sale in data.periodSales) {
      final invNo = _safe(InvoiceService.getInvoiceNumber(sale));
      final customer = (sale.customerName?.trim().isNotEmpty == true)
          ? _safe(sale.customerName!.trim())
          : 'Walk-in Customer';
      final items = sale.cartItems;
      if (items.isNotEmpty) {
        for (final item in items) {
          lines.add(
            _StockLine(
              date: sale.saleDate,
              party: customer,
              tag: 'Sold ($invNo)',
              itemName: _safe(item.displayName),
              quantity: item.quantity,
              amount: item.subtotal,
            ),
          );
        }
      } else {
        lines.add(
          _StockLine(
            date: sale.saleDate,
            party: customer,
            tag: 'Sold ($invNo)',
            itemName: _safe(sale.productName),
            quantity: sale.quantity,
            amount: sale.totalAmount,
          ),
        );
      }
    }

    for (final ret in data.periodPurchaseReturns) {
      final items = _decodePurchaseReturnItems(ret.itemsJson);
      if (items.isNotEmpty) {
        for (final item in items) {
          lines.add(
            _StockLine(
              date: ret.returnDate,
              party: _safe(ret.supplierName),
              tag: 'Returned to Supplier',
              itemName: _safe(item.displayName),
              quantity: item.quantity,
              amount: item.subtotal > 0
                  ? item.subtotal
                  : (item.costPrice * item.quantity),
            ),
          );
        }
      } else {
        lines.add(
          _StockLine(
            date: ret.returnDate,
            party: _safe(ret.supplierName),
            tag: 'Returned to Supplier',
            itemName: 'Returned Stock',
            quantity: 1,
            amount: ret.totalAmount,
          ),
        );
      }
    }

    lines.sort((a, b) => b.date.compareTo(a.date));
    return lines;
  }

  pw.Widget _buildStockSummaryBoxes({
    required ReportPdfData data,
    required int totalStockIn,
    required int totalStockOut,
  }) {
    return pw.Row(
      children: [
        pw.Expanded(
          child: _buildSimpleCard(
            title: 'Stock Came In',
            value: '+$totalStockIn units',
            note: 'Purchases & customer returns',
            valueColor: _success,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _buildSimpleCard(
            title: 'Stock Went Out',
            value: '-$totalStockOut units',
            note: 'Sales & supplier returns',
            valueColor: _danger,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _buildSimpleCard(
            title: 'Current Stock Value',
            value: _currency(data.inventoryCostValue),
            note: 'Est. Selling: ${_currency(data.inventoryRetailValue)}',
            valueColor: _navy,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _buildSimpleCard(
            title: 'Products in Shop',
            value: '${data.totalProductsCount}',
            note: data.lowStockCount > 0
                ? '${data.lowStockCount} item(s) low on stock'
                : 'All stock levels healthy',
            valueColor: data.lowStockCount > 0 ? _warning : _success,
          ),
        ),
      ],
    );
  }

  pw.Widget _buildStockTable(
    List<_StockLine> lines, {
    required bool isStockIn,
  }) {
    final totalQty = lines.fold<int>(0, (s, e) => s + e.quantity);
    final totalAmt = lines.fold<double>(0.0, (s, e) => s + e.amount);

    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.6),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.4),
        1: pw.FlexColumnWidth(2.3),
        2: pw.FlexColumnWidth(2.8),
        3: pw.FlexColumnWidth(0.95),
        4: pw.FlexColumnWidth(1.4),
      },
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _bgHeader),
          children: [
            _th('Date'),
            _th(isStockIn ? 'Received From' : 'Given To'),
            _th('Product Name'),
            _th('Qty', align: pw.TextAlign.right),
            _th('Amount', align: pw.TextAlign.right),
          ],
        ),
        for (int i = 0; i < lines.length; i++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: i.isOdd ? _bgSubtle : PdfColors.white,
            ),
            children: [
              _td(_shortDateFmt.format(lines[i].date)),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 5,
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      lines[i].party,
                      style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                        color: _textPrimary,
                      ),
                    ),
                    pw.Text(
                      lines[i].tag,
                      style: pw.TextStyle(fontSize: 7, color: _textMuted),
                    ),
                  ],
                ),
              ),
              _td(lines[i].itemName, bold: true),
              _td(
                '${isStockIn ? '+' : '-'}${lines[i].quantity}',
                align: pw.TextAlign.right,
                bold: true,
                color: isStockIn ? _success : _danger,
              ),
              _td(_currency(lines[i].amount), align: pw.TextAlign.right),
            ],
          ),
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _bgHeader),
          children: [
            _td('TOTAL', bold: true, color: _navy),
            _td('${lines.length} entry(s)', color: _textSecondary),
            _td(''),
            _td(
              '${isStockIn ? '+' : '-'}$totalQty',
              align: pw.TextAlign.right,
              bold: true,
              color: isStockIn ? _success : _danger,
            ),
            _td(
              _currency(totalAmt),
              align: pw.TextAlign.right,
              bold: true,
              color: _navy,
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 5. All Business Activities (Simple Chronological Log)
  // ---------------------------------------------------------------------------

  List<_ActivityLine> _buildActivities(ReportPdfData data) {
    final list = <_ActivityLine>[];

    for (final s in data.periodSales) {
      final invNo = _safe(InvoiceService.getInvoiceNumber(s));
      final customer = (s.customerName?.trim().isNotEmpty == true)
          ? _safe(s.customerName!.trim())
          : 'Walk-in Customer';
      final st = _paymentStatus(s);
      list.add(
        _ActivityLine(
          date: s.saleDate,
          type: 'Sale',
          badgeFg: _success,
          badgeBg: _successLight,
          party: customer,
          details: '$invNo - ${_formatSaleItems(s)} ($st)',
          amountText: '+${_currency(s.totalAmount)}',
          amountColor: _success,
        ),
      );
    }

    for (final r in data.periodSaleReturns) {
      list.add(
        _ActivityLine(
          date: r.returnDate,
          type: 'Sale Return',
          badgeFg: _danger,
          badgeBg: _dangerLight,
          party: _safe(r.customerName),
          details:
              '${_safe(r.invoiceNo)} - Refunded & stock restocked'
              '${r.reason?.trim().isNotEmpty == true ? ' (${_safe(r.reason!.trim())})' : ''}',
          amountText: '-${_currency(r.totalRefund)}',
          amountColor: _danger,
        ),
      );
    }

    for (final po in data.periodPurchases) {
      final items = po.items
          .map((i) => '${_safe(i.productName)} x${i.quantity}')
          .join(', ');
      final st = _purchasePaymentStatus(po);
      list.add(
        _ActivityLine(
          date: po.purchaseDate,
          type: 'Stock In',
          badgeFg: _primaryDark,
          badgeBg: _primaryLight,
          party: _safe(po.supplierName),
          details:
              '${_safe(po.invoiceNo)} - ${items.isNotEmpty ? items : 'Stock purchase'} ($st)',
          amountText: '-${_currency(po.totalAmount)}',
          amountColor: _navy,
        ),
      );
    }

    for (final pr in data.periodPurchaseReturns) {
      list.add(
        _ActivityLine(
          date: pr.returnDate,
          type: 'Stock Return',
          badgeFg: _warning,
          badgeBg: _warningLight,
          party: _safe(pr.supplierName),
          details:
              'Returned stock to supplier'
              '${pr.reason?.trim().isNotEmpty == true ? ' (${_safe(pr.reason!.trim())})' : ''}',
          amountText: _currency(pr.totalAmount),
          amountColor: _warning,
        ),
      );
    }

    for (final pay in data.periodCustomerPayments) {
      list.add(
        _ActivityLine(
          date: pay.paymentDate,
          type: 'Payment In',
          badgeFg: _info,
          badgeBg: _infoLight,
          party: _safe(pay.customerName),
          details:
              'Balance received via ${_safe(pay.paymentMethod)}'
              '${pay.notes?.trim().isNotEmpty == true ? ' - ${_safe(pay.notes!.trim())}' : ''}',
          amountText: '+${_currency(pay.amount)}',
          amountColor: _info,
        ),
      );
    }

    for (final inv in data.periodInvestments) {
      if (inv.type == 'expense') {
        list.add(
          _ActivityLine(
            date: inv.date,
            type: 'Expense',
            badgeFg: _warning,
            badgeBg: _warningLight,
            party: 'Shop Expense',
            details:
                '${_safe(inv.description)}'
                '${inv.notes?.trim().isNotEmpty == true ? ' - ${_safe(inv.notes!.trim())}' : ''}',
            amountText: '-${_currency(inv.amount)}',
            amountColor: _danger,
          ),
        );
      } else if (inv.type == 'other') {
        list.add(
          _ActivityLine(
            date: inv.date,
            type: 'Owner Cash',
            badgeFg: _primaryDark,
            badgeBg: _primaryLight,
            party: 'Owner Investment',
            details:
                '${_safe(inv.description)}'
                '${inv.notes?.trim().isNotEmpty == true ? ' - ${_safe(inv.notes!.trim())}' : ''}',
            amountText: '+${_currency(inv.amount)}',
            amountColor: _primaryDark,
          ),
        );
      }
    }

    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  pw.Widget _buildActivityTable(List<_ActivityLine> activities) {
    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.6),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.5),
        1: pw.FlexColumnWidth(1.25),
        2: pw.FlexColumnWidth(1.85),
        3: pw.FlexColumnWidth(3.3),
        4: pw.FlexColumnWidth(1.3),
      },
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _navy),
          children: [
            _th('Date', lightText: true),
            _th('Type', align: pw.TextAlign.center, lightText: true),
            _th('Person / Party', lightText: true),
            _th('Details', lightText: true),
            _th('Amount', align: pw.TextAlign.right, lightText: true),
          ],
        ),
        for (int i = 0; i < activities.length; i++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: i.isOdd ? _bgSubtle : PdfColors.white,
            ),
            children: [
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 5,
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      _shortDateFmt.format(activities[i].date),
                      style: pw.TextStyle(fontSize: 7.5, color: _textPrimary),
                    ),
                    pw.Text(
                      _timeFmt.format(activities[i].date),
                      style: pw.TextStyle(fontSize: 6.8, color: _textMuted),
                    ),
                  ],
                ),
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 5,
                ),
                child: pw.Center(
                  child: _badge(
                    activities[i].type,
                    fg: activities[i].badgeFg,
                    bg: activities[i].badgeBg,
                  ),
                ),
              ),
              _td(activities[i].party, bold: true),
              _td(activities[i].details),
              _td(
                activities[i].amountText,
                align: pw.TextAlign.right,
                bold: true,
                color: activities[i].amountColor,
              ),
            ],
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Shared Table Cells & Badges
  // ---------------------------------------------------------------------------

  pw.Widget _th(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool lightText = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6.5),
      child: pw.Text(
        _safe(text),
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
          color: lightText ? PdfColors.white : _navy,
        ),
      ),
    );
  }

  pw.Widget _td(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool bold = false,
    PdfColor? color,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5.5),
      child: pw.Text(
        _safe(text),
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color ?? _textPrimary,
        ),
      ),
    );
  }

  pw.Widget _badge(
    String label, {
    required PdfColor fg,
    required PdfColor bg,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: pw.BoxDecoration(
        color: bg,
        borderRadius: pw.BorderRadius.circular(3),
      ),
      child: pw.Text(
        _safe(label),
        style: pw.TextStyle(
          fontSize: 7,
          fontWeight: pw.FontWeight.bold,
          color: fg,
        ),
      ),
    );
  }
}
