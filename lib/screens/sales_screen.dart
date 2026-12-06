import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../core/theme/app_theme.dart';
import '../database/sale_repository.dart';
import '../models/cart_item_model.dart';
import '../models/dashboard_models.dart';
import '../models/sale_model.dart';
import '../models/sale_return_model.dart';
import '../services/invoice_service.dart';
import '../utils/constants.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/custom_date_range_dialog.dart';
import '../widgets/responsive_scaffold.dart';

enum _InvoiceRowAction { view, print, pdf, recordPayment, processReturn }

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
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

  static final DateFormat _shortDateFmt = DateFormat('dd MMM');
  static final DateFormat _shortDateYearFmt = DateFormat('dd MMM yy');
  static final List<TextInputFormatter> _decimalInputFormatters = [
    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
  ];

  List<Sale> _sales = [];
  List<Sale> _filteredSales = [];
  List<SaleReturn> _returns = [];
  Map<int, List<SaleReturn>> _returnsBySaleId = {};

  bool _isLoading = true;

  // Filters
  String _selectedDateFilter = 'all'; // today, week, month, all, custom
  DateTimeRange? _customDateRange;
  String _selectedPaymentStatus =
      'All Statuses'; // All Statuses, Paid, Partially Paid, Unpaid
  String _selectedPaymentMethod =
      'All Methods'; // All Methods, Cash, Bank Transfer, Card
  bool _returnsOnly = false;
  String _searchQuery = '';

  // Date-scoped KPI Aggregates (following existing sales & returns logic)
  double _totalSalesAmount = 0;
  double _totalProfit = 0;
  int _totalItemsSold = 0;
  int _activeInvoicesCount = 0;
  int _periodReturnsCount = 0;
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
      _selectedPaymentStatus != 'All Statuses' ||
      _selectedPaymentMethod != 'All Methods' ||
      _returnsOnly;

  void _resetFilters() {
    _searchController.clear();
    _searchQuery = '';
    _selectedDateFilter = 'all';
    _customDateRange = null;
    _selectedPaymentStatus = 'All Statuses';
    _selectedPaymentMethod = 'All Methods';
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

      final returnsMap = <int, List<SaleReturn>>{};
      for (final r in returns) {
        returnsMap.putIfAbsent(r.saleId, () => []).add(r);
      }

      _sales = sales;
      _returns = returns;
      _returnsBySaleId = returnsMap;
      _isLoading = false;

      _applyFilters();
    } catch (e) {
      debugPrint('Error loading sales data: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Date Range, Status, Method & Formatting Helpers
  // ---------------------------------------------------------------------------

  bool _matchesSelectedDateRange(DateTime date, DateTime now) {
    if (_selectedDateFilter == 'today') {
      return date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
    }
    if (_selectedDateFilter == 'week') {
      final todayStart = DateTime(now.year, now.month, now.day);
      final sevenDaysAgo = todayStart.subtract(const Duration(days: 6));
      return !date.isBefore(sevenDaysAgo);
    }
    if (_selectedDateFilter == 'month') {
      return date.year == now.year && date.month == now.month;
    }
    if (_selectedDateFilter == 'custom' && _customDateRange != null) {
      final rangeStart = DateTime(
        _customDateRange!.start.year,
        _customDateRange!.start.month,
        _customDateRange!.start.day,
      );
      final rangeEndExclusive = DateTime(
        _customDateRange!.end.year,
        _customDateRange!.end.month,
        _customDateRange!.end.day,
      ).add(const Duration(days: 1));
      return !date.isBefore(rangeStart) && date.isBefore(rangeEndExclusive);
    }
    return true;
  }

  double _refundedForSale(Sale sale) {
    if (sale.id == null) return 0.0;
    final list = _returnsBySaleId[sale.id!] ?? const <SaleReturn>[];
    return list.fold<double>(0.0, (sum, r) => sum + r.totalRefund);
  }

  bool _hasAnyReturn(Sale sale) {
    if (sale.isReturned == 1) return true;
    if (sale.id == null) return false;
    return (_returnsBySaleId[sale.id!] ?? const <SaleReturn>[]).isNotEmpty;
  }

  bool _isPartialRefund(Sale sale) {
    if (!_hasAnyReturn(sale)) return false;
    if (sale.isReturned == 0) return true;
    final refunded = _refundedForSale(sale);
    return refunded > 0 && refunded < (sale.totalAmount - 0.01);
  }

  String _paymentStatusForSale(Sale sale) {
    if (_hasAnyReturn(sale)) {
      return _isPartialRefund(sale) ? 'Partial Return' : 'Returned';
    }
    if (sale.dueAmount <= 0) return 'Paid';
    if (sale.paidAmount > 0) return 'Partially Paid';
    return 'Unpaid';
  }

  String _formatPaymentMethod(String rawMethod) {
    final normalized = rawMethod.trim().toLowerCase();
    if (normalized == 'bank' || normalized == 'bank transfer') {
      return 'Bank Transfer';
    }
    if (normalized == 'card') return 'Card';
    if (normalized == 'cash') return 'Cash';
    if (rawMethod.trim().isEmpty) return 'Cash';
    return rawMethod.trim();
  }

  bool _matchesPaymentMethodFilter(Sale sale, String filter) {
    if (filter == 'All Methods') return true;
    final method = sale.paymentMethod.trim().toLowerCase();
    switch (filter) {
      case 'Cash':
        return method == 'cash';
      case 'Bank Transfer':
        return method == 'bank' || method == 'bank transfer';
      case 'Card':
        return method == 'card';
      default:
        return _formatPaymentMethod(sale.paymentMethod).toLowerCase() ==
            filter.toLowerCase();
    }
  }

  String _customRangeLabel() {
    final range = _customDateRange;
    if (range == null) return 'Custom Range';
    final sameYear = range.start.year == range.end.year;
    final sameDay =
        sameYear &&
        range.start.month == range.end.month &&
        range.start.day == range.end.day;
    if (sameDay) return _shortDateYearFmt.format(range.start);
    if (sameYear && range.start.year == DateTime.now().year) {
      return '${_shortDateFmt.format(range.start)} – ${_shortDateFmt.format(range.end)}';
    }
    return '${_shortDateYearFmt.format(range.start)} – ${_shortDateYearFmt.format(range.end)}';
  }

  String _selectedPeriodCaption() {
    switch (_selectedDateFilter) {
      case 'today':
        return 'Today';
      case 'week':
        return 'Last 7 days';
      case 'month':
        return 'This month';
      case 'custom':
        return _customRangeLabel();
      default:
        return 'All time';
    }
  }

  double _responsiveDialogWidth(double maxWidth) {
    final available = MediaQuery.sizeOf(context).width - 48;
    if (available <= 280) return 280;
    return available < maxWidth ? available : maxWidth;
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initialRange =
        _customDateRange ??
        DateTimeRange(
          start: today.subtract(const Duration(days: 29)),
          end: today,
        );

    final picked = await CustomDateRangeDialog.show(
      context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: today,
      initialRange: initialRange,
    );

    if (picked != null && mounted) {
      _customDateRange = picked;
      _selectedDateFilter = 'custom';
      _applyFilters();
    }
  }

  void _applyFilters() {
    final now = DateTime.now();
    final q = _searchQuery.trim().toLowerCase();
    final qDigits = q.replaceAll(RegExp(r'\D'), '');

    // Compute KPI summaries scoped to the currently selected date range,
    // preserving existing non-returned sales and returns calculation logic.
    double totalAmount = 0;
    double totalProfit = 0;
    int totalItems = 0;
    int activeCount = 0;

    for (final sale in _sales) {
      if (!_matchesSelectedDateRange(sale.saleDate, now)) continue;
      if (sale.isReturned == 0) {
        totalAmount += sale.totalAmount;
        totalProfit += sale.profit;
        totalItems += sale.quantity;
        activeCount++;
      }
    }

    int returnsCount = 0;
    double totalRefunds = 0;
    for (final ret in _returns) {
      if (!_matchesSelectedDateRange(ret.returnDate, now)) continue;
      returnsCount++;
      totalRefunds += ret.totalRefund;
    }

    final filtered = _sales.where((sale) {
      // 1. Date range filter (for returned invoices when Returns filter is active,
      // match either the sale date or its return date so the count stays aligned)
      final bool matchesDate = _matchesSelectedDateRange(sale.saleDate, now);
      bool matchesReturnDate = false;
      if (_returnsOnly && _hasAnyReturn(sale) && sale.id != null) {
        final saleReturns = _returnsBySaleId[sale.id!] ?? const <SaleReturn>[];
        matchesReturnDate = saleReturns.any(
          (r) => _matchesSelectedDateRange(r.returnDate, now),
        );
      }
      if (!matchesDate && !matchesReturnDate) {
        return false;
      }

      // 2. Returns filter
      if (_returnsOnly && !_hasAnyReturn(sale)) {
        return false;
      }

      // 3. Payment status filter
      if (_selectedPaymentStatus != 'All Statuses') {
        if (sale.isReturned == 1) return false;
        final status = _paymentStatusForSale(sale);
        if (status != _selectedPaymentStatus) return false;
      }

      // 4. Payment method filter
      if (!_matchesPaymentMethodFilter(sale, _selectedPaymentMethod)) {
        return false;
      }

      // 5. Search filter (invoice number, product/variant/SKU, customer name, phone)
      if (q.isNotEmpty) {
        final inv = InvoiceService.getInvoiceNumber(sale).toLowerCase();
        final rawInv = (sale.invoiceNo ?? '').toLowerCase();
        final customerName = (sale.customerName?.trim().isNotEmpty ?? false)
            ? sale.customerName!.trim().toLowerCase()
            : 'walk-in customer';
        final customerPhone = (sale.customerPhone ?? '').toLowerCase();
        final phoneDigits = customerPhone.replaceAll(RegExp(r'\D'), '');

        final matchesItem = sale.cartItems.any(
          (it) =>
              it.productName.toLowerCase().contains(q) ||
              (it.variantLabel?.toLowerCase().contains(q) ?? false) ||
              (it.sku?.toLowerCase().contains(q) ?? false) ||
              (it.barcode?.toLowerCase().contains(q) ?? false),
        );

        final matchesPhoneDigits =
            qDigits.length >= 3 && phoneDigits.contains(qDigits);

        final matches =
            inv.contains(q) ||
            rawInv.contains(q) ||
            sale.productName.toLowerCase().contains(q) ||
            matchesItem ||
            customerName.contains(q) ||
            customerPhone.contains(q) ||
            matchesPhoneDigits;
        if (!matches) return false;
      }

      return true;
    }).toList();

    setState(() {
      _totalSalesAmount = totalAmount;
      _totalProfit = totalProfit;
      _totalItemsSold = totalItems;
      _activeInvoicesCount = activeCount;
      _periodReturnsCount = returnsCount;
      _totalRefundedAmount = totalRefunds;
      _filteredSales = filtered;
    });
  }

  // ---------------------------------------------------------------------------
  // Navigation & Invoice Actions (Open POS, Print, PDF, Payment, Return, View)
  // ---------------------------------------------------------------------------

  void _openPos() {
    Navigator.pushNamed(context, '/add_sale').then((_) {
      if (mounted) _loadData();
    });
  }

  Future<void> _printInvoice(Sale sale) async {
    try {
      await _invoiceService.printInvoice(sale);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to print invoice: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  void _openInvoicePdf(Sale sale) {
    _invoiceService.openInvoicePreview(context, sale);
  }

  Future<void> _openRecordPaymentDialog(Sale sale) async {
    if (sale.id == null || sale.isReturned == 1 || sale.dueAmount <= 0) return;

    final invoiceNum = InvoiceService.getInvoiceNumber(sale);
    final amountCtrl = TextEditingController(
      text: sale.dueAmount == sale.dueAmount.roundToDouble()
          ? sale.dueAmount.toStringAsFixed(0)
          : sale.dueAmount.toStringAsFixed(2),
    );
    final notesCtrl = TextEditingController();
    String selectedMethod = 'Cash';
    String? amountError;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final parsedAmount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
            final double remainingAfter = (sale.dueAmount - parsedAmount).clamp(
              0.0,
              sale.dueAmount,
            );

            Future<void> submit() async {
              if (isSaving) return;
              final parsed = double.tryParse(amountCtrl.text.trim());
              if (parsed == null || parsed <= 0) {
                setDialogState(
                  () => amountError = 'Enter a payment amount greater than 0.',
                );
                return;
              }
              if (parsed > sale.dueAmount + 0.009) {
                setDialogState(
                  () => amountError =
                      'Amount cannot exceed due balance (${DashboardFormatters.currency(sale.dueAmount, showDecimals: true)}).',
                );
                return;
              }

              setDialogState(() {
                isSaving = true;
                amountError = null;
              });

              try {
                await _saleRepo.recordInvoicePayment(
                  sale: sale,
                  amount: parsed,
                  paymentMethod: selectedMethod,
                  notes: notesCtrl.text.trim().isNotEmpty
                      ? notesCtrl.text.trim()
                      : null,
                );
                if (!dialogCtx.mounted) return;
                Navigator.of(dialogCtx).pop();
                await _loadData();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Payment of ${DashboardFormatters.currency(parsed, showDecimals: true)} recorded for $invoiceNum.',
                    ),
                    backgroundColor: AppColors.success,
                  ),
                );
              } catch (e) {
                if (dialogCtx.mounted) {
                  setDialogState(() {
                    isSaving = false;
                    amountError = 'Failed to record payment: $e';
                  });
                }
              }
            }

            const methods = <({String value, String label})>[
              (value: 'Cash', label: 'Cash'),
              (value: 'Bank', label: 'Bank Transfer'),
              (value: 'Card', label: 'Card'),
            ];

            return AlertDialog(
              backgroundColor: AppColors.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                side: const BorderSide(color: AppColors.cardBorder),
              ),
              title: const Row(
                children: [
                  Icon(
                    Icons.payments_outlined,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Record Payment',
                      style: AppTheme.cardTitleStyle,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: _responsiveDialogWidth(420),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(11),
                        decoration: AppTheme.subtlePanelDecoration(),
                        child: Column(
                          children: [
                            _detailAmountRow('Invoice', invoiceNum),
                            _detailAmountRow(
                              'Customer',
                              sale.customerName?.isNotEmpty == true
                                  ? sale.customerName!
                                  : 'Walk-in Customer',
                            ),
                            _detailAmountRow(
                              'Invoice Total',
                              DashboardFormatters.currency(
                                sale.totalAmount,
                                showDecimals: true,
                              ),
                            ),
                            _detailAmountRow(
                              'Paid So Far',
                              DashboardFormatters.currency(
                                sale.paidAmount,
                                showDecimals: true,
                              ),
                              valueColor: AppColors.success,
                            ),
                            _detailAmountRow(
                              'Remaining Due',
                              DashboardFormatters.currency(
                                sale.dueAmount,
                                showDecimals: true,
                              ),
                              valueColor: AppColors.danger,
                              isBold: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: amountCtrl,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: _decimalInputFormatters,
                        onChanged: (_) => setDialogState(() {
                          amountError = null;
                        }),
                        onSubmitted: (_) => submit(),
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Payment Amount (${AppStrings.currency}) *',
                          prefixText: '${AppStrings.currency} ',
                          errorText: amountError,
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Payment Method',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          for (int i = 0; i < methods.length; i++)
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: i == methods.length - 1 ? 0 : 6,
                                ),
                                child: InkWell(
                                  onTap: () => setDialogState(
                                    () => selectedMethod = methods[i].value,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.radiusSm,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 7,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: selectedMethod == methods[i].value
                                          ? AppColors.secondary
                                          : AppColors.surface,
                                      borderRadius: BorderRadius.circular(
                                        AppTheme.radiusSm,
                                      ),
                                      border: Border.all(
                                        color:
                                            selectedMethod == methods[i].value
                                            ? AppColors.secondary
                                            : AppColors.cardBorder,
                                      ),
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        methods[i].label,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight:
                                              selectedMethod == methods[i].value
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                          color:
                                              selectedMethod == methods[i].value
                                              ? Colors.white
                                              : AppColors.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: notesCtrl,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12.5,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Notes (Optional)',
                          hintText: 'e.g. Receipt reference or cash received',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: remainingAfter <= 0.009
                              ? AppColors.successLight
                              : AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSm,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                remainingAfter <= 0.009
                                    ? 'Invoice will be marked Paid'
                                    : 'Remaining due after payment:',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: remainingAfter <= 0.009
                                      ? AppColors.success
                                      : AppColors.primaryDark,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              DashboardFormatters.currency(
                                remainingAfter,
                                showDecimals: true,
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: remainingAfter <= 0.009
                                    ? AppColors.success
                                    : AppColors.primaryDark,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving
                      ? null
                      : () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSaving ? null : submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                  child: Text(isSaving ? 'Saving...' : 'Save Payment'),
                ),
              ],
            );
          },
        );
      },
    );

    amountCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _processSaleReturn(Sale sale) async {
    if (sale.id == null || sale.isReturned == 1) return;

    SaleReturnSummary summary;
    try {
      summary = await _saleRepo.getSaleReturnSummary(sale.id!);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to load return details: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    if (!mounted) return;
    if (summary.isFullyReturned) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This invoice has already been fully returned.'),
          backgroundColor: AppColors.warning,
        ),
      );
      await _loadData(showFullLoader: false);
      return;
    }

    final baseItems = sale.cartItems.isNotEmpty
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

    final returnableItems = <({CartItem item, int remainingQty})>[];
    for (final item in baseItems) {
      final rem = summary.remainingForItem(item.productId, item.variantId);
      if (rem > 0) {
        returnableItems.add((item: item, remainingQty: rem));
      }
    }

    if (returnableItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No returnable quantities remain on this invoice.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    final int? restockedCount = await showDialog<int>(
      context: context,
      builder: (dialogCtx) => _SaleReturnDialog(
        sale: sale,
        summary: summary,
        returnableItems: returnableItems,
        dialogWidth: _responsiveDialogWidth(480),
        decimalInputFormatters: _decimalInputFormatters,
        saleRepo: _saleRepo,
      ),
    );

    if (restockedCount != null && restockedCount > 0 && mounted) {
      await _loadData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Return recorded. $restockedCount unit(s) restocked.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
    }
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
    final canRecordPayment = sale.isReturned == 0 && sale.dueAmount > 0;

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: const BorderSide(color: AppColors.cardBorder),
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
              _buildStatusPill(statusLabel, statusStyle),
            ],
          ),
          content: SizedBox(
            width: _responsiveDialogWidth(510),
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
                    'Customer: ${sale.customerName?.isNotEmpty == true ? sale.customerName : 'Walk-in Customer'}${sale.customerPhone?.isNotEmpty == true ? ' • ${sale.customerPhone}' : ''}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Payment Method: ${_formatPaymentMethod(sale.paymentMethod)}',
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
                        padding: const EdgeInsets.symmetric(vertical: 3.5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${it.productName} × ${it.quantity} ${it.unit}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  if ((it.variantLabel?.trim().isNotEmpty ??
                                          false) ||
                                      (it.sku?.trim().isNotEmpty ?? false))
                                    Text(
                                      [
                                        if (it.variantLabel?.trim().isNotEmpty ??
                                            false)
                                          it.variantLabel!.trim(),
                                        if (it.sku?.trim().isNotEmpty ?? false)
                                          'SKU: ${it.sku!.trim()}',
                                      ].join(' • '),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              DashboardFormatters.currency(
                                it.subtotal,
                                showDecimals: true,
                              ),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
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
                        const SizedBox(width: 10),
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
                      'Due Amount',
                      DashboardFormatters.currency(
                        sale.dueAmount,
                        showDecimals: true,
                      ),
                      valueColor: AppColors.danger,
                      isBold: true,
                    ),
                  if (_hasAnyReturn(sale)) ...[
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
            if (canRecordPayment)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _openRecordPaymentDialog(sale);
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
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _openInvoicePdf(sale);
              },
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
              label: const Text('PDF'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _printInvoice(sale);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
              ),
              icon: const Icon(Icons.print_outlined, size: 15),
              label: const Text('Print'),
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
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: isBold ? 13 : 12,
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
                color: isBold ? AppColors.textPrimary : AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            value,
            textAlign: TextAlign.right,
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
    if (_hasAnyReturn(sale)) {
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

  Widget _buildStatusPill(String label, _InvoiceStatusStyle style) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: style.bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5.5,
            height: 5.5,
            decoration: BoxDecoration(color: style.fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: style.fg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 1. Header
  // ---------------------------------------------------------------------------

  Widget _buildPageHeader(BuildContext context) {
    final bool isWide = MediaQuery.sizeOf(context).width >= 900;
    final AppShellScope? shell = AppShellScope.maybeOf(context);

    return Container(
      height: 68,
      padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 16),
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
              onPressed: () {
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
                  'Sales & Invoices',
                  style: TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                    letterSpacing: -0.25,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1.5),
                Text(
                  'Manage sales, invoices, payments and returns.',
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
          ElevatedButton.icon(
            onPressed: _openPos,
            icon: const Icon(Icons.point_of_sale_rounded, size: 16),
            label: const Text('Open POS'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
              minimumSize: const Size(0, 38),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Main Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final periodCaption = _selectedPeriodCaption();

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
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 2. Four Balanced KPI Summary Cards (Date-Range Scoped)
                  _buildSummaryRow(periodCaption),

                  const SizedBox(height: 12),

                  // 3. Compact Search & Filter Bar
                  _buildFilterBar(),

                  // Subtle Invoice Count consistently positioned below filter controls
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Showing ${_filteredSales.length} of ${_sales.length} invoice${_sales.length == 1 ? '' : 's'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textMuted,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 4 & 5. Desktop Sales Table or Compact Empty State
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

  // ---------------------------------------------------------------------------
  // 2. Summary Cards
  // ---------------------------------------------------------------------------

  Widget _buildSummaryRow(String periodCaption) {
    final cards = [
      _buildSummaryCard(
        label: 'Gross Sales',
        value: DashboardFormatters.currency(_totalSalesAmount),
        subtitle:
            '$_activeInvoicesCount active invoice${_activeInvoicesCount == 1 ? '' : 's'} • $periodCaption',
        valueColor: AppColors.secondary,
        iconColor: AppColors.primary,
        iconBg: AppColors.primaryLight,
        icon: Icons.payments_outlined,
      ),
      _buildSummaryCard(
        label: 'Net Profit',
        value: DashboardFormatters.currency(_totalProfit),
        subtitle: 'Profit on active sales • $periodCaption',
        valueColor: _totalProfit > 0
            ? AppColors.success
            : (_totalProfit < 0 ? AppColors.danger : AppColors.secondary),
        iconColor: AppColors.success,
        iconBg: AppColors.successLight,
        icon: Icons.trending_up_rounded,
      ),
      _buildSummaryCard(
        label: 'Units Sold',
        value: '$_totalItemsSold',
        subtitle: 'Total quantity sold • $periodCaption',
        valueColor: AppColors.secondary,
        iconColor: AppColors.secondary,
        iconBg: AppColors.surfaceSubtle,
        icon: Icons.inventory_2_outlined,
      ),
      _buildSummaryCard(
        label: 'Sales Returns',
        value: '$_periodReturnsCount',
        subtitle: _totalRefundedAmount > 0
            ? 'Refunded ${DashboardFormatters.currency(_totalRefundedAmount)} • $periodCaption'
            : 'No returns • $periodCaption',
        valueColor: _periodReturnsCount > 0
            ? AppColors.danger
            : AppColors.secondary,
        iconColor: AppColors.danger,
        iconBg: AppColors.dangerLight,
        icon: Icons.assignment_return_outlined,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 780) {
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

  Widget _buildSummaryCard({
    required String label,
    required String value,
    required String subtitle,
    required Color valueColor,
    required Color iconColor,
    required Color iconBg,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                ),
                child: Icon(icon, color: iconColor, size: 16),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: valueColor,
              letterSpacing: -0.3,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 3. Compact Search & Filter Bar
  // ---------------------------------------------------------------------------

  Widget _buildFilterBar() {
    return Container(
      padding: const EdgeInsets.all(14),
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
                    'Search by invoice number, product, customer name or phone...',
                hintStyle: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 17,
                  color: AppColors.textMuted,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 38,
                  minHeight: 38,
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 15),
                        tooltip: 'Clear search',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 34,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          _searchQuery = '';
                          _applyFilters();
                        },
                      )
                    : null,
                filled: true,
                fillColor: AppColors.background,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  borderSide: const BorderSide(color: AppColors.cardBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  borderSide: const BorderSide(color: AppColors.cardBorder),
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

          final statusControl = _SalesFilterDropdown(
            value: _selectedPaymentStatus,
            options: const ['All Statuses', 'Paid', 'Partially Paid', 'Unpaid'],
            onChanged: (v) {
              _selectedPaymentStatus = v;
              if (v != 'All Statuses') {
                _returnsOnly = false;
              }
              _applyFilters();
            },
          );

          final methodControl = _SalesFilterDropdown(
            value: _selectedPaymentMethod,
            options: const ['All Methods', 'Cash', 'Bank Transfer', 'Card'],
            onChanged: (v) {
              _selectedPaymentMethod = v;
              _applyFilters();
            },
          );

          final returnsToggle = InkWell(
            onTap: () {
              _returnsOnly = !_returnsOnly;
              if (_returnsOnly) {
                _selectedPaymentStatus = 'All Statuses';
              }
              _applyFilters();
            },
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: _returnsOnly
                    ? AppColors.dangerLight
                    : AppColors.background,
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                border: Border.all(
                  color: _returnsOnly ? AppColors.danger : AppColors.cardBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.assignment_return_outlined,
                    size: 14.5,
                    color: _returnsOnly
                        ? AppColors.danger
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Returns ($_periodReturnsCount)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: _returnsOnly
                          ? FontWeight.w700
                          : FontWeight.w600,
                      color: _returnsOnly
                          ? AppColors.danger
                          : AppColors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          );

          final resetButton = InkWell(
            onTap: _resetFilters,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              decoration: BoxDecoration(
                color: AppColors.primaryLight.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.25),
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.refresh_rounded,
                    size: 14,
                    color: AppColors.primaryDark,
                  ),
                  SizedBox(width: 5),
                  Text(
                    'Reset Filters',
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

          final dateSegment = Container(
            height: 34,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildDateSegmentItem('today', 'Today'),
                const SizedBox(width: 2),
                _buildDateSegmentItem('week', '7 Days'),
                const SizedBox(width: 2),
                _buildDateSegmentItem('month', 'This Month'),
                const SizedBox(width: 2),
                _buildDateSegmentItem('all', 'All Time'),
              ],
            ),
          );

          final customDateChip = _buildCustomDateButton();

          // Balanced 2-row desktop layout (fits standard laptops & wide desktops cleanly)
          if (constraints.maxWidth >= 740) {
            final double dropdownWidth = constraints.maxWidth >= 960
                ? 152
                : 138;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: searchField),
                    const SizedBox(width: 8),
                    SizedBox(width: dropdownWidth, child: statusControl),
                    const SizedBox(width: 8),
                    SizedBox(width: dropdownWidth, child: methodControl),
                    const SizedBox(width: 8),
                    returnsToggle,
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    dateSegment,
                    const SizedBox(width: 8),
                    customDateChip,
                    const Spacer(),
                    if (_hasActiveFilters) resetButton,
                  ],
                ),
              ],
            );
          }

          // Clean responsive tablet / narrow fallback
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              searchField,
              const SizedBox(height: 10),
              if (constraints.maxWidth >= 470)
                Row(
                  children: [
                    Expanded(child: statusControl),
                    const SizedBox(width: 8),
                    Expanded(child: methodControl),
                    const SizedBox(width: 8),
                    returnsToggle,
                  ],
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(width: 146, child: statusControl),
                    SizedBox(width: 146, child: methodControl),
                    returnsToggle,
                  ],
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        dateSegment,
                        const SizedBox(width: 8),
                        customDateChip,
                      ],
                    ),
                  ),
                  if (_hasActiveFilters) resetButton,
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDateSegmentItem(String key, String label) {
    final active = _selectedDateFilter == key;
    return InkWell(
      onTap: () {
        _selectedDateFilter = key;
        if (key != 'custom') {
          _customDateRange = null;
        }
        _applyFilters();
      },
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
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

  Widget _buildCustomDateButton() {
    final active = _selectedDateFilter == 'custom' && _customDateRange != null;
    return InkWell(
      onTap: _pickCustomDateRange,
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: active ? AppColors.primaryLight : AppColors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(
            color: active ? AppColors.primary : AppColors.cardBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.calendar_today_outlined,
              size: 13.5,
              color: active ? AppColors.primaryDark : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              _customRangeLabel(),
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? AppColors.primaryDark : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 5. Compact, Vertically Balanced Empty States
  // ---------------------------------------------------------------------------

  Widget _buildEmptyState() {
    final bool hasNoSalesAtAll = _sales.isEmpty;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          decoration: AppTheme.cardDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Icon(
                  hasNoSalesAtAll
                      ? Icons.receipt_long_outlined
                      : Icons.search_off_rounded,
                  size: 22,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                hasNoSalesAtAll
                    ? 'No Sales Recorded Yet'
                    : 'No Matching Invoices Found',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                hasNoSalesAtAll
                    ? 'Your completed sales and invoices will appear here.'
                    : 'Try adjusting your search or selected filters.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              if (!hasNoSalesAtAll) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _resetFilters,
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('Clear Filters'),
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
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Desktop Sales Records Table
  // ---------------------------------------------------------------------------

  Widget _buildInvoiceTable() {
    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double tableWidth = constraints.maxWidth > 1100
              ? constraints.maxWidth
              : 1100;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              child: Column(
                children: [
                  // Clean Table Header (9 Columns)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    color: AppColors.background,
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
                          flex: 15,
                          child: Text(
                            'CUSTOMER',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 14,
                          child: Text('DATE', style: AppTheme.tableHeaderStyle),
                        ),
                        Expanded(
                          flex: 19,
                          child: Text(
                            'ITEMS',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 10,
                          child: Text(
                            'TOTAL',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 10,
                          child: Text(
                            'PAID',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 10,
                          child: Text(
                            'DUE',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 13,
                          child: Text(
                            'PAYMENT STATUS',
                            textAlign: TextAlign.center,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        SizedBox(
                          width: 126,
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
    final canRecordPayment = !isReturned && sale.dueAmount > 0;

    return InkWell(
      onTap: () => _showSaleDetailModal(sale),
      hoverColor: AppColors.surfaceHover,
      child: Container(
        color: isReturned
            ? AppColors.dangerLight.withValues(alpha: 0.2)
            : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            // 1. Invoice Number + Payment Method
            Expanded(
              flex: 14,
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
                        color: AppColors.secondary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _formatPaymentMethod(sale.paymentMethod),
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
            ),

            // 2. Customer
            Expanded(
              flex: 15,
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
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ),

            // 3. Date
            Expanded(
              flex: 14,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  InvoiceService.formatDateTime(sale.saleDate),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),

            // 4. Items
            Expanded(
              flex: 19,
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
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 5. Total Amount
            Expanded(
              flex: 10,
              child: Text(
                DashboardFormatters.currency(sale.totalAmount),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: isReturned
                      ? AppColors.textMuted
                      : AppColors.secondary,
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
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: !isReturned && sale.paidAmount > 0
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),

            // 7. Due Amount
            Expanded(
              flex: 10,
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

            // 8. Payment Status
            Expanded(
              flex: 13,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildStatusPill(statusLabel, statusStyle),
                  if (isReturned && refunded > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Refund: ${DashboardFormatters.currency(refunded)}',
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

            // 9. Actions
            SizedBox(
              width: 126,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _rowActionIcon(
                    icon: Icons.visibility_outlined,
                    tooltip: 'View Details',
                    color: AppColors.textSecondary,
                    onTap: () => _showSaleDetailModal(sale),
                  ),
                  _rowActionIcon(
                    icon: Icons.print_outlined,
                    tooltip: 'Print',
                    color: AppColors.primary,
                    onTap: () => _printInvoice(sale),
                  ),
                  _rowActionIcon(
                    icon: Icons.picture_as_pdf_outlined,
                    tooltip: 'View / Save PDF',
                    color: AppColors.secondary,
                    onTap: () => _openInvoicePdf(sale),
                  ),
                  PopupMenuButton<_InvoiceRowAction>(
                    tooltip: 'More Actions',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 168),
                    color: AppColors.surface,
                    surfaceTintColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      side: const BorderSide(color: AppColors.cardBorder),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.all(5),
                      child: Icon(
                        Icons.more_vert_rounded,
                        size: 17,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    onSelected: (action) {
                      switch (action) {
                        case _InvoiceRowAction.view:
                          _showSaleDetailModal(sale);
                          break;
                        case _InvoiceRowAction.print:
                          _printInvoice(sale);
                          break;
                        case _InvoiceRowAction.pdf:
                          _openInvoicePdf(sale);
                          break;
                        case _InvoiceRowAction.recordPayment:
                          _openRecordPaymentDialog(sale);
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
                              'View Details',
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
                            Text('Print', style: TextStyle(fontSize: 12.5)),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: _InvoiceRowAction.pdf,
                        child: Row(
                          children: [
                            Icon(
                              Icons.picture_as_pdf_outlined,
                              size: 16,
                              color: AppColors.secondary,
                            ),
                            SizedBox(width: 8),
                            Text('PDF', style: TextStyle(fontSize: 12.5)),
                          ],
                        ),
                      ),
                      if (canRecordPayment) ...[
                        const PopupMenuDivider(),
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
                      ],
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
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rowActionIcon({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(icon, size: 16, color: color),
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

/// Compact desktop dropdown using [OverlayPortal] so menus always open cleanly
/// below the trigger without covering adjacent filter controls or headers.
class _SalesFilterDropdown extends StatefulWidget {
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  const _SalesFilterDropdown({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  State<_SalesFilterDropdown> createState() => _SalesFilterDropdownState();
}

class _SalesFilterDropdownState extends State<_SalesFilterDropdown> {
  final OverlayPortalController _overlayController = OverlayPortalController();
  final LayerLink _layerLink = LayerLink();
  final Object _tapRegionGroupId = Object();

  bool _isHovered = false;
  bool _isOpen = false;
  bool _openUpward = false;
  double _menuWidth = 148;

  void _toggleMenu() {
    if (_isOpen) {
      _closeMenu();
      return;
    }

    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox != null) {
      final offset = renderBox.localToGlobal(Offset.zero);
      final screenHeight = MediaQuery.sizeOf(context).height;
      final spaceBelow = screenHeight - (offset.dy + renderBox.size.height);
      _menuWidth = renderBox.size.width;
      _openUpward = spaceBelow < 180;
    }

    setState(() => _isOpen = true);
    _overlayController.show();
  }

  void _closeMenu() {
    if (!_isOpen) return;
    _overlayController.hide();
    if (mounted) {
      setState(() => _isOpen = false);
    }
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    return Positioned(
      left: 0,
      top: 0,
      width: _menuWidth,
      child: CompositedTransformFollower(
        link: _layerLink,
        showWhenUnlinked: false,
        targetAnchor: _openUpward ? Alignment.topLeft : Alignment.bottomLeft,
        followerAnchor: _openUpward ? Alignment.bottomLeft : Alignment.topLeft,
        offset: Offset(0, _openUpward ? -4 : 4),
        child: TapRegion(
          groupId: _tapRegionGroupId,
          onTapOutside: (_) => _closeMenu(),
          child: Material(
            color: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            elevation: 6,
            shadowColor: AppColors.secondary.withValues(alpha: 0.12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              side: const BorderSide(color: AppColors.cardBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.options.map((opt) {
                  final isSelected = opt == widget.value;
                  return InkWell(
                    onTap: () {
                      _closeMenu();
                      widget.onChanged(opt);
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
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 11),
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
                    AnimatedRotation(
                      turns: _isOpen ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 140),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: _isOpen || isFiltered
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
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

class _SaleReturnDialog extends StatefulWidget {
  final Sale sale;
  final SaleReturnSummary summary;
  final List<({CartItem item, int remainingQty})> returnableItems;
  final double dialogWidth;
  final List<TextInputFormatter> decimalInputFormatters;
  final SaleRepository saleRepo;

  const _SaleReturnDialog({
    required this.sale,
    required this.summary,
    required this.returnableItems,
    required this.dialogWidth,
    required this.decimalInputFormatters,
    required this.saleRepo,
  });

  @override
  State<_SaleReturnDialog> createState() => _SaleReturnDialogState();
}

class _SaleReturnDialogState extends State<_SaleReturnDialog> {
  late final TextEditingController _reasonController;
  late final TextEditingController _refundAmountController;
  late final List<int> _selectedQuantities;
  bool _refundManuallyEdited = false;
  bool _isSubmitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _reasonController = TextEditingController();
    _selectedQuantities = widget.returnableItems
        .map((entry) => entry.remainingQty)
        .toList();
    final initialRefund = _suggestedRefund();
    _refundAmountController = TextEditingController(
      text: _formatAmount(initialRefund),
    );
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _refundAmountController.dispose();
    super.dispose();
  }

  String _formatAmount(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(2);
  }

  bool get _isFullRemainingSelection {
    for (int i = 0; i < widget.returnableItems.length; i++) {
      if (_selectedQuantities[i] < widget.returnableItems[i].remainingQty) {
        return false;
      }
    }
    return true;
  }

  double _selectedItemsValue() {
    double sum = 0.0;
    for (int i = 0; i < widget.returnableItems.length; i++) {
      sum += widget.returnableItems[i].item.unitPrice * _selectedQuantities[i];
    }
    return sum;
  }

  double _suggestedRefund() {
    final maxAllowed = widget.summary.remainingRefundableAmount;
    if (_isFullRemainingSelection && widget.summary.priorRefundedTotal <= 0) {
      final paid = widget.sale.paidAmount;
      return paid <= maxAllowed ? paid : maxAllowed;
    }
    final selectedVal = _selectedItemsValue();
    return selectedVal <= maxAllowed ? selectedVal : maxAllowed;
  }

  double _estimatedBalanceDeduct() {
    if (widget.sale.customerId == null || widget.sale.dueAmount <= 0) {
      return 0.0;
    }
    if (_isFullRemainingSelection) {
      return widget.sale.dueAmount;
    }
    final selectedVal = _selectedItemsValue();
    return selectedVal <= widget.sale.dueAmount
        ? selectedVal
        : widget.sale.dueAmount;
  }

  void _updateQuantity(int index, int nextQty) {
    final maxQty = widget.returnableItems[index].remainingQty;
    final clamped = nextQty.clamp(0, maxQty);
    setState(() {
      _selectedQuantities[index] = clamped;
      _errorText = null;
      if (!_refundManuallyEdited) {
        _refundAmountController.text = _formatAmount(_suggestedRefund());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final sale = widget.sale;
    final balanceDeduct = _estimatedBalanceDeduct();

    return AlertDialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        side: const BorderSide(color: AppColors.cardBorder),
      ),
      title: const Row(
        children: [
          Icon(
            Icons.assignment_return_outlined,
            color: AppColors.danger,
            size: 20,
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text('Process Sale Return', style: AppTheme.cardTitleStyle),
          ),
        ],
      ),
      content: SizedBox(
        width: widget.dialogWidth,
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
                      'Select Quantities to Restock',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (int i = 0; i < widget.returnableItems.length; i++) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.returnableItems[i].item.displayName,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    'Max returnable: ${widget.returnableItems[i].remainingQty} ${widget.returnableItems[i].item.unit} • ${DashboardFormatters.currency(widget.returnableItems[i].item.unitPrice)} each',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed:
                                  _isSubmitting || _selectedQuantities[i] <= 0
                                  ? null
                                  : () => _updateQuantity(
                                      i,
                                      _selectedQuantities[i] - 1,
                                    ),
                              icon: const Icon(
                                Icons.remove_circle_outline_rounded,
                                size: 18,
                              ),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                            ),
                            SizedBox(
                              width: 28,
                              child: Text(
                                '${_selectedQuantities[i]}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed:
                                  _isSubmitting ||
                                      _selectedQuantities[i] >=
                                          widget.returnableItems[i].remainingQty
                                  ? null
                                  : () => _updateQuantity(
                                      i,
                                      _selectedQuantities[i] + 1,
                                    ),
                              icon: const Icon(
                                Icons.add_circle_outline_rounded,
                                size: 18,
                              ),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (balanceDeduct > 0) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.warningLight,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: Text(
                    'Up to ${DashboardFormatters.currency(balanceDeduct, showDecimals: true)} of unpaid due will be deducted from the customer balance.',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _refundAmountController,
                enabled: !_isSubmitting,
                onChanged: (_) {
                  _refundManuallyEdited = true;
                  if (_errorText != null) setState(() => _errorText = null);
                },
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
                inputFormatters: widget.decimalInputFormatters,
                decoration: InputDecoration(
                  labelText: 'Refund Amount (${AppStrings.currency}) *',
                  prefixText: '${AppStrings.currency} ',
                  errorText: _errorText,
                  isDense: true,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _reasonController,
                enabled: !_isSubmitting,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 12.5,
                ),
                decoration: const InputDecoration(
                  labelText: 'Return Reason',
                  hintText: 'e.g. Defective item, customer exchange',
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isSubmitting
              ? null
              : () async {
                  final itemsToReturn = <CartItem>[];
                  int totalUnits = 0;
                  for (int i = 0; i < widget.returnableItems.length; i++) {
                    final qty = _selectedQuantities[i];
                    if (qty > 0) {
                      itemsToReturn.add(
                        widget.returnableItems[i].item.copyWith(quantity: qty),
                      );
                      totalUnits += qty;
                    }
                  }
                  if (itemsToReturn.isEmpty) {
                    setState(
                      () => _errorText =
                          'Select at least 1 unit to return.',
                    );
                    return;
                  }

                  final refund = double.tryParse(
                    _refundAmountController.text.trim(),
                  );
                  if (refund == null || refund < 0) {
                    setState(
                      () => _errorText = 'Enter a valid non-negative refund.',
                    );
                    return;
                  }
                  if (refund > widget.summary.remainingRefundableAmount + 0.01) {
                    setState(
                      () => _errorText =
                          'Refund cannot exceed remaining refundable amount (${DashboardFormatters.currency(widget.summary.remainingRefundableAmount)}).',
                    );
                    return;
                  }

                  setState(() {
                    _isSubmitting = true;
                    _errorText = null;
                  });

                  final ret = SaleReturn(
                    saleId: sale.id!,
                    invoiceNo: InvoiceService.getInvoiceNumber(sale),
                    customerName: sale.customerName ?? 'Walk-in Customer',
                    totalRefund: refund,
                    reason: _reasonController.text.trim().isNotEmpty
                        ? _reasonController.text.trim()
                        : 'Customer Return',
                    itemsJson: CartItem.encodeList(itemsToReturn),
                  );

                  try {
                    await widget.saleRepo.addSaleReturn(
                      ret,
                      itemsToReturn,
                      customerBalanceDeduct: balanceDeduct,
                    );
                  } catch (e) {
                    if (!mounted) return;
                    setState(() {
                      _isSubmitting = false;
                      _errorText = e
                          .toString()
                          .replaceFirst('Bad state: ', '')
                          .replaceFirst('Invalid argument(s): ', '');
                    });
                    return;
                  }

                  if (!context.mounted) return;
                  Navigator.pop(context, totalUnits);
                },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.danger,
            foregroundColor: Colors.white,
            elevation: 0,
          ),
          child: Text(_isSubmitting ? 'Processing...' : 'Confirm Return'),
        ),
      ],
    );
  }
}
