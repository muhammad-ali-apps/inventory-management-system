import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme/app_theme.dart';
import '../database/sale_repository.dart';
import '../models/cart_item_model.dart';
import '../models/dashboard_models.dart';
import '../models/sale_model.dart';
import '../models/sale_return_model.dart';
import '../services/invoice_service.dart';
import '../utils/constants.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/erp_empty_state.dart';
import '../widgets/responsive_scaffold.dart';

enum _InvoiceRowAction { view, print, recordPayment, processReturn }

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  _SalesScreenState createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen>
    with AppShellTabRefreshMixin<SalesScreen> {
  @override
  String get shellTabRoute => '/sales';

  @override
  void onShellTabRefreshed() => _loadData(showFullLoader: false);
  final SaleRepository _saleRepo = SaleRepository();
  final InvoiceService _invoiceService = InvoiceService();
  final TextEditingController _searchController = TextEditingController();

  List<Sale> _sales = [];
  List<Sale> _filteredSales = [];
  List<SaleReturn> _returns = [];
  Map<int, List<SaleReturn>> _returnsBySaleId = {};

  bool _isLoading = true;

  // Filters
  String _selectedDateFilter = 'all'; // today, week, month, all
  String _selectedPaymentFilter =
      'All Payments'; // All Payments, Paid, Partial, Unpaid
  bool _returnsOnly = false;
  String _searchQuery = '';

  // Existing KPI Aggregates (non-returned sales + returns count)
  double _totalSalesAmount = 0;
  double _totalProfit = 0;
  int _totalItemsSold = 0;
  double _totalRefundedAmount = 0;

  @override
  void initState() {
    super.initState();
    _loadData(showFullLoader: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _searchQuery.isNotEmpty ||
      _selectedDateFilter != 'all' ||
      _selectedPaymentFilter != 'All Payments' ||
      _returnsOnly;

  void _resetFilters() {
    _searchController.clear();
    _searchQuery = '';
    _selectedDateFilter = 'all';
    _selectedPaymentFilter = 'All Payments';
    _returnsOnly = false;
    _applyFilters();
  }

  Future<void> _loadData({bool showFullLoader = false}) async {
    if (showFullLoader) {
      setState(() => _isLoading = true);
    }

    try {
      final results = await Future.wait<dynamic>([
        _saleRepo.getAllSales(),
        _saleRepo.getAllSaleReturns(),
      ]);

      if (!mounted) return;
      final sales = results[0] as List<Sale>;
      final returns = results[1] as List<SaleReturn>;

      double totalAmount = 0;
      double totalProfit = 0;
      int totalItems = 0;

      for (final sale in sales) {
        if (sale.isReturned == 0) {
          totalAmount += sale.totalAmount;
          totalProfit += sale.profit;
          totalItems += sale.quantity;
        }
      }

      double totalRefunds = 0;
      final returnsMap = <int, List<SaleReturn>>{};
      for (final r in returns) {
        totalRefunds += r.totalRefund;
        returnsMap.putIfAbsent(r.saleId, () => []).add(r);
      }

      setState(() {
        _sales = sales;
        _returns = returns;
        _returnsBySaleId = returnsMap;
        _totalSalesAmount = totalAmount;
        _totalProfit = totalProfit;
        _totalItemsSold = totalItems;
        _totalRefundedAmount = totalRefunds;
        _isLoading = false;
      });

      _applyFilters();
    } catch (e) {
      debugPrint('Error loading sales data: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  double _refundedForSale(Sale sale) {
    if (sale.id == null) return 0.0;
    final list = _returnsBySaleId[sale.id!] ?? const <SaleReturn>[];
    return list.fold<double>(0.0, (sum, r) => sum + r.totalRefund);
  }

  bool _isPartialRefund(Sale sale) {
    if (sale.isReturned != 1) return false;
    final refunded = _refundedForSale(sale);
    return refunded > 0 && refunded < (sale.totalAmount - 0.01);
  }

  String _paymentStatusForSale(Sale sale) {
    if (sale.isReturned == 1) {
      return _isPartialRefund(sale) ? 'Partial Return' : 'Returned';
    }
    if (sale.dueAmount <= 0) return 'Paid';
    if (sale.paidAmount > 0) return 'Partial';
    return 'Unpaid';
  }

  void _applyFilters() {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final sevenDaysAgo = todayStart.subtract(const Duration(days: 6));
    final q = _searchQuery.trim().toLowerCase();

    final filtered = _sales.where((sale) {
      // 1. Date filter
      if (_selectedDateFilter == 'today') {
        final d = sale.saleDate;
        if (d.year != now.year || d.month != now.month || d.day != now.day) {
          return false;
        }
      } else if (_selectedDateFilter == 'week') {
        if (sale.saleDate.isBefore(sevenDaysAgo)) return false;
      } else if (_selectedDateFilter == 'month') {
        if (sale.saleDate.year != now.year ||
            sale.saleDate.month != now.month) {
          return false;
        }
      }

      // 2. Returns filter
      if (_returnsOnly && sale.isReturned != 1) {
        return false;
      }

      // 3. Payment status filter
      if (_selectedPaymentFilter != 'All Payments') {
        if (sale.isReturned == 1) return false;
        final status = _paymentStatusForSale(sale);
        if (status != _selectedPaymentFilter) return false;
      }

      // 4. Search filter (invoice number, product, customer, phone)
      if (q.isNotEmpty) {
        final inv = InvoiceService.getInvoiceNumber(sale).toLowerCase();
        final matchesItem = sale.cartItems.any(
          (it) => it.productName.toLowerCase().contains(q),
        );
        final matches =
            inv.contains(q) ||
            sale.productName.toLowerCase().contains(q) ||
            matchesItem ||
            (sale.customerName?.toLowerCase() ?? '').contains(q) ||
            (sale.customerPhone?.toLowerCase() ?? '').contains(q);
        if (!matches) return false;
      }

      return true;
    }).toList();

    setState(() {
      _filteredSales = filtered;
    });
  }

  void _openNewSale() {
    Navigator.pushNamed(context, '/add_sale').then((_) {
      if (mounted) _loadData();
    });
  }

  void _openRecordPayment() {
    Navigator.pushNamed(context, '/customers').then((_) {
      if (mounted) _loadData();
    });
  }

  void _processSaleReturn(Sale sale) {
    if (sale.id == null || sale.isReturned == 1) return;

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

    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        String? errorText;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              ),
              title: const Row(
                children: [
                  Icon(
                    Icons.assignment_return_outlined,
                    color: AppColors.danger,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Text('Process Sale Return', style: AppTheme.cardTitleStyle),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Invoice: ${InvoiceService.getInvoiceNumber(sale)} • Customer: ${sale.customerName ?? 'Walk-in Customer'}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: AppTheme.subtlePanelDecoration(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Items to Restock',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            ...items.map(
                              (it) => Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: Text(
                                  '• ${it.productName} (${it.quantity} ${it.unit}) — ${DashboardFormatters.currency(it.subtotal)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: refundAmountController,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'^\d*\.?\d{0,2}'),
                          ),
                        ],
                        decoration: InputDecoration(
                          labelText: 'Refund Amount (${AppStrings.currency}) *',
                          prefixText: '${AppStrings.currency} ',
                          errorText: errorText,
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: reasonController,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12.5,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Return Reason',
                          hintText: 'e.g. Defective item, customer exchange',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final refund = double.tryParse(
                      refundAmountController.text.trim(),
                    );
                    if (refund == null || refund < 0) {
                      setDialogState(
                        () => errorText = 'Enter a valid non-negative refund.',
                      );
                      return;
                    }
                    if (refund > sale.totalAmount) {
                      setDialogState(
                        () => errorText =
                            'Refund cannot exceed invoice total (${DashboardFormatters.currency(sale.totalAmount)}).',
                      );
                      return;
                    }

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
                    if (!dialogCtx.mounted) return;
                    Navigator.pop(dialogCtx);
                    await _loadData();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Return recorded. ${items.length} item(s) restocked.',
                        ),
                        backgroundColor: AppColors.success,
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.danger,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Confirm Return'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showSaleDetailModal(Sale sale) {
    final items = sale.cartItems;
    final invoiceNum = InvoiceService.getInvoiceNumber(sale);
    final statusLabel = _paymentStatusForSale(sale);
    final statusStyle = _statusStyleForSale(sale);
    final saleReturns = sale.id != null
        ? (_returnsBySaleId[sale.id!] ?? const <SaleReturn>[])
        : const <SaleReturn>[];
    final totalRefunded = _refundedForSale(sale);

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          title: Row(
            children: [
              const Icon(
                Icons.receipt_long_outlined,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  invoiceNum,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusStyle.bg,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: statusStyle.fg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 490),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Date: ${InvoiceService.formatDateTime(sale.saleDate)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Customer: ${sale.customerName ?? 'Walk-in Customer'}${sale.customerPhone?.isNotEmpty == true ? ' • ${sale.customerPhone}' : ''}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Payment Method: ${sale.paymentMethod}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const Divider(height: 18, color: AppColors.cardBorder),
                  const Text(
                    'Items',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (items.isNotEmpty)
                    ...items.map(
                      (it) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${it.productName} × ${it.quantity} ${it.unit}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              DashboardFormatters.currency(
                                it.subtotal,
                                showDecimals: true,
                              ),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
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
                        Expanded(
                          child: Text(
                            '${sale.productName} × ${sale.quantity}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                        Text(
                          DashboardFormatters.currency(
                            sale.totalAmount,
                            showDecimals: true,
                          ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  const Divider(height: 18, color: AppColors.cardBorder),
                  _detailAmountRow(
                    'Subtotal',
                    DashboardFormatters.currency(
                      sale.subtotal,
                      showDecimals: true,
                    ),
                  ),
                  if (sale.discount > 0)
                    _detailAmountRow(
                      'Discount',
                      '- ${DashboardFormatters.currency(sale.discount, showDecimals: true)}',
                      valueColor: AppColors.danger,
                    ),
                  if (sale.tax > 0)
                    _detailAmountRow(
                      'Tax / GST',
                      '+ ${DashboardFormatters.currency(sale.tax, showDecimals: true)}',
                    ),
                  const SizedBox(height: 4),
                  _detailAmountRow(
                    'Total Amount',
                    DashboardFormatters.currency(
                      sale.totalAmount,
                      showDecimals: true,
                    ),
                    valueColor: AppColors.primaryDark,
                    isBold: true,
                  ),
                  _detailAmountRow(
                    'Paid Amount',
                    DashboardFormatters.currency(
                      sale.paidAmount,
                      showDecimals: true,
                    ),
                    valueColor: AppColors.success,
                  ),
                  if (sale.dueAmount > 0 && sale.isReturned == 0)
                    _detailAmountRow(
                      'Remaining Amount',
                      DashboardFormatters.currency(
                        sale.dueAmount,
                        showDecimals: true,
                      ),
                      valueColor: AppColors.danger,
                      isBold: true,
                    ),
                  if (sale.isReturned == 1) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.dangerLight,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(
                          color: AppColors.danger.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$statusLabel • Refunded: ${DashboardFormatters.currency(totalRefunded, showDecimals: true)}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.danger,
                            ),
                          ),
                          if (saleReturns.isNotEmpty &&
                              (saleReturns.first.reason?.isNotEmpty ?? false))
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                'Reason: ${saleReturns.first.reason}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            if (sale.isReturned == 0 &&
                sale.dueAmount > 0 &&
                sale.customerId != null)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _openRecordPayment();
                },
                icon: const Icon(Icons.payments_outlined, size: 15),
                label: const Text('Record Payment'),
              ),
            if (sale.isReturned == 0)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _processSaleReturn(sale);
                },
                icon: const Icon(
                  Icons.assignment_return_outlined,
                  size: 15,
                  color: AppColors.danger,
                ),
                label: const Text(
                  'Process Return',
                  style: TextStyle(color: AppColors.danger),
                ),
              ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _invoiceService.openInvoicePreview(context, sale);
              },
              icon: const Icon(Icons.print_outlined, size: 15),
              label: const Text('Print Receipt'),
            ),
          ],
        );
      },
    );
  }

  Widget _detailAmountRow(
    String label,
    String value, {
    Color? valueColor,
    bool isBold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: isBold ? 13 : 12,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              color: isBold ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: isBold ? 13.5 : 12.5,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? AppColors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  _InvoiceStatusStyle _statusStyleForSale(Sale sale) {
    if (sale.isReturned == 1) {
      return _isPartialRefund(sale)
          ? const _InvoiceStatusStyle(
              fg: AppColors.warning,
              bg: AppColors.warningLight,
            )
          : const _InvoiceStatusStyle(
              fg: AppColors.danger,
              bg: AppColors.dangerLight,
            );
    }
    if (sale.dueAmount <= 0) {
      return const _InvoiceStatusStyle(
        fg: AppColors.success,
        bg: AppColors.successLight,
      );
    }
    if (sale.paidAmount > 0) {
      return const _InvoiceStatusStyle(
        fg: AppColors.warning,
        bg: AppColors.warningLight,
      );
    }
    return const _InvoiceStatusStyle(
      fg: AppColors.danger,
      bg: AppColors.dangerLight,
    );
  }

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
              icon: const Icon(
                Icons.menu_rounded,
                color: AppColors.textPrimary,
              ),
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
                  'Sales & Invoices',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1),
                Text(
                  'View and manage sales, invoices, payments and returns.',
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
          ElevatedButton.icon(
            onPressed: _openNewSale,
            icon: const Icon(Icons.point_of_sale_rounded, size: 16),
            label: const Text('New Sale'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              minimumSize: const Size(0, 36),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeSalesCount = _sales.where((s) => s.isReturned == 0).length;

    return ResponsiveScaffold(
      title: 'Sales & Invoices',
      currentRoute: '/sales',
      showAppBar: false,
      customHeader: _buildPageHeader(context),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // 2. Four Consistent Summary Cards (Teal, Green, Blue, Red)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = [
                        _buildSummaryCard(
                          label: 'Gross Sales',
                          value: DashboardFormatters.currency(
                            _totalSalesAmount,
                          ),
                          subtitle:
                              '$activeSalesCount active invoice${activeSalesCount == 1 ? '' : 's'}',
                          color: AppColors.primary,
                          iconBg: AppColors.primaryLight,
                          icon: Icons.payments_outlined,
                        ),
                        _buildSummaryCard(
                          label: 'Net Profit',
                          value: DashboardFormatters.currency(_totalProfit),
                          subtitle: 'Realized profit on active sales',
                          color: AppColors.success,
                          iconBg: AppColors.successLight,
                          icon: Icons.trending_up_rounded,
                        ),
                        _buildSummaryCard(
                          label: 'Units Sold',
                          value: '$_totalItemsSold',
                          subtitle: 'Total units across active sales',
                          color: AppColors.info,
                          iconBg: AppColors.infoLight,
                          icon: Icons.shopping_bag_outlined,
                        ),
                        _buildSummaryCard(
                          label: 'Returns',
                          value: '${_returns.length}',
                          subtitle: _totalRefundedAmount > 0
                              ? 'Refunded: ${DashboardFormatters.currency(_totalRefundedAmount)}'
                              : 'Returned invoices recorded',
                          color: AppColors.danger,
                          iconBg: AppColors.dangerLight,
                          icon: Icons.assignment_return_outlined,
                        ),
                      ];

                      if (constraints.maxWidth >= 720) {
                        return Row(
                          children: [
                            for (int i = 0; i < cards.length; i++) ...[
                              Expanded(child: cards[i]),
                              if (i < cards.length - 1)
                                const SizedBox(width: 12),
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
                  ),

                  const SizedBox(height: 12),

                  // 3. Search, Date Filters, Payment Status Filter & Returns View Toggle
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: AppTheme.cardDecoration(),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final searchField = SizedBox(
                          height: 38,
                          child: TextField(
                            controller: _searchController,
                            onChanged: (val) {
                              _searchQuery = val;
                              _applyFilters();
                            },
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 12.5,
                            ),
                            decoration: InputDecoration(
                              hintText:
                                  'Search invoice number, product, customer or phone...',
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 17,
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
                                        _applyFilters();
                                      },
                                    )
                                  : null,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                            ),
                          ),
                        );

                        final dateChips = Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _buildDateButton('today', 'Today'),
                            _buildDateButton('week', '7 Days'),
                            _buildDateButton('month', 'This Month'),
                            _buildDateButton('all', 'All Time'),
                          ],
                        );

                        final paymentDropdown = SizedBox(
                          width: 155,
                          height: 36,
                          child: DropdownButtonFormField<String>(
                            key: ValueKey('pay-$_selectedPaymentFilter'),
                            initialValue: _selectedPaymentFilter,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 0,
                              ),
                            ),
                            items:
                                const [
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
                            onChanged: (v) {
                              if (v != null) {
                                _selectedPaymentFilter = v;
                                if (v != 'All Payments') {
                                  _returnsOnly = false;
                                }
                                _applyFilters();
                              }
                            },
                          ),
                        );

                        final returnsToggle = InkWell(
                          onTap: () {
                            _returnsOnly = !_returnsOnly;
                            if (_returnsOnly) {
                              _selectedPaymentFilter = 'All Payments';
                            }
                            _applyFilters();
                          },
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSm,
                          ),
                          child: Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: _returnsOnly
                                  ? AppColors.dangerLight
                                  : AppColors.background,
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusSm,
                              ),
                              border: Border.all(
                                color: _returnsOnly
                                    ? AppColors.danger
                                    : AppColors.cardBorder,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.assignment_return_outlined,
                                  size: 14,
                                  color: _returnsOnly
                                      ? AppColors.danger
                                      : AppColors.textSecondary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'Returns (${_returns.length})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: _returnsOnly
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: _returnsOnly
                                        ? AppColors.danger
                                        : AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );

                        if (constraints.maxWidth >= 980) {
                          return Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(child: searchField),
                                  const SizedBox(width: 10),
                                  paymentDropdown,
                                  const SizedBox(width: 8),
                                  returnsToggle,
                                  if (_hasActiveFilters) ...[
                                    const SizedBox(width: 8),
                                    TextButton.icon(
                                      onPressed: _resetFilters,
                                      icon: const Icon(
                                        Icons.clear_all_rounded,
                                        size: 15,
                                      ),
                                      label: const Text('Reset Filters'),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  dateChips,
                                  Text(
                                    'Showing ${_filteredSales.length} of ${_sales.length} invoice${_sales.length == 1 ? '' : 's'}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textSecondary,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            searchField,
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                dateChips,
                                paymentDropdown,
                                returnsToggle,
                                if (_hasActiveFilters)
                                  TextButton.icon(
                                    onPressed: _resetFilters,
                                    icon: const Icon(
                                      Icons.clear_all_rounded,
                                      size: 15,
                                    ),
                                    label: const Text('Reset Filters'),
                                  ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 12),

                  // 4 & 6. Desktop Invoice Data Table or Clean Single-CTA Empty State
                  Expanded(
                    child: _filteredSales.isEmpty
                        ? _buildEmptyState()
                        : _buildInvoiceTable(),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildSummaryCard({
    required String label,
    required String value,
    required String subtitle,
    required Color color,
    required Color iconBg,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: AppTheme.cardDecoration(),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            ),
            child: Icon(icon, color: color, size: 18),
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
                    color: color,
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

  Widget _buildDateButton(String key, String label) {
    final active = _selectedDateFilter == key;
    return InkWell(
      onTap: () {
        _selectedDateFilter = key;
        _applyFilters();
      },
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : AppColors.background,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: active ? AppColors.secondary : AppColors.cardBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final bool hasNoSalesAtAll = _sales.isEmpty;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: ErpEmptyState(
          icon: Icons.receipt_long_outlined,
          title: hasNoSalesAtAll
              ? 'No sales recorded yet'
              : 'No invoices found',
          description: hasNoSalesAtAll
              ? 'Complete your first sale to see invoices and sales history here.'
              : 'No sales records match your current search or filters.',
          actionLabel: 'New Sale',
          onAction: _openNewSale,
        ),
      ),
    );
  }

  Widget _buildInvoiceTable() {
    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double tableWidth = constraints.maxWidth > 1060
              ? constraints.maxWidth
              : 1060;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              child: Column(
                children: [
                  // Table Header (9 Recommended Columns)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    color: AppColors.background,
                    child: const Row(
                      children: [
                        Expanded(
                          flex: 15,
                          child: Text(
                            'INVOICE NUMBER',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 15,
                          child: Text(
                            'DATE & TIME',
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
                          flex: 20,
                          child: Text(
                            'ITEMS',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 11,
                          child: Text(
                            'TOTAL AMOUNT',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 10,
                          child: Text(
                            'PAID AMOUNT',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 11,
                          child: Text(
                            'REMAINING',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 12,
                          child: Text(
                            'PAYMENT STATUS',
                            textAlign: TextAlign.center,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        SizedBox(
                          width: 60,
                          child: Text(
                            'ACTIONS',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.cardBorder),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () => _loadData(showFullLoader: false),
                      color: AppColors.primary,
                      child: ListView.separated(
                        itemCount: _filteredSales.length,
                        separatorBuilder: (_, __) => const Divider(
                          height: 1,
                          color: AppColors.cardBorder,
                        ),
                        itemBuilder: (context, idx) =>
                            _buildInvoiceRow(_filteredSales[idx]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildInvoiceRow(Sale sale) {
    final isReturned = sale.isReturned == 1;
    final invoiceNum = InvoiceService.getInvoiceNumber(sale);
    final statusLabel = _paymentStatusForSale(sale);
    final statusStyle = _statusStyleForSale(sale);
    final refunded = isReturned ? _refundedForSale(sale) : 0.0;
    final canRecordPayment =
        !isReturned && sale.dueAmount > 0 && sale.customerId != null;

    return InkWell(
      onTap: () => _showSaleDetailModal(sale),
      hoverColor: AppColors.surfaceHover,
      child: Container(
        color: isReturned
            ? AppColors.dangerLight.withValues(alpha: 0.25)
            : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            // 1. Invoice Number
            Expanded(
              flex: 15,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      invoiceNum,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      sale.paymentMethod,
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

            // 2. Date & Time
            Expanded(
              flex: 15,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  InvoiceService.formatDateTime(sale.saleDate),
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),

            // 3. Customer
            Expanded(
              flex: 16,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sale.customerName?.isNotEmpty == true
                          ? sale.customerName!
                          : 'Walk-in Customer',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (sale.customerPhone?.isNotEmpty == true)
                      Text(
                        sale.customerPhone!,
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

            // 4. Items
            Expanded(
              flex: 20,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                      '${sale.quantity} unit${sale.quantity == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 5. Total Amount
            Expanded(
              flex: 11,
              child: Text(
                DashboardFormatters.currency(sale.totalAmount),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: isReturned
                      ? AppColors.textMuted
                      : AppColors.textPrimary,
                  decoration: isReturned && !_isPartialRefund(sale)
                      ? TextDecoration.lineThrough
                      : null,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),

            // 6. Paid Amount
            Expanded(
              flex: 10,
              child: Text(
                DashboardFormatters.currency(sale.paidAmount),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),

            // 7. Remaining Amount
            Expanded(
              flex: 11,
              child: Text(
                isReturned
                    ? DashboardFormatters.currency(0)
                    : DashboardFormatters.currency(sale.dueAmount),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: !isReturned && sale.dueAmount > 0
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: !isReturned && sale.dueAmount > 0
                      ? AppColors.danger
                      : AppColors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),

            // 8. Payment / Return Status
            Expanded(
              flex: 12,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: statusStyle.bg,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: statusStyle.fg,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isReturned && refunded > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Ref: ${DashboardFormatters.currency(refunded)}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: AppColors.danger,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // 9. Compact Actions Menu
            SizedBox(
              width: 60,
              child: Align(
                alignment: Alignment.centerRight,
                child: PopupMenuButton<_InvoiceRowAction>(
                  tooltip: 'Invoice Actions',
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    side: const BorderSide(color: AppColors.cardBorder),
                  ),
                  onSelected: (action) {
                    switch (action) {
                      case _InvoiceRowAction.view:
                        _showSaleDetailModal(sale);
                        break;
                      case _InvoiceRowAction.print:
                        _invoiceService.openInvoicePreview(context, sale);
                        break;
                      case _InvoiceRowAction.recordPayment:
                        _openRecordPayment();
                        break;
                      case _InvoiceRowAction.processReturn:
                        _processSaleReturn(sale);
                        break;
                    }
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: _InvoiceRowAction.view,
                      child: Row(
                        children: [
                          Icon(
                            Icons.visibility_outlined,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'View Invoice',
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: _InvoiceRowAction.print,
                      child: Row(
                        children: [
                          Icon(
                            Icons.print_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Print Receipt',
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    if (canRecordPayment)
                      const PopupMenuItem(
                        value: _InvoiceRowAction.recordPayment,
                        child: Row(
                          children: [
                            Icon(
                              Icons.payments_outlined,
                              size: 16,
                              color: AppColors.success,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Record Payment',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                    if (!isReturned) ...[
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: _InvoiceRowAction.processReturn,
                        child: Row(
                          children: [
                            Icon(
                              Icons.assignment_return_outlined,
                              size: 16,
                              color: AppColors.danger,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Process Return',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InvoiceStatusStyle {
  final Color fg;
  final Color bg;

  const _InvoiceStatusStyle({required this.fg, required this.bg});
}
