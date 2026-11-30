import 'package:flutter/material.dart';
import '../models/sale_model.dart';
import '../models/sale_return_model.dart';
import '../models/cart_item_model.dart';
import '../database/sale_repository.dart';
import '../database/product_repository.dart';
import '../services/invoice_service.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  _SalesScreenState createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  final SaleRepository _saleRepo = SaleRepository();
  final ProductRepository _productRepo = ProductRepository();
  final InvoiceService _invoiceService = InvoiceService();

  List<Sale> _sales = [];
  List<Sale> _filteredSales = [];
  List<SaleReturn> _returns = [];
  bool _isLoading = true;
  String _selectedFilter = 'today'; // today, week, month, all, returns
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
      final returns = await _saleRepo.getAllSaleReturns();

      double totalAmount = 0;
      double totalProfit = 0;
      int totalItems = 0;

      for (var sale in sales) {
        if (sale.isReturned == 0) {
          totalAmount += sale.totalAmount;
          totalProfit += sale.profit;
          totalItems += sale.quantity;
        }
      }

      setState(() {
        _sales = sales;
        _returns = returns;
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
      final todayStr =
          "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

      if (filter == 'today') {
        _filteredSales = _sales.where((sale) {
          final saleDate = sale.saleDate;
          final saleDateStr =
              "${saleDate.year}-${saleDate.month.toString().padLeft(2, '0')}-${saleDate.day.toString().padLeft(2, '0')}";
          return saleDateStr == todayStr;
        }).toList();
      } else if (filter == 'week') {
        final lastWeek = now.subtract(Duration(days: 7));
        _filteredSales = _sales
            .where((sale) => sale.saleDate.isAfter(lastWeek))
            .toList();
      } else if (filter == 'month') {
        _filteredSales = _sales.where((sale) {
          return sale.saleDate.year == now.year &&
              sale.saleDate.month == now.month;
        }).toList();
      } else if (filter == 'returns') {
        _filteredSales = _sales.where((sale) => sale.isReturned == 1).toList();
      } else {
        _filteredSales = _sales;
      }

      if (_searchQuery.isNotEmpty) {
        _filteredSales = _filteredSales.where((sale) {
          return (sale.invoiceNo?.toLowerCase() ?? '').contains(
                _searchQuery.toLowerCase(),
              ) ||
              sale.productName.toLowerCase().contains(
                _searchQuery.toLowerCase(),
              ) ||
              (sale.customerName?.toLowerCase() ?? '').contains(
                _searchQuery.toLowerCase(),
              ) ||
              (sale.customerPhone?.toLowerCase() ?? '').contains(
                _searchQuery.toLowerCase(),
              );
        }).toList();
      }
    });
  }

  void _searchSales(String query) {
    _searchQuery = query;
    _filterSales(_selectedFilter);
  }

  void _processSaleReturn(Sale sale) {
    final reasonController = TextEditingController();
    final refundAmountController = TextEditingController(
      text: sale.paidAmount.toStringAsFixed(0),
    );
    final items = sale.cartItems.isNotEmpty
        ? sale.cartItems
        : [
            CartItem(
              productId: sale.productId,
              productName: sale.productName,
              unitPrice: sale.unitPrice,
              buyingPrice: sale.buyingPrice,
              quantity: sale.quantity,
              maxStock: 99999,
            ),
          ];

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Icon(Icons.assignment_return_rounded, color: AppColors.danger),
              SizedBox(width: 8),
              Text(
                'Process Sale Return & Refund',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Invoice: ${InvoiceService.getInvoiceNumber(sale)} • Customer: ${sale.customerName ?? "Walk-in"}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  SizedBox(height: 12),
                  Container(
                    padding: EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Items to Restock into Inventory:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        SizedBox(height: 4),
                        ...items.map(
                          (it) => Text(
                            '• ${it.productName} (${it.quantity} ${it.unit}) - Subtotal: Rs ${it.subtotal.toStringAsFixed(0)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 12),
                  TextField(
                    controller: refundAmountController,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Total Cash / Credit Refund (Rs) *',
                      prefixText: 'Rs ',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                  SizedBox(height: 12),
                  TextField(
                    controller: reasonController,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Return Reason (e.g. Defective, Changed mind)',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final refund =
                    double.tryParse(refundAmountController.text) ??
                    sale.totalAmount;
                final ret = SaleReturn(
                  saleId: sale.id!,
                  invoiceNo: InvoiceService.getInvoiceNumber(sale),
                  customerName: sale.customerName ?? 'Walk-in Customer',
                  totalRefund: refund,
                  reason: reasonController.text.trim().isNotEmpty
                      ? reasonController.text.trim()
                      : 'Customer Return',
                  itemsJson: sale.itemsJson,
                );

                await _saleRepo.addSaleReturn(
                  ret,
                  items,
                  customerBalanceDeduct: sale.dueAmount,
                );
                Navigator.pop(dialogCtx);
                _loadData();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Return processed. ${items.length} item(s) restocked.',
                    ),
                    backgroundColor: AppColors.success,
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
              ),
              child: Text('Confirm Return & Refund'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _deleteSale(Sale sale) async {
    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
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
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
              ),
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

  void _showSaleDetailModal(Sale sale) {
    showDialog(
      context: context,
      builder: (ctx) {
        final items = sale.cartItems;
        final invoiceNum = InvoiceService.getInvoiceNumber(sale);

        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          titlePadding: EdgeInsets.all(16),
          contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.receipt_long_rounded, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text(
                    invoiceNum,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
              if (sale.isReturned == 1)
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.dangerLight,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'RETURNED',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppColors.danger,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                )
              else
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: sale.dueAmount > 0
                        ? AppColors.warningLight
                        : AppColors.successLight,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    sale.paymentStatus.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10,
                      color: sale.dueAmount > 0
                          ? AppColors.warning
                          : AppColors.success,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          content: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 500),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Date: ${InvoiceService.formatDateTime(sale.saleDate)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    'Customer: ${sale.customerName ?? "Walk-in"} • ${sale.customerPhone ?? ""}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    'Payment Mode: ${sale.paymentMethod}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Divider(height: 16),
                  Text(
                    'Items Purchased:',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 6),
                  if (items.isNotEmpty)
                    ...items.map(
                      (it) => Padding(
                        padding: EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${it.productName} x${it.quantity} ${it.unit}',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            Text(
                              'Rs ${it.subtotal.toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${sale.productName} x${sale.quantity}',
                          style: TextStyle(fontSize: 12),
                        ),
                        Text(
                          'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Subtotal:',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Text(
                        'Rs ${sale.subtotal.toStringAsFixed(2)}',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                  if (sale.discount > 0)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Discount:',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.danger,
                          ),
                        ),
                        Text(
                          '- Rs ${sale.discount.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Net Total:',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  if (sale.dueAmount > 0)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Due Balance (Udhaar):',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: AppColors.danger,
                          ),
                        ),
                        Text(
                          'Rs ${sale.dueAmount.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          actions: [
            if (sale.isReturned == 0)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _processSaleReturn(sale);
                },
                icon: Icon(
                  Icons.assignment_return_rounded,
                  size: 16,
                  color: AppColors.danger,
                ),
                label: Text(
                  'Return / Refund',
                  style: TextStyle(color: AppColors.danger),
                ),
              ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _invoiceService.openInvoicePreview(context, sale);
              },
              icon: Icon(Icons.print_rounded, size: 16),
              label: Text('Print Receipt'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      title: 'Sales & Invoices History',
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
        label: Text('New POS Sale'),
        backgroundColor: AppColors.primary,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : Column(
              children: [
                // Top Filter Header
                Container(
                  padding: EdgeInsets.all(16),
                  color: Colors.white,
                  child: Column(
                    children: [
                      // KPI Metric Summary Boxes
                      Row(
                        children: [
                          _buildSummaryBox(
                            'Gross Sales',
                            'Rs ${_totalSalesAmount.toStringAsFixed(0)}',
                            AppColors.primary,
                            Icons.payments_rounded,
                          ),
                          SizedBox(width: 10),
                          _buildSummaryBox(
                            'Net Profit',
                            'Rs ${_totalProfit.toStringAsFixed(0)}',
                            AppColors.success,
                            Icons.trending_up_rounded,
                          ),
                          SizedBox(width: 10),
                          _buildSummaryBox(
                            'Units Sold',
                            '$_totalItemsSold pcs',
                            AppColors.info,
                            Icons.shopping_bag_rounded,
                          ),
                          SizedBox(width: 10),
                          _buildSummaryBox(
                            'Returns',
                            '${_returns.length}',
                            AppColors.danger,
                            Icons.assignment_return_rounded,
                          ),
                        ],
                      ),
                      SizedBox(height: 14),

                      // Search & Quick Time Filters
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              onChanged: _searchSales,
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 14,
                              ),
                              decoration: InputDecoration(
                                hintText:
                                    'Search by Invoice #, Product, Customer or Phone...',
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  color: AppColors.primary,
                                ),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: 12),
                          // Filter Chips
                          Wrap(
                            spacing: 6,
                            children: [
                              _buildTimeFilterChip('today', 'Today'),
                              _buildTimeFilterChip('week', '7 Days'),
                              _buildTimeFilterChip('month', 'This Month'),
                              _buildTimeFilterChip('all', 'All'),
                              _buildTimeFilterChip('returns', 'Returns'),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                Divider(height: 1, color: AppColors.cardBorder),

                // Sales List
                Expanded(
                  child: _filteredSales.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.receipt_long_outlined,
                                size: 56,
                                color: AppColors.textMuted,
                              ),
                              SizedBox(height: 12),
                              Text(
                                'No sales matching filters',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              SizedBox(height: 8),
                              ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pushNamed(
                                    context,
                                    '/add_sale',
                                  ).then((_) => _loadData());
                                },
                                icon: Icon(Icons.point_of_sale_rounded),
                                label: Text('Make POS Sale'),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: EdgeInsets.all(16),
                          itemCount: _filteredSales.length,
                          itemBuilder: (context, index) {
                            return _buildSaleCard(_filteredSales[index]);
                          },
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildSummaryBox(
    String label,
    String value,
    Color color,
    IconData icon,
  ) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 18),
            SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 15,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              label,
              style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimeFilterChip(String key, String label) {
    final isSelected = _selectedFilter == key;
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
      onSelected: (_) => _filterSales(key),
    );
  }

  Widget _buildSaleCard(Sale sale) {
    final isReturned = sale.isReturned == 1;
    final invoiceNum = InvoiceService.getInvoiceNumber(sale);

    return Container(
      margin: EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isReturned
              ? AppColors.danger.withValues(alpha: 0.4)
              : AppColors.cardBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _showSaleDetailModal(sale),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: isReturned
                      ? AppColors.dangerLight
                      : AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isReturned
                      ? Icons.assignment_return_rounded
                      : Icons.receipt_rounded,
                  color: isReturned ? AppColors.danger : AppColors.primary,
                  size: 22,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          invoiceNum,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(width: 8),
                        if (isReturned)
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.dangerLight,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'RETURNED',
                              style: TextStyle(
                                fontSize: 9,
                                color: AppColors.danger,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          )
                        else if (sale.dueAmount > 0)
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.warningLight,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'UDHAAR DUE',
                              style: TextStyle(
                                fontSize: 9,
                                color: AppColors.warning,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: 3),
                    Text(
                      '${sale.productName} • ${sale.customerName ?? "Walk-in"}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${InvoiceService.formatDateTime(sale.saleDate)} • Mode: ${sale.paymentMethod}',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: isReturned ? AppColors.danger : AppColors.primary,
                    ),
                  ),
                  if (sale.isReturned == 0)
                    Text(
                      'Profit: +Rs ${sale.profit.toStringAsFixed(0)}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppColors.success,
                      ),
                    ),
                ],
              ),
              SizedBox(width: 8),
              IconButton(
                icon: Icon(
                  Icons.print_rounded,
                  color: AppColors.primary,
                  size: 20,
                ),
                tooltip: 'Print Invoice',
                onPressed: () =>
                    _invoiceService.openInvoicePreview(context, sale),
              ),
              IconButton(
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.textMuted,
                  size: 20,
                ),
                tooltip: 'Delete Sale',
                onPressed: () => _deleteSale(sale),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
