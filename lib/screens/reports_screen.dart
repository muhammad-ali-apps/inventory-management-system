import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/sale_model.dart';
import '../database/product_repository.dart';
import '../database/investment_repository.dart';
import '../database/sale_repository.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  _ReportsScreenState createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final ProductRepository _productRepo = ProductRepository();
  final InvestmentRepository _investmentRepo = InvestmentRepository();
  final SaleRepository _saleRepo = SaleRepository();

  String _timeRange = 'monthly'; // 'daily', 'weekly', 'monthly', 'all'
  final DateTime _selectedDate = DateTime.now();

  List<Sale> _filteredSales = [];
  double _totalRevenue = 0.0;
  double _totalCost = 0.0;
  double _grossProfit = 0.0;
  double _totalExpenses = 0.0;
  double _netProfit = 0.0;
  int _totalOrders = 0;
  int _totalUnitsSold = 0;
  double _inventoryCostValue = 0.0;
  double _inventoryRetailValue = 0.0;
  int _totalProductsCount = 0;
  int _lowStockCount = 0;

  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadReports();
  }

  Future<void> _loadReports() async {
    setState(() => _isLoading = true);

    try {
      final allSales = await _saleRepo.getAllSales();
      final allExpenses = await _investmentRepo.getAllInvestments();
      final inventoryCost = await _productRepo.getTotalStockValue();
      final inventoryRetail = await _productRepo.getTotalRetailValue();
      final products = await _productRepo.getAllProducts();
      final lowStock = await _productRepo.getLowStockProducts();

      // Filter sales and expenses by selected time range
      final now = _selectedDate;
      List<Sale> periodSales = [];
      double periodExpenses = 0.0;

      if (_timeRange == 'daily') {
        final dateStr = DateFormat('yyyy-MM-dd').format(now);
        periodSales = allSales
            .where(
              (s) =>
                  s.isReturned == 0 &&
                  DateFormat('yyyy-MM-dd').format(s.saleDate) == dateStr,
            )
            .toList();
        for (var exp in allExpenses) {
          if (DateFormat('yyyy-MM-dd').format(exp.date) == dateStr) {
            periodExpenses += exp.amount;
          }
        }
      } else if (_timeRange == 'weekly') {
        final start = now.subtract(Duration(days: 7));
        periodSales = allSales
            .where((s) => s.isReturned == 0 && s.saleDate.isAfter(start))
            .toList();
        for (var exp in allExpenses) {
          if (exp.date.isAfter(start)) periodExpenses += exp.amount;
        }
      } else if (_timeRange == 'monthly') {
        periodSales = allSales
            .where(
              (s) =>
                  s.isReturned == 0 &&
                  s.saleDate.year == now.year &&
                  s.saleDate.month == now.month,
            )
            .toList();
        for (var exp in allExpenses) {
          if (exp.date.year == now.year && exp.date.month == now.month) {
            periodExpenses += exp.amount;
          }
        }
      } else {
        periodSales = allSales.where((s) => s.isReturned == 0).toList();
        periodExpenses = await _investmentRepo.getTotalInvestment();
      }

      double revenue = 0.0;
      double cost = 0.0;
      int units = 0;

      for (var s in periodSales) {
        revenue += s.totalAmount;
        cost += (s.buyingPrice * s.quantity);
        units += s.quantity;
      }

      final grossProfit = revenue - cost;
      final netProfit = grossProfit - periodExpenses;

      setState(() {
        _filteredSales = periodSales;
        _totalRevenue = revenue;
        _totalCost = cost;
        _grossProfit = grossProfit;
        _totalExpenses = periodExpenses;
        _netProfit = netProfit;
        _totalOrders = periodSales.length;
        _totalUnitsSold = units;
        _inventoryCostValue = inventoryCost;
        _inventoryRetailValue = inventoryRetail;
        _totalProductsCount = products.length;
        _lowStockCount = lowStock.length;
        _isLoading = false;
      });
    } catch (e) {
      print("Error loading reports: $e");
      setState(() => _isLoading = false);
    }
  }

  Future<void> _exportToCsv() async {
    try {
      final buffer = StringBuffer();
      buffer.writeln('INVENTORY & SALES REPORT');
      buffer.writeln('Shop Name,"${ShopProfileService().shopName}"');
      buffer.writeln('Report Type,"${_timeRange.toUpperCase()} REPORT"');
      buffer.writeln(
        'Generated On,"${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}"',
      );
      buffer.writeln('');
      buffer.writeln('FINANCIAL SUMMARY');
      buffer.writeln('Metric,Amount (PKR)');
      buffer.writeln('Gross Revenue,"${_totalRevenue.toStringAsFixed(2)}"');
      buffer.writeln(
        'Cost of Goods Sold (COGS),"${_totalCost.toStringAsFixed(2)}"',
      );
      buffer.writeln('Gross Profit,"${_grossProfit.toStringAsFixed(2)}"');
      buffer.writeln(
        'Operating Expenses,"${_totalExpenses.toStringAsFixed(2)}"',
      );
      buffer.writeln('Net Estimated Profit,"${_netProfit.toStringAsFixed(2)}"');
      buffer.writeln('Total Orders Placed,"$_totalOrders"');
      buffer.writeln('Total Units Sold,"$_totalUnitsSold"');
      buffer.writeln(
        'Current Inventory Cost Value,"${_inventoryCostValue.toStringAsFixed(2)}"',
      );
      buffer.writeln(
        'Current Inventory Retail Value,"${_inventoryRetailValue.toStringAsFixed(2)}"',
      );
      buffer.writeln('');
      buffer.writeln('DETAILED SALES TRANSACTIONS');
      buffer.writeln(
        'Invoice No,Date,Customer Name,Product/Items,Quantity,Total Amount,Discount,Paid,Due,Profit,Payment Method',
      );

      for (var s in _filteredSales) {
        final inv = s.invoiceNo ?? 'INV-${s.id}';
        final date = DateFormat('yyyy-MM-dd HH:mm').format(s.saleDate);
        final cust = s.customerName ?? 'Walk-in';
        final prod = s.productName.replaceAll('"', '""');
        buffer.writeln(
          '"$inv","$date","$cust","$prod",${s.quantity},${s.totalAmount},${s.discount},${s.paidAmount},${s.dueAmount},${s.profit},"${s.paymentMethod}"',
        );
      }

      final dir = await getApplicationDocumentsDirectory();
      final fileName =
          'SalesReport_${_timeRange}_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv';
      final file = File('${dir.path}/$fileName');
      await file.writeAsString(buffer.toString());

      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Icon(Icons.check_circle_rounded, color: AppColors.success),
              SizedBox(width: 8),
              Text('Excel / CSV Exported!'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Your CSV report has been saved successfully:'),
              SizedBox(height: 8),
              Container(
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  file.path,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: AppColors.primary,
                  ),
                ),
              ),
              SizedBox(height: 8),
              Text(
                'You can open this file directly in Microsoft Excel, Google Sheets, or WPS Office.',
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('OK'),
            ),
          ],
        ),
      );
    } catch (e) {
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
                          color: PdfColor.fromHex('#0F172A'),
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
                          color: PdfColor.fromHex('#4F46E5'),
                        ),
                      ),
                      pw.Text(
                        'Range: ${_timeRange.toUpperCase()}',
                        style: pw.TextStyle(
                          fontSize: 9,
                          color: PdfColor.fromHex('#0F172A'),
                        ),
                      ),
                      pw.Text(
                        'Date: ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}',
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

              // KPI Table
              pw.Text(
                'EXECUTIVE FINANCIAL PERFORMANCE',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColor.fromHex('#0F172A'),
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Table(
                border: pw.TableBorder.all(color: PdfColor.fromHex('#E2E8F0')),
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex('#0F172A'),
                    ),
                    children: [
                      pw.Padding(
                        padding: pw.EdgeInsets.all(6),
                        child: pw.Text(
                          'Key Metric',
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 9,
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: pw.EdgeInsets.all(6),
                        child: pw.Text(
                          'PKR Value',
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
                    'Total Revenue (Gross Sales)',
                    'Rs ${_totalRevenue.toStringAsFixed(2)}',
                  ),
                  _buildPdfTableRow(
                    'Cost of Goods Sold (COGS)',
                    'Rs ${_totalCost.toStringAsFixed(2)}',
                  ),
                  _buildPdfTableRow(
                    'Gross Profit on Sales',
                    '+Rs ${_grossProfit.toStringAsFixed(2)}',
                  ),
                  _buildPdfTableRow(
                    'Operating Expenses (Investments)',
                    '-Rs ${_totalExpenses.toStringAsFixed(2)}',
                  ),
                  _buildPdfTableRow(
                    'NET ESTIMATED PROFIT',
                    'Rs ${_netProfit.toStringAsFixed(2)}',
                    isBold: true,
                  ),
                  _buildPdfTableRow(
                    'Total Invoices / Orders',
                    '$_totalOrders order(s)',
                  ),
                  _buildPdfTableRow(
                    'Total Inventory Cost Value',
                    'Rs ${_inventoryCostValue.toStringAsFixed(2)}',
                  ),
                  _buildPdfTableRow(
                    'Total Inventory Retail Value',
                    'Rs ${_inventoryRetailValue.toStringAsFixed(2)}',
                  ),
                  _buildPdfTableRow(
                    'Active Products Count',
                    '$_totalProductsCount ($_lowStockCount low stock alerts)',
                  ),
                ],
              ),

              pw.SizedBox(height: 20),

              // Sales Transactions
              pw.Text(
                'TRANSACTION SUMMARY (${_filteredSales.length})',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColor.fromHex('#0F172A'),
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
                        padding: pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Inv #',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 8,
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Date',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 8,
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Customer',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 8,
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Item Description',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 8,
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Total (Rs)',
                          textAlign: pw.TextAlign.right,
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 8,
                          ),
                        ),
                      ),
                    ],
                  ),
                  ..._filteredSales
                      .take(25)
                      .map(
                        (s) => pw.TableRow(
                          children: [
                            pw.Padding(
                              padding: pw.EdgeInsets.all(4),
                              child: pw.Text(
                                s.invoiceNo ?? 'INV-${s.id}',
                                style: pw.TextStyle(fontSize: 7.5),
                              ),
                            ),
                            pw.Padding(
                              padding: pw.EdgeInsets.all(4),
                              child: pw.Text(
                                DateFormat('dd/MM').format(s.saleDate),
                                style: pw.TextStyle(fontSize: 7.5),
                              ),
                            ),
                            pw.Padding(
                              padding: pw.EdgeInsets.all(4),
                              child: pw.Text(
                                s.customerName ?? 'Walk-in',
                                style: pw.TextStyle(fontSize: 7.5),
                              ),
                            ),
                            pw.Padding(
                              padding: pw.EdgeInsets.all(4),
                              child: pw.Text(
                                s.productName,
                                style: pw.TextStyle(fontSize: 7.5),
                              ),
                            ),
                            pw.Padding(
                              padding: pw.EdgeInsets.all(4),
                              child: pw.Text(
                                'Rs ${s.totalAmount.toStringAsFixed(0)}',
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
          padding: pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            label,
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        ),
        pw.Padding(
          padding: pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            value,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: isBold ? PdfColor.fromHex('#4F46E5') : null,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      title: 'Reports & Business Analytics',
      currentRoute: '/reports',
      actions: [
        ElevatedButton.icon(
          onPressed: _exportToCsv,
          icon: Icon(Icons.table_view_rounded, size: 16),
          label: Text('Excel / CSV Export'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Color(0xFF107C41), // Excel Green
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            textStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
        ),
        SizedBox(width: 8),
        ElevatedButton.icon(
          onPressed: _exportToPdf,
          icon: Icon(Icons.picture_as_pdf_rounded, size: 16),
          label: Text('PDF Report'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            textStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
        ),
        SizedBox(width: 8),
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh',
          onPressed: _loadReports,
        ),
        SizedBox(width: 8),
      ],
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Range Selector Header Bar
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Reporting Period:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            _buildRangeChip('daily', "Today's Sales"),
                            _buildRangeChip('weekly', 'Last 7 Days'),
                            _buildRangeChip('monthly', 'This Month'),
                            _buildRangeChip('all', 'All Time'),
                          ],
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 16),

                  // Financial KPI Metric Grid
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 800;
                      return GridView.count(
                        crossAxisCount: isWide ? 4 : 2,
                        shrinkWrap: true,
                        physics: NeverScrollableScrollPhysics(),
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: isWide ? 2.1 : 2.0,
                        children: [
                          _buildKpiCard(
                            'Gross Sales Revenue',
                            'Rs ${_totalRevenue.toStringAsFixed(0)}',
                            '$_totalOrders orders completed',
                            Icons.payments_rounded,
                            AppColors.primary,
                          ),
                          _buildKpiCard(
                            'Cost of Goods (COGS)',
                            'Rs ${_totalCost.toStringAsFixed(0)}',
                            'Inventory purchase cost',
                            Icons.shopping_cart_checkout_rounded,
                            Color(0xFF64748B),
                          ),
                          _buildKpiCard(
                            'Operating Expenses',
                            'Rs ${_totalExpenses.toStringAsFixed(0)}',
                            'Rent, bills, investments',
                            Icons.receipt_long_rounded,
                            AppColors.warning,
                          ),
                          _buildKpiCard(
                            'Estimated Net Profit',
                            'Rs ${_netProfit.toStringAsFixed(0)}',
                            _netProfit >= 0
                                ? 'Profitable performance'
                                : 'Negative cash flow',
                            Icons.trending_up_rounded,
                            _netProfit >= 0
                                ? AppColors.success
                                : AppColors.danger,
                          ),
                        ],
                      );
                    },
                  ),

                  SizedBox(height: 16),

                  // Inventory Health & Valuation Card
                  Container(
                    padding: EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'INVENTORY VALUATION & STOCK METRICS',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            letterSpacing: 0.8,
                          ),
                        ),
                        SizedBox(height: 14),
                        Row(
                          children: [
                            _buildMetricBlock(
                              'Total Inventory Cost Value',
                              'Rs ${_inventoryCostValue.toStringAsFixed(0)}',
                              AppColors.primary,
                            ),
                            SizedBox(width: 14),
                            _buildMetricBlock(
                              'Estimated Retail / Selling Value',
                              'Rs ${_inventoryRetailValue.toStringAsFixed(0)}',
                              Color(0xFF0284C7),
                            ),
                            SizedBox(width: 14),
                            _buildMetricBlock(
                              'Potential Gross Margin',
                              '+Rs ${(_inventoryRetailValue - _inventoryCostValue).toStringAsFixed(0)}',
                              AppColors.success,
                            ),
                            SizedBox(width: 14),
                            _buildMetricBlock(
                              'Catalog Items',
                              '$_totalProductsCount ($_lowStockCount Low)',
                              _lowStockCount > 0
                                  ? AppColors.warning
                                  : AppColors.success,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 16),

                  // Detailed Sales List for the Selected Period
                  Container(
                    padding: EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'TRANSACTIONS IN PERIOD (${_filteredSales.length})',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                color: AppColors.textSecondary,
                                letterSpacing: 0.8,
                              ),
                            ),
                            Text(
                              'Units Sold: $_totalUnitsSold pcs',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 12),
                        _filteredSales.isEmpty
                            ? Padding(
                                padding: EdgeInsets.all(24),
                                child: Center(
                                  child: Text(
                                    'No sales records in this time range.',
                                    style: TextStyle(
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                shrinkWrap: true,
                                physics: NeverScrollableScrollPhysics(),
                                itemCount: _filteredSales.take(20).length,
                                separatorBuilder: (_, __) => Divider(
                                  height: 10,
                                  color: AppColors.cardBorder,
                                ),
                                itemBuilder: (context, idx) {
                                  final s = _filteredSales[idx];
                                  return Row(
                                    children: [
                                      Container(
                                        padding: EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: AppColors.primaryLight,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.receipt_rounded,
                                          color: AppColors.primary,
                                          size: 18,
                                        ),
                                      ),
                                      SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              s.productName,
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              '${s.customerName ?? "Walk-in"} • ${DateFormat('dd MMM yyyy, hh:mm a').format(s.saleDate)}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            'Rs ${s.totalAmount.toStringAsFixed(2)}',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            'Profit: +Rs ${s.profit.toStringAsFixed(0)}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: AppColors.success,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  );
                                },
                              ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildRangeChip(String key, String label) {
    final isSelected = _timeRange == key;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected ? Colors.white : AppColors.textPrimary,
        ),
      ),
      selected: isSelected,
      selectedColor: AppColors.primary,
      backgroundColor: AppColors.surfaceSubtle,
      onSelected: (_) {
        setState(() => _timeRange = key);
        _loadReports();
      },
    );
  }

  Widget _buildKpiCard(
    String title,
    String value,
    String sub,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textSecondary,
                ),
              ),
              Icon(icon, color: color, size: 20),
            ],
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: color,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            sub,
            style: TextStyle(fontSize: 10, color: AppColors.textMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildMetricBlock(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
