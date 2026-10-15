import 'package:flutter/material.dart';
import '../models/sale_model.dart';
import '../database/sale_repository.dart';
import '../services/invoice_service.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class SalesScreen extends StatefulWidget {
  @override
  _SalesScreenState createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  final SaleRepository _saleRepo = SaleRepository();
  final InvoiceService _invoiceService = InvoiceService();

  List<Sale> _sales = [];
  List<Sale> _filteredSales = [];
  bool _isLoading = true;
  String _selectedFilter = 'today';
  String _searchQuery = '';
  double _totalSalesAmount = 0;
  double _totalProfit = 0;
  int _totalItemsSold = 0;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final sales = await _saleRepo.getAllSales();

      double totalAmount = 0;
      double totalProfit = 0;
      int totalItems = 0;

      for (var sale in sales) {
        totalAmount += sale.totalAmount;
        totalProfit += sale.profit;
        totalItems += sale.quantity;
      }

      setState(() {
        _sales = sales;
        _totalSalesAmount = totalAmount;
        _totalProfit = totalProfit;
        _totalItemsSold = totalItems;
        _isLoading = false;
      });

      _filterSales(_selectedFilter);
    } catch (e) {
      print("Error loading data: $e");
      setState(() => _isLoading = false);
    }
  }

  void _filterSales(String filter) {
    setState(() {
      _selectedFilter = filter;
      final now = DateTime.now();
      final todayStr = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

      if (filter == 'today') {
        _filteredSales = _sales.where((sale) {
          final saleDate = sale.saleDate;
          final saleDateStr = "${saleDate.year}-${saleDate.month.toString().padLeft(2, '0')}-${saleDate.day.toString().padLeft(2, '0')}";
          return saleDateStr == todayStr;
        }).toList();
      } else if (filter == 'week') {
        final lastWeek = now.subtract(Duration(days: 7));
        _filteredSales = _sales.where((sale) => sale.saleDate.isAfter(lastWeek)).toList();
      } else if (filter == 'month') {
        _filteredSales = _sales.where((sale) {
          return sale.saleDate.year == now.year && sale.saleDate.month == now.month;
        }).toList();
      } else {
        _filteredSales = _sales;
      }

      if (_searchQuery.isNotEmpty) {
        _filteredSales = _filteredSales.where((sale) {
          return sale.productName.toLowerCase().contains(_searchQuery.toLowerCase()) ||
              (sale.customerName?.toLowerCase() ?? '').contains(_searchQuery.toLowerCase()) ||
              (sale.customerPhone?.toLowerCase() ?? '').contains(_searchQuery.toLowerCase());
        }).toList();
      }
    });
  }

  void _searchSales(String query) {
    setState(() {
      _searchQuery = query;
    });
    _filterSales(_selectedFilter);
  }

  Future<void> _deleteSale(Sale sale) async {
    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('Delete Sale Record?'),
          content: Text(
            'Are you sure you want to delete this sale of "${sale.productName}" (Rs ${sale.totalAmount.toStringAsFixed(2)})?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
              child: Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirm == true && sale.id != null) {
      await _saleRepo.deleteSale(sale.id!);
      _loadData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sale record removed successfully'),
          backgroundColor: AppColors.secondary,
        ),
      );
    }
  }

  String _formatDate(DateTime date) {
    return "${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      title: 'Sales & Invoices',
      currentRoute: '/sales',
      actions: [
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh',
          onPressed: _loadData,
        ),
        SizedBox(width: 8),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.pushNamed(context, '/add_sale').then((_) => _loadData());
        },
        icon: Icon(Icons.add_shopping_cart_rounded),
        label: Text('New Sale (POS)'),
        backgroundColor: AppColors.primary,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : Column(
              children: [
                // Top Metrics & Search Header
                Container(
                  color: Colors.white,
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Column(
                    children: [
                      // Overview Metric Cards
                      Row(
                        children: [
                          Expanded(
                            child: _buildMetricMiniCard(
                              'Total Revenue',
                              'Rs ${_totalSalesAmount.toStringAsFixed(0)}',
                              Icons.payments_rounded,
                              AppColors.primary,
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: _buildMetricMiniCard(
                              'Net Profit',
                              'Rs ${_totalProfit.toStringAsFixed(0)}',
                              Icons.trending_up_rounded,
                              AppColors.success,
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: _buildMetricMiniCard(
                              'Items Sold',
                              '$_totalItemsSold units',
                              Icons.shopping_bag_rounded,
                              Color(0xFF0284C7),
                            ),
                          ),
                        ],
                      ),

                      SizedBox(height: 14),

                      // Search bar & Filter row
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              onChanged: _searchSales,
                              decoration: InputDecoration(
                                hintText: 'Search by product name, customer, or phone...',
                                prefixIcon: Icon(Icons.search_rounded, color: AppColors.textSecondary),
                                suffixIcon: _searchQuery.isNotEmpty
                                    ? IconButton(
                                        icon: Icon(Icons.clear_rounded),
                                        onPressed: () {
                                          _searchSales('');
                                        },
                                      )
                                    : null,
                                contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              ),
                            ),
                          ),
                        ],
                      ),

                      SizedBox(height: 12),

                      // Time range filter chips
                      Row(
                        children: [
                          _buildFilterChip('Today', 'today'),
                          SizedBox(width: 8),
                          _buildFilterChip('This Week', 'week'),
                          SizedBox(width: 8),
                          _buildFilterChip('This Month', 'month'),
                          SizedBox(width: 8),
                          _buildFilterChip('All Time', 'all'),
                          Spacer(),
                          Text(
                            '${_filteredSales.length} sale(s) found',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                Divider(color: AppColors.cardBorder, height: 1),

                // Sales List
                Expanded(
                  child: _filteredSales.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.receipt_long_outlined, size: 56, color: AppColors.textMuted),
                              SizedBox(height: 12),
                              Text(
                                _searchQuery.isNotEmpty ? 'No sales matching "$_searchQuery"' : 'No sales recorded for this period',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              SizedBox(height: 10),
                              ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pushNamed(context, '/add_sale').then((_) => _loadData());
                                },
                                icon: Icon(Icons.add),
                                label: Text('Make New Sale'),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadData,
                          color: AppColors.primary,
                          child: ListView.builder(
                            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                            itemCount: _filteredSales.length,
                            itemBuilder: (context, index) {
                              return _buildSaleCard(_filteredSales[index]);
                            },
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildMetricMiniCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.18)),
      ),
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, String filterKey) {
    final isSelected = _selectedFilter == filterKey;
    return InkWell(
      onTap: () => _filterSales(filterKey),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.cardBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildSaleCard(Sale sale) {
    final invoiceNumber = InvoiceService.getInvoiceNumber(sale);

    return Container(
      margin: EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _showSaleDetails(sale),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Icon Badge
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: Icon(
                    Icons.devices_rounded,
                    color: AppColors.primary,
                    size: 22,
                  ),
                ),
              ),

              SizedBox(width: 14),

              // Product and Customer info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            sale.productName,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            invoiceNumber,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.person_outline_rounded, size: 13, color: AppColors.textMuted),
                        SizedBox(width: 4),
                        Text(
                          sale.customerName?.isNotEmpty == true ? sale.customerName! : 'Walk-in Customer',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (sale.customerPhone?.isNotEmpty == true) ...[
                          Text(' • ', style: TextStyle(color: AppColors.textMuted)),
                          Text(
                            sale.customerPhone!,
                            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Qty: ${sale.quantity} @ Rs ${sale.unitPrice.toStringAsFixed(2)} • ${_formatDate(sale.saleDate)}',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(width: 16),

              // Total Amount & Profit Column
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 2),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: sale.profit >= 0 ? AppColors.successLight : AppColors.dangerLight,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '+Rs ${sale.profit.toStringAsFixed(2)} profit',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: sale.profit >= 0 ? AppColors.success : AppColors.danger,
                      ),
                    ),
                  ),
                ],
              ),

              SizedBox(width: 14),

              // Action Buttons: Print Invoice & Delete
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Prominent Print Invoice Button
                  ElevatedButton.icon(
                    onPressed: () {
                      _invoiceService.openInvoicePreview(context, sale);
                    },
                    icon: Icon(Icons.print_rounded, size: 16),
                    label: Text('Invoice'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      textStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  SizedBox(width: 6),
                  IconButton(
                    icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger, size: 20),
                    tooltip: 'Delete Sale',
                    onPressed: () => _deleteSale(sale),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSaleDetails(Sale sale) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(Icons.receipt_rounded, color: AppColors.primary),
              SizedBox(width: 10),
              Text('Sale & Invoice Details', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildSaleDetailRow('Invoice #', InvoiceService.getInvoiceNumber(sale)),
                _buildSaleDetailRow('Product', sale.productName),
                _buildSaleDetailRow('Quantity', '${sale.quantity} unit(s)'),
                _buildSaleDetailRow('Unit Selling Price', 'Rs ${sale.unitPrice.toStringAsFixed(2)}'),
                _buildSaleDetailRow('Unit Buying Price', 'Rs ${sale.buyingPrice.toStringAsFixed(2)}'),
                _buildSaleDetailRow('Total Sale Amount', 'Rs ${sale.totalAmount.toStringAsFixed(2)}'),
                _buildSaleDetailRow('Calculated Profit', 'Rs ${sale.profit.toStringAsFixed(2)} (${sale.profitPercentage.toStringAsFixed(1)}%)'),
                _buildSaleDetailRow('Sale Date & Time', _formatDate(sale.saleDate)),
                _buildSaleDetailRow('Customer Name', sale.customerName?.isNotEmpty == true ? sale.customerName! : 'Walk-in Customer'),
                if (sale.customerPhone?.isNotEmpty == true)
                  _buildSaleDetailRow('Customer Phone', sale.customerPhone!),
                if (sale.customerAddress?.isNotEmpty == true)
                  _buildSaleDetailRow('Customer Address', sale.customerAddress!),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Close'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                _invoiceService.openInvoicePreview(context, sale);
              },
              icon: Icon(Icons.print_rounded, size: 16),
              label: Text('Print / View Invoice'),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSaleDetailRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
