import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../database/product_repository.dart';
import '../database/purchase_repository.dart';
import '../database/supplier_repository.dart';
import '../models/compatibility_models.dart';
import '../models/dashboard_models.dart';
import '../models/product_model.dart';
import '../models/purchase_model.dart';
import '../models/supplier_model.dart';
import '../utils/constants.dart';
import '../utils/costing_utils.dart';
import '../utils/inventory_exceptions.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/custom_date_range_dialog.dart';
import '../widgets/responsive_scaffold.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen>
    with SingleTickerProviderStateMixin, AppShellTabRefreshMixin<PurchasesScreen> {
  @override
  String get shellTabRoute => '/purchases';

  @override
  void onShellTabRefreshed() => _loadData(showFullLoader: false);

  static final DateFormat _dateFmt = DateFormat('dd MMM yyyy');
  static final DateFormat _shortDateFmt = DateFormat('dd MMM');
  static final DateFormat _shortDateYearFmt = DateFormat('dd MMM yy');
  static final DateFormat _monthNameFmt = DateFormat('MMMM');
  static final List<TextInputFormatter> _intFormatters = [
    FilteringTextInputFormatter.digitsOnly,
  ];
  static final List<TextInputFormatter> _decimalFormatters = [
    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
  ];

  final PurchaseRepository _purchaseRepo = PurchaseRepository();
  final SupplierRepository _supplierRepo = SupplierRepository();
  final ProductRepository _productRepo = ProductRepository();
  final CompatibilityRepository _compatRepo = CompatibilityRepository();

  final TextEditingController _purchaseSearchController =
      TextEditingController();
  final TextEditingController _supplierSearchController =
      TextEditingController();

  late TabController _tabController;

  List<Purchase> _purchases = [];
  List<Purchase> _filteredPurchases = [];
  List<PurchaseReturn> _purchaseReturns = [];
  Map<int, double> _returnedAmountByPurchaseId = {};
  Map<int, List<PurchaseReturn>> _returnsByPurchaseId = {};
  List<Supplier> _suppliers = [];
  List<Supplier> _filteredSuppliers = [];
  List<Product> _products = [];
  Map<int, List<SellableProductVariant>> _variantsMap = {};

  // Purchases tab filters
  String _purchaseSearchQuery = '';
  String _selectedDateFilter = 'all'; // today, week, month, all, custom
  DateTimeRange? _customDateRange;
  String _selectedStatusFilter =
      'All Statuses'; // All Statuses, Paid, Partial, Due, Returned

  // Suppliers tab search
  String _supplierSearchQuery = '';

  bool _isLoading = true;
  double _totalSupplierBalance = 0.0;
  double _totalPurchasesAmount = 0.0;
  double _thisMonthPurchasesAmount = 0.0;
  int _thisMonthPurchasesCount = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData(showFullLoader: true);
  }

  @override
  void dispose() {
    _purchaseSearchController.dispose();
    _supplierSearchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  bool get _hasActivePurchaseFilters =>
      _purchaseSearchQuery.isNotEmpty ||
      _selectedDateFilter != 'all' ||
      _selectedStatusFilter != 'All Statuses';

  bool get _hasActiveSupplierFilters => _supplierSearchQuery.isNotEmpty;

  void _resetPurchaseFilters() {
    _purchaseSearchController.clear();
    _purchaseSearchQuery = '';
    _selectedDateFilter = 'all';
    _customDateRange = null;
    _selectedStatusFilter = 'All Statuses';
    _applyFilters();
  }

  void _resetSupplierFilters() {
    _supplierSearchController.clear();
    _supplierSearchQuery = '';
    _applyFilters();
  }

  Future<void> _loadData({bool showFullLoader = false}) async {
    if (showFullLoader) {
      setState(() => _isLoading = true);
    }
    try {
      final results = await Future.wait<dynamic>([
        _purchaseRepo.getAllPurchases(),
        _purchaseRepo.getAllPurchaseReturns(),
        _supplierRepo.getAllSuppliers(),
        _productRepo.getAllProducts(),
        _supplierRepo.getTotalSupplierBalance(),
        _purchaseRepo.getTotalPurchasesAmount(),
        _compatRepo.getVariantsMapForAllProducts(),
      ]);

      if (!mounted) return;
      final purchases = results[0] as List<Purchase>;
      final returns = results[1] as List<PurchaseReturn>;
      final suppliers = results[2] as List<Supplier>;
      final products = results[3] as List<Product>;
      final totalBalance = results[4] as double;
      final totalPurchases = results[5] as double;
      final variantsMap = results[6] as Map<int, List<SellableProductVariant>>;

      final returnedMap = <int, double>{};
      final returnsByPo = <int, List<PurchaseReturn>>{};
      for (final r in returns) {
        if (r.purchaseId != null) {
          returnedMap[r.purchaseId!] =
              (returnedMap[r.purchaseId!] ?? 0.0) + r.totalAmount;
          returnsByPo.putIfAbsent(r.purchaseId!, () => []).add(r);
        }
      }

      final now = DateTime.now();
      double monthTotal = 0.0;
      int monthCount = 0;
      for (final po in purchases) {
        if (po.purchaseDate.year == now.year &&
            po.purchaseDate.month == now.month) {
          monthTotal += po.totalAmount;
          monthCount++;
        }
      }

      _purchases = purchases;
      _purchaseReturns = returns;
      _returnedAmountByPurchaseId = returnedMap;
      _returnsByPurchaseId = returnsByPo;
      _suppliers = suppliers;
      _products = products;
      _variantsMap = variantsMap;
      _totalSupplierBalance = totalBalance;
      _totalPurchasesAmount = totalPurchases;
      _thisMonthPurchasesAmount = monthTotal;
      _thisMonthPurchasesCount = monthCount;
      _isLoading = false;

      _applyFilters();
    } catch (e) {
      debugPrint('Error loading purchases data: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  List<PurchaseReturn> _returnsForPurchase(Purchase po) {
    if (po.id == null) return const [];
    return _returnsByPurchaseId[po.id!] ?? const [];
  }

  double _returnedAmountForPurchase(Purchase po) {
    if (po.id == null) return 0.0;
    return _returnedAmountByPurchaseId[po.id!] ?? 0.0;
  }

  bool _isFullyReturned(Purchase po) {
    final poReturns = _returnsForPurchase(po);
    if (poReturns.isEmpty) return false;

    if (po.items.isNotEmpty) {
      final origQty = po.items.fold<int>(0, (s, i) => s + i.quantity);
      final returnedQty = poReturns.fold<int>(
        0,
        (s, r) => s + r.returnedItems.fold<int>(0, (rs, i) => rs + i.quantity),
      );
      if (returnedQty > 0 && returnedQty >= origQty) {
        return true;
      }
    }

    final ret = _returnedAmountForPurchase(po);
    if (po.totalAmount <= 0) {
      return poReturns.isNotEmpty;
    }
    return ret >= (po.totalAmount - 0.01);
  }

  bool _isPartiallyReturned(Purchase po) {
    final ret = _returnedAmountForPurchase(po);
    return ret > 0 && !_isFullyReturned(po);
  }

  String _purchaseStatusLabel(Purchase po) {
    if (_isFullyReturned(po)) return 'Returned';
    if (_isPartiallyReturned(po)) return 'Partial Return';
    if (po.dueAmount <= 0) return 'Paid';
    if (po.paidAmount > 0) return 'Partial';
    return 'Due';
  }

  String _formatPaymentMethod(String method) {
    final normalized = method.trim().toLowerCase();
    if (normalized == 'bank' || normalized == 'bank transfer') {
      return 'Bank Transfer';
    }
    if (normalized.isEmpty) return 'Cash';
    return method.trim();
  }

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
    final pq = _purchaseSearchQuery.trim().toLowerCase();
    final sq = _supplierSearchQuery.trim().toLowerCase();
    final sqDigits = sq.replaceAll(RegExp(r'\D'), '');

    final filteredPurchases = _purchases.where((po) {
      if (!_matchesSelectedDateRange(po.purchaseDate, now)) {
        return false;
      }

      if (_selectedStatusFilter != 'All Statuses') {
        final status = _purchaseStatusLabel(po);
        if (_selectedStatusFilter == 'Returned') {
          if (status != 'Returned' && status != 'Partial Return') {
            return false;
          }
        } else if (status != _selectedStatusFilter) {
          return false;
        }
      }

      if (pq.isNotEmpty) {
        final matchesItems = po.items.any(
          (it) =>
              it.productName.toLowerCase().contains(pq) ||
              (it.variantLabel?.toLowerCase().contains(pq) ?? false) ||
              (it.sku?.toLowerCase().contains(pq) ?? false),
        );
        final matches =
            po.invoiceNo.toLowerCase().contains(pq) ||
            po.supplierName.toLowerCase().contains(pq) ||
            matchesItems;
        if (!matches) return false;
      }

      return true;
    }).toList();

    final filteredSuppliers = _suppliers.where((sup) {
      if (sq.isEmpty) return true;
      final phone = (sup.phone ?? '').toLowerCase();
      final phoneDigits = phone.replaceAll(RegExp(r'\D'), '');
      final matchesPhoneDigits =
          sqDigits.length >= 3 && phoneDigits.contains(sqDigits);
      return sup.name.toLowerCase().contains(sq) ||
          (sup.company?.toLowerCase().contains(sq) ?? false) ||
          phone.contains(sq) ||
          matchesPhoneDigits ||
          (sup.email?.toLowerCase().contains(sq) ?? false) ||
          (sup.address?.toLowerCase().contains(sq) ?? false);
    }).toList();

    setState(() {
      _filteredPurchases = filteredPurchases;
      _filteredSuppliers = filteredSuppliers;
    });
  }

  List<Purchase> _purchasesForSupplier(Supplier supplier) {
    return _purchases.where((po) {
      if (supplier.id != null && po.supplierId != null) {
        return po.supplierId == supplier.id;
      }
      return po.supplierName.trim().toLowerCase() ==
          supplier.name.trim().toLowerCase();
    }).toList();
  }

  // ---------------------------------------------------------------------------
  // Supplier CRUD, Details & Payment Dialogs
  // ---------------------------------------------------------------------------

  Future<Supplier?> _openAddSupplierDialog({Supplier? supplier}) async {
    final nameCtrl = TextEditingController(text: supplier?.name ?? '');
    final companyCtrl = TextEditingController(text: supplier?.company ?? '');
    final phoneCtrl = TextEditingController(text: supplier?.phone ?? '');
    final emailCtrl = TextEditingController(text: supplier?.email ?? '');
    final addrCtrl = TextEditingController(text: supplier?.address ?? '');
    final balanceCtrl = TextEditingController(
      text: supplier != null ? supplier.balance.toStringAsFixed(0) : '0',
    );
    String? nameError;

    final saved = await showDialog<Supplier?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          title: Text(
            supplier == null ? 'Add Supplier' : 'Edit Supplier',
            style: AppTheme.cardTitleStyle,
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Supplier Name *',
                      hintText: 'Contact or supplier name',
                      errorText: nameError,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: companyCtrl,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Company / Business Name',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Phone / WhatsApp',
                    ),
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addrCtrl,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                    ),
                    decoration: const InputDecoration(labelText: 'Address'),
                  ),
                  if (supplier == null) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: balanceCtrl,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                      ),
                      inputFormatters: _decimalFormatters,
                      decoration: InputDecoration(
                        labelText:
                            'Opening Payable Balance (${AppStrings.currency})',
                        prefixText: '${AppStrings.currency} ',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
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
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final trimmedName = nameCtrl.text.trim();
                if (trimmedName.isEmpty) {
                  setDialogState(
                    () => nameError = 'Supplier name is required.',
                  );
                  return;
                }
                Supplier resultSupplier;
                if (supplier == null) {
                  final newSup = Supplier(
                    name: trimmedName,
                    company: companyCtrl.text.trim().isNotEmpty
                        ? companyCtrl.text.trim()
                        : null,
                    phone: phoneCtrl.text.trim().isNotEmpty
                        ? phoneCtrl.text.trim()
                        : null,
                    email: emailCtrl.text.trim().isNotEmpty
                        ? emailCtrl.text.trim()
                        : null,
                    address: addrCtrl.text.trim().isNotEmpty
                        ? addrCtrl.text.trim()
                        : null,
                    balance: double.tryParse(balanceCtrl.text.trim()) ?? 0.0,
                  );
                  final id = await _supplierRepo.addSupplier(newSup);
                  newSup.id = id;
                  resultSupplier = newSup;
                } else {
                  supplier.name = trimmedName;
                  supplier.company = companyCtrl.text.trim().isNotEmpty
                      ? companyCtrl.text.trim()
                      : null;
                  supplier.phone = phoneCtrl.text.trim().isNotEmpty
                      ? phoneCtrl.text.trim()
                      : null;
                  supplier.email = emailCtrl.text.trim().isNotEmpty
                      ? emailCtrl.text.trim()
                      : null;
                  supplier.address = addrCtrl.text.trim().isNotEmpty
                      ? addrCtrl.text.trim()
                      : null;
                  await _supplierRepo.updateSupplier(supplier);
                  resultSupplier = supplier;
                }
                if (!ctx.mounted) return;
                Navigator.pop(ctx, resultSupplier);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Save Supplier'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    companyCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();
    addrCtrl.dispose();
    balanceCtrl.dispose();

    if (saved != null && mounted) {
      await _loadData();
    }
    return saved;
  }

  Future<void> _confirmDeleteSupplier(Supplier supplier) async {
    if (supplier.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: const Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: AppColors.danger,
              size: 20,
            ),
            SizedBox(width: 8),
            Text('Delete Supplier?', style: AppTheme.cardTitleStyle),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Text(
            supplier.balance > 0
                ? '"${supplier.name}" still has an outstanding balance of ${DashboardFormatters.currency(supplier.balance)}. Suppliers with outstanding balances or linked purchase history cannot be deleted.'
                : 'Remove "${supplier.name}" from your suppliers list? Suppliers referenced by existing purchase records cannot be deleted.',
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        await _supplierRepo.deleteSupplierSafely(supplier.id!);
        await _loadData();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Supplier "${supplier.name}" removed.'),
            backgroundColor: AppColors.secondary,
          ),
        );
      } on RecordInUseException catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: AppColors.danger,
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Unable to delete supplier "${supplier.name}": it is referenced by existing records.',
            ),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  void _showSupplierDetailDialog(Supplier supplier) {
    final supPurchases = _purchasesForSupplier(supplier);
    final totalPurchased = supPurchases.fold<double>(
      0.0,
      (sum, p) => sum + p.totalAmount,
    );

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(supplier.name, style: AppTheme.cardTitleStyle),
            if (supplier.company?.isNotEmpty == true)
              Text(supplier.company!, style: AppTheme.cardSubtitleStyle),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _infoRow('Phone', supplier.phone ?? '—'),
                _infoRow('Email', supplier.email ?? '—'),
                _infoRow('Address', supplier.address ?? '—'),
                const Divider(height: 16, color: AppColors.cardBorder),
                _infoRow(
                  'Total Purchases',
                  '${DashboardFormatters.currency(totalPurchased)} (${supPurchases.length} order${supPurchases.length == 1 ? '' : 's'})',
                ),
                _infoRow(
                  'Outstanding Balance',
                  DashboardFormatters.currency(supplier.balance),
                  valueColor: supplier.balance > 0
                      ? AppColors.danger
                      : AppColors.success,
                  isBold: true,
                ),
                if (supPurchases.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Recent Purchases',
                    style: AppTheme.tableHeaderStyle,
                  ),
                  const SizedBox(height: 6),
                  ...supPurchases
                      .take(5)
                      .map(
                        (po) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${po.invoiceNo} • ${_dateFmt.format(po.purchaseDate)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                DashboardFormatters.currency(po.totalAmount),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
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
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _openAddSupplierDialog(supplier: supplier);
            },
            icon: const Icon(Icons.edit_outlined, size: 15),
            label: const Text('Edit'),
          ),
          if (supplier.balance > 0)
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _openPaySupplierDialog(supplier);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.payments_outlined, size: 15),
              label: const Text('Record Payment'),
            ),
        ],
      ),
    );
  }

  void _openPaySupplierDialog(Supplier supplier) {
    final amountCtrl = TextEditingController(
      text: supplier.balance > 0 ? supplier.balance.toStringAsFixed(0) : '',
    );
    final notesCtrl = TextEditingController(text: 'Payment to supplier');
    String? errorText;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          title: const Text(
            'Record Supplier Payment',
            style: AppTheme.cardTitleStyle,
          ),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${supplier.name}${supplier.company?.isNotEmpty == true ? ' (${supplier.company})' : ''}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Outstanding Payable: ${DashboardFormatters.currency(supplier.balance)}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: supplier.balance > 0
                        ? AppColors.danger
                        : AppColors.success,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amountCtrl,
                  autofocus: true,
                  inputFormatters: _decimalFormatters,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Paid Amount (${AppStrings.currency}) *',
                    prefixText: '${AppStrings.currency} ',
                    errorText: errorText,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12.5,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Notes / Reference (Optional)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final paid = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                if (paid <= 0) {
                  setDialogState(
                    () => errorText = 'Enter a payment amount greater than 0.',
                  );
                  return;
                }
                if (supplier.id != null) {
                  await _supplierRepo.adjustSupplierBalance(
                    supplier.id!,
                    -paid,
                  );
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _loadData();
                  if (!mounted) return;
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Recorded payment of ${DashboardFormatters.currency(paid)} to ${supplier.name}.',
                      ),
                      backgroundColor: AppColors.success,
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Record Payment'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // New Purchase Workflow (Preserves PurchaseRepository.addPurchase)
  // ---------------------------------------------------------------------------

  Future<void> _openCreatePurchaseDialog() async {
    final savedQty = await showDialog<int?>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _CreatePurchaseDialog(
        suppliers: _suppliers,
        products: _products,
        variantsMap: _variantsMap,
        purchaseRepo: _purchaseRepo,
        dateFmt: _dateFmt,
        intFormatters: _intFormatters,
        decimalFormatters: _decimalFormatters,
        onAddSupplier: () async {
          final created = await _openAddSupplierDialog();
          return (created: created, suppliers: List<Supplier>.from(_suppliers));
        },
        infoRowBuilder: _infoRow,
      ),
    );

    if (savedQty != null && mounted) {
      await _loadData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Purchase saved. Stock increased by $savedQty unit${savedQty == 1 ? '' : 's'}.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  void _showPurchaseDetailDialog(Purchase po) {
    final returned = _returnedAmountForPurchase(po);
    final poReturns = _returnsForPurchase(po);
    final totalPayableReduced = poReturns.fold<double>(
      0.0,
      (sum, r) => sum + r.payableReduced,
    );
    final totalPendingRefund = poReturns.fold<double>(
      0.0,
      (sum, r) => sum + r.pendingRefundAmount,
    );

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: Row(
          children: [
            const Icon(
              Icons.receipt_long_outlined,
              size: 19,
              color: AppColors.primary,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(po.invoiceNo, style: AppTheme.cardTitleStyle)),
            _buildPurchaseStatusBadge(po),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _infoRow('Supplier', po.supplierName),
                _infoRow('Date', _dateFmt.format(po.purchaseDate)),
                _infoRow('Payment Method', po.paymentMethod),
                if (po.notes?.isNotEmpty == true) _infoRow('Notes', po.notes!),
                const Divider(height: 16, color: AppColors.cardBorder),
                const Text('Purchased Items', style: AppTheme.tableHeaderStyle),
                const SizedBox(height: 6),
                if (po.items.isEmpty)
                  const Text(
                    'No item breakdown recorded.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  )
                else
                  ...po.items.map(
                    (it) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${it.displayName} × ${it.quantity}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  it.discountAmount > 0
                                      ? 'Gross ${DashboardFormatters.currency(it.grossUnitCost, showDecimals: true)} • Disc ${DashboardFormatters.currency(it.discountAmount, showDecimals: true)} • Net ${DashboardFormatters.currency(it.costPrice, showDecimals: true)}/unit'
                                      : 'Unit cost: ${DashboardFormatters.currency(it.costPrice, showDecimals: true)}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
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
                  ),
                const Divider(height: 16, color: AppColors.cardBorder),
                _infoRow(
                  'Total Amount',
                  DashboardFormatters.currency(
                    po.totalAmount,
                    showDecimals: true,
                  ),
                  isBold: true,
                ),
                _infoRow(
                  'Paid',
                  DashboardFormatters.currency(
                    po.paidAmount,
                    showDecimals: true,
                  ),
                  valueColor: AppColors.success,
                ),
                _infoRow(
                  'Balance',
                  DashboardFormatters.currency(
                    po.dueAmount,
                    showDecimals: true,
                  ),
                  valueColor: po.dueAmount > 0
                      ? AppColors.danger
                      : AppColors.textSecondary,
                  isBold: po.dueAmount > 0,
                ),
                if (returned > 0 || poReturns.isNotEmpty) ...[
                  const Divider(height: 16, color: AppColors.cardBorder),
                  _infoRow(
                    'Returned Amount',
                    DashboardFormatters.currency(returned, showDecimals: true),
                    valueColor: AppColors.danger,
                    isBold: true,
                  ),
                  if (totalPayableReduced > 0)
                    _infoRow(
                      'Payable Reduced',
                      DashboardFormatters.currency(
                        totalPayableReduced,
                        showDecimals: true,
                      ),
                      valueColor: AppColors.secondary,
                    ),
                  if (totalPendingRefund > 0) ...[
                    _infoRow(
                      'Pending Supplier Refund / Credit',
                      DashboardFormatters.currency(
                        totalPendingRefund,
                        showDecimals: true,
                      ),
                      valueColor: AppColors.warning,
                      isBold: true,
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Text(
                        'Recorded as pending supplier refund/credit (not yet settled).',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ],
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
          if (!_isFullyReturned(po))
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _openPurchaseReturnDialog(po);
              },
              icon: const Icon(
                Icons.assignment_return_outlined,
                size: 15,
                color: AppColors.danger,
              ),
              label: const Text(
                'Return to Supplier',
                style: TextStyle(color: AppColors.danger),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openPurchaseReturnDialog(Purchase purchase) async {
    final priorReturns = _returnsForPurchase(purchase);
    final priorPayableReduced = priorReturns.fold<double>(
      0.0,
      (sum, r) => sum + r.payableReduced,
    );
    final remainingDue = (purchase.dueAmount - priorPayableReduced) > 0
        ? (purchase.dueAmount - priorPayableReduced)
        : 0.0;
    final payablePreview = purchase.totalAmount <= remainingDue
        ? purchase.totalAmount
        : remainingDue;
    final pendingRefundPreview = (purchase.totalAmount - payablePreview) > 0.009
        ? (purchase.totalAmount - payablePreview)
        : 0.0;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _PurchaseReturnDialog(
        purchase: purchase,
        payablePreview: payablePreview,
        pendingRefundPreview: pendingRefundPreview,
        purchaseRepo: _purchaseRepo,
        infoRowBuilder: _infoRow,
      ),
    );

    if (confirmed == true && mounted) {
      await _loadData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Purchase return recorded and stock adjusted.'),
          backgroundColor: AppColors.secondary,
        ),
      );
    }
  }

  Widget _infoRow(
    String label,
    String value, {
    Color? valueColor,
    bool isBold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
                color: valueColor ?? AppColors.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Page Header, Summary Cards & Tabs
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
                  'Purchases & Suppliers',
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
                  'Track incoming stock, supplier details, and payments.',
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
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentMonthName = _monthNameFmt.format(DateTime.now());

    return ResponsiveScaffold(
      title: 'Purchases & Suppliers',
      currentRoute: '/purchases',
      showAppBar: false,
      customHeader: _buildPageHeader(context),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                children: [
                  // 1. Four Clean, Equal-Height KPI Cards
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = [
                        _buildSummaryCard(
                          label: 'Total Purchases',
                          value: DashboardFormatters.currency(
                            _totalPurchasesAmount,
                          ),
                          subtitle:
                              '${_purchases.length} purchase${_purchases.length == 1 ? '' : 's'} recorded',
                          valueColor: AppColors.secondary,
                          iconColor: AppColors.primary,
                          iconBg: AppColors.primaryLight,
                          icon: Icons.shopping_bag_outlined,
                        ),
                        _buildSummaryCard(
                          label: 'Outstanding Payables',
                          value: DashboardFormatters.currency(
                            _totalSupplierBalance,
                          ),
                          subtitle: _totalSupplierBalance > 0
                              ? 'Unpaid amount owed to suppliers'
                              : 'All supplier balances settled',
                          valueColor: _totalSupplierBalance > 0
                              ? AppColors.danger
                              : AppColors.secondary,
                          iconColor: _totalSupplierBalance > 0
                              ? AppColors.danger
                              : AppColors.success,
                          iconBg: _totalSupplierBalance > 0
                              ? AppColors.dangerLight
                              : AppColors.successLight,
                          icon: Icons.account_balance_outlined,
                        ),
                        _buildSummaryCard(
                          label: 'Total Suppliers',
                          value: '${_suppliers.length}',
                          subtitle: _suppliers.length == 1
                              ? 'Registered supplier'
                              : 'Registered suppliers',
                          valueColor: AppColors.secondary,
                          iconColor: AppColors.secondary,
                          iconBg: AppColors.surfaceSubtle,
                          icon: Icons.business_outlined,
                        ),
                        _buildSummaryCard(
                          label: 'Purchases This Month',
                          value: DashboardFormatters.currency(
                            _thisMonthPurchasesAmount,
                          ),
                          subtitle: _thisMonthPurchasesCount > 0
                              ? '$_thisMonthPurchasesCount order${_thisMonthPurchasesCount == 1 ? '' : 's'} in $currentMonthName'
                              : 'No purchases in $currentMonthName',
                          valueColor: AppColors.secondary,
                          iconColor: AppColors.primary,
                          iconBg: AppColors.primaryLight,
                          icon: Icons.calendar_month_outlined,
                        ),
                      ];

                      if (constraints.maxWidth >= 780) {
                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (int i = 0; i < cards.length; i++) ...[
                                Expanded(child: cards[i]),
                                if (i < cards.length - 1)
                                  const SizedBox(width: 12),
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
                  ),

                  const SizedBox(height: 14),

                  // 2. Two Existing Tabs (Purchases & Suppliers)
                  Expanded(
                    child: Container(
                      decoration: AppTheme.cardDecoration(),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          Container(
                            color: AppColors.surface,
                            alignment: Alignment.centerLeft,
                            child: TabBar(
                              controller: _tabController,
                              isScrollable: true,
                              tabAlignment: TabAlignment.start,
                              labelColor: AppColors.primaryDark,
                              unselectedLabelColor: AppColors.textSecondary,
                              labelStyle: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                              unselectedLabelStyle: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                              indicatorColor: AppColors.primary,
                              indicatorWeight: 2.5,
                              dividerColor: AppColors.cardBorder,
                              tabs: [
                                Tab(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.receipt_long_outlined,
                                        size: 16,
                                      ),
                                      const SizedBox(width: 7),
                                      Text('Purchases (${_purchases.length})'),
                                    ],
                                  ),
                                ),
                                Tab(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.business_outlined,
                                        size: 16,
                                      ),
                                      const SizedBox(width: 7),
                                      Text('Suppliers (${_suppliers.length})'),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: TabBarView(
                              controller: _tabController,
                              children: [
                                _buildPurchasesTab(),
                                _buildSuppliersTab(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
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

  Widget _buildStatusPill({
    required String label,
    required Color fg,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5.5,
            height: 5.5,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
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
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 3. Purchases Tab (History Header, Search & Filters, Table & Empty States)
  // ---------------------------------------------------------------------------

  Widget _buildPurchaseStatusBadge(Purchase po) {
    final label = _purchaseStatusLabel(po);
    switch (label) {
      case 'Returned':
      case 'Due':
        return _buildStatusPill(
          label: label,
          fg: AppColors.danger,
          bg: AppColors.dangerLight,
        );
      case 'Partial Return':
      case 'Partial':
        return _buildStatusPill(
          label: label,
          fg: AppColors.warning,
          bg: AppColors.warningLight,
        );
      default:
        return _buildStatusPill(
          label: label,
          fg: AppColors.success,
          bg: AppColors.successLight,
        );
    }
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
        padding: const EdgeInsets.symmetric(horizontal: 10),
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

  Widget _buildCustomDateButton() {
    final active = _selectedDateFilter == 'custom' && _customDateRange != null;
    return InkWell(
      onTap: _pickCustomDateRange,
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active ? AppColors.primaryLight : AppColors.background,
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
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? AppColors.primaryDark : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPurchasesUnifiedToolbar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.cardBorder)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final searchField = SizedBox(
            height: 36,
            child: TextField(
              controller: _purchaseSearchController,
              textAlignVertical: TextAlignVertical.center,
              onChanged: (val) {
                _purchaseSearchQuery = val;
                _applyFilters();
              },
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12.5,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText:
                    'Search by purchase number, supplier name or product...',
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
                  minWidth: 36,
                  minHeight: 36,
                ),
                suffixIcon: _purchaseSearchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 15),
                        tooltip: 'Clear search',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        onPressed: () {
                          _purchaseSearchController.clear();
                          _purchaseSearchQuery = '';
                          _applyFilters();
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

          final statusControl = _PurchasesFilterDropdown(
            value: _selectedStatusFilter,
            options: const [
              'All Statuses',
              'Paid',
              'Partial',
              'Due',
              'Returned',
            ],
            onChanged: (v) {
              _selectedStatusFilter = v;
              _applyFilters();
            },
          );

          final dateSegment = Container(
            height: 36,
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

          final resetButton = InkWell(
            onTap: _resetPurchaseFilters,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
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

          final countPill = Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'Showing ${_filteredPurchases.length} of ${_purchases.length}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          );

          final headerRow = Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Purchase History',
                      style: AppTheme.cardTitleStyle,
                    ),
                    countPill,
                    if (_purchaseReturns.isNotEmpty)
                      Text(
                        '• ${_purchaseReturns.length} return${_purchaseReturns.length == 1 ? '' : 's'}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _openCreatePurchaseDialog,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('New Purchase'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  minimumSize: const Size(0, 36),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                ),
              ),
            ],
          );

          // Single crisp filter bar on desktop (>= 860px)
          if (constraints.maxWidth >= 860) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                headerRow,
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: searchField),
                    const SizedBox(width: 8),
                    dateSegment,
                    const SizedBox(width: 8),
                    customDateChip,
                    const SizedBox(width: 8),
                    SizedBox(width: 138, child: statusControl),
                    if (_hasActivePurchaseFilters) ...[
                      const SizedBox(width: 8),
                      resetButton,
                    ],
                  ],
                ),
              ],
            );
          }

          // Balanced 2-row filter fallback on smaller desktop / narrow widths
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              headerRow,
              const SizedBox(height: 10),
              if (constraints.maxWidth >= 520)
                Row(
                  children: [
                    Expanded(child: searchField),
                    const SizedBox(width: 8),
                    SizedBox(width: 144, child: statusControl),
                  ],
                )
              else ...[
                searchField,
                const SizedBox(height: 8),
                statusControl,
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          dateSegment,
                          const SizedBox(width: 8),
                          customDateChip,
                        ],
                      ),
                    ),
                  ),
                  if (_hasActivePurchaseFilters) ...[
                    const SizedBox(width: 8),
                    resetButton,
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCompactEmptyState({
    required IconData icon,
    required String title,
    required String description,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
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
                child: Icon(icon, size: 22, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.refresh_rounded, size: 15),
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
      ),
    );
  }

  Widget _buildPurchasesTab() {
    return Column(
      children: [
        // Unified Purchase History Header + Search & Filters Toolbar
        _buildPurchasesUnifiedToolbar(),

        Expanded(
          child: _purchases.isEmpty
              ? _buildCompactEmptyState(
                  icon: Icons.shopping_bag_outlined,
                  title: 'No Purchases Recorded Yet',
                  description:
                      'Your purchase records will appear here once you add your first purchase.',
                )
              : _filteredPurchases.isEmpty
              ? _buildCompactEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No Matching Records Found',
                  description:
                      'Try adjusting your search or selected filters.',
                  actionLabel: 'Clear Filters',
                  onAction: _resetPurchaseFilters,
                )
              : LayoutBuilder(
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
                            // 9-Column Desktop Table Header
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              color: AppColors.background,
                              child: const Row(
                                children: [
                                  Expanded(
                                    flex: 14,
                                    child: Text(
                                      'PURCHASE NO.',
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  Expanded(
                                    flex: 16,
                                    child: Text(
                                      'SUPPLIER',
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  Expanded(
                                    flex: 12,
                                    child: Text(
                                      'DATE',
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
                                    flex: 12,
                                    child: Text(
                                      'STATUS',
                                      textAlign: TextAlign.center,
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  SizedBox(
                                    width: 84,
                                    child: Text(
                                      'ACTIONS',
                                      textAlign: TextAlign.right,
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Divider(
                              height: 1,
                              color: AppColors.cardBorder,
                            ),
                            Expanded(
                              child: ListView.separated(
                                itemCount: _filteredPurchases.length,
                                separatorBuilder: (_, __) => const Divider(
                                  height: 1,
                                  color: AppColors.cardBorder,
                                ),
                                itemBuilder: (context, idx) =>
                                    _buildPurchaseRow(_filteredPurchases[idx]),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildPurchaseRow(Purchase po) {
    final totalUnits = po.items.fold<int>(0, (sum, i) => sum + i.quantity);
    final itemSummary = po.items.isEmpty
        ? '—'
        : (po.items.length == 1
              ? po.items.first.displayName
              : '${po.items.first.displayName} +${po.items.length - 1} more');
    final fullyReturned = _isFullyReturned(po);

    return InkWell(
      onTap: () => _showPurchaseDetailDialog(po),
      hoverColor: AppColors.surfaceHover,
      child: Container(
        color: fullyReturned
            ? AppColors.dangerLight.withValues(alpha: 0.2)
            : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            // Purchase No.
            Expanded(
              flex: 14,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      po.invoiceNo,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.secondary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      _formatPaymentMethod(po.paymentMethod),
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
            // Supplier
            Expanded(
              flex: 16,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  po.supplierName,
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
            // Date
            Expanded(
              flex: 12,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  _dateFmt.format(po.purchaseDate),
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
            // Items
            Expanded(
              flex: 20,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      itemSummary,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (totalUnits > 0)
                      Text(
                        '$totalUnits unit${totalUnits == 1 ? '' : 's'}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Total
            Expanded(
              flex: 10,
              child: Text(
                DashboardFormatters.currency(po.totalAmount),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: fullyReturned
                      ? AppColors.textMuted
                      : AppColors.secondary,
                  decoration: fullyReturned ? TextDecoration.lineThrough : null,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // Paid
            Expanded(
              flex: 10,
              child: Text(
                DashboardFormatters.currency(po.paidAmount),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // Due
            Expanded(
              flex: 10,
              child: Text(
                fullyReturned
                    ? DashboardFormatters.currency(0)
                    : DashboardFormatters.currency(po.dueAmount),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: po.dueAmount > 0 && !fullyReturned
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: po.dueAmount > 0 && !fullyReturned
                      ? AppColors.danger
                      : AppColors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // Status
            Expanded(
              flex: 12,
              child: Center(child: _buildPurchaseStatusBadge(po)),
            ),
            // Actions (existing supported actions: View & Return)
            SizedBox(
              width: 84,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.visibility_outlined,
                      size: 17,
                      color: AppColors.textSecondary,
                    ),
                    tooltip: 'View details',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _showPurchaseDetailDialog(po),
                  ),
                  if (!fullyReturned)
                    IconButton(
                      icon: const Icon(
                        Icons.assignment_return_outlined,
                        size: 17,
                        color: AppColors.danger,
                      ),
                      tooltip: 'Return purchase',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _openPurchaseReturnDialog(po),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Suppliers Tab (Supplier Directory Header, Search, Table & Empty States)
  // ---------------------------------------------------------------------------

  Widget _buildSuppliersTab() {
    return Column(
      children: [
        // Unified Supplier Directory Header + Search Toolbar
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.cardBorder)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final searchField = SizedBox(
                height: 36,
                child: TextField(
                  controller: _supplierSearchController,
                  textAlignVertical: TextAlignVertical.center,
                  onChanged: (val) {
                    _supplierSearchQuery = val;
                    _applyFilters();
                  },
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12.5,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText:
                        'Search suppliers by name, company, phone or email...',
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
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    suffixIcon: _hasActiveSupplierFilters
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 15),
                            tooltip: 'Clear search',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            onPressed: _resetSupplierFilters,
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

              final countPill = Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Showing ${_filteredSuppliers.length} of ${_suppliers.length}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              );

              final addButton = ElevatedButton.icon(
                onPressed: () => _openAddSupplierDialog(),
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 16),
                label: const Text('Add Supplier'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  minimumSize: const Size(0, 36),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                ),
              );

              // Sleek single-row toolbar on desktop (>= 740px)
              if (constraints.maxWidth >= 740) {
                final double searchWidth = constraints.maxWidth >= 960
                    ? 340
                    : 260;
                return Row(
                  children: [
                    const Text(
                      'Supplier Directory',
                      style: AppTheme.cardTitleStyle,
                    ),
                    const SizedBox(width: 8),
                    countPill,
                    const Spacer(),
                    SizedBox(width: searchWidth, child: searchField),
                    const SizedBox(width: 10),
                    addButton,
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text(
                              'Supplier Directory',
                              style: AppTheme.cardTitleStyle,
                            ),
                            countPill,
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      addButton,
                    ],
                  ),
                  const SizedBox(height: 10),
                  searchField,
                ],
              );
            },
          ),
        ),

        Expanded(
          child: _suppliers.isEmpty
              ? _buildCompactEmptyState(
                  icon: Icons.business_outlined,
                  title: 'No Suppliers Added Yet',
                  description:
                      'Your supplier details will appear here once you add your first supplier.',
                )
              : _filteredSuppliers.isEmpty
              ? _buildCompactEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No Matching Records Found',
                  description: 'Try searching with a different name or phone.',
                  actionLabel: 'Clear Filters',
                  onAction: _resetSupplierFilters,
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final double tableWidth = constraints.maxWidth > 960
                        ? constraints.maxWidth
                        : 960;
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: tableWidth,
                        child: Column(
                          children: [
                            // 6-Column Supplier Table Header
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              color: AppColors.background,
                              child: const Row(
                                children: [
                                  Expanded(
                                    flex: 24,
                                    child: Text(
                                      'SUPPLIER NAME',
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  Expanded(
                                    flex: 15,
                                    child: Text(
                                      'PHONE',
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  Expanded(
                                    flex: 20,
                                    child: Text(
                                      'EMAIL',
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  Expanded(
                                    flex: 15,
                                    child: Text(
                                      'OUTSTANDING BALANCE',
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
                                    width: 148,
                                    child: Text(
                                      'ACTIONS',
                                      textAlign: TextAlign.right,
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Divider(
                              height: 1,
                              color: AppColors.cardBorder,
                            ),
                            Expanded(
                              child: ListView.separated(
                                itemCount: _filteredSuppliers.length,
                                separatorBuilder: (_, __) => const Divider(
                                  height: 1,
                                  color: AppColors.cardBorder,
                                ),
                                itemBuilder: (context, idx) =>
                                    _buildSupplierRow(_filteredSuppliers[idx]),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSupplierRow(Supplier sup) {
    final bool hasBalance = sup.balance > 0;

    return InkWell(
      onTap: () => _showSupplierDetailDialog(sup),
      hoverColor: AppColors.surfaceHover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            // Supplier Name + Company
            Expanded(
              flex: 24,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sup.name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.secondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (sup.company?.isNotEmpty == true)
                      Text(
                        sup.company!,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ),
            // Phone
            Expanded(
              flex: 15,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  sup.phone?.isNotEmpty == true ? sup.phone! : '—',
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
            // Email (if available)
            Expanded(
              flex: 20,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  sup.email?.isNotEmpty == true ? sup.email! : '—',
                  style: TextStyle(
                    fontSize: 12,
                    color: sup.email?.isNotEmpty == true
                        ? AppColors.textSecondary
                        : AppColors.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            // Outstanding Balance
            Expanded(
              flex: 15,
              child: Text(
                DashboardFormatters.currency(sup.balance),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: hasBalance ? AppColors.danger : AppColors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // Status
            Expanded(
              flex: 12,
              child: Center(
                child: _buildStatusPill(
                  label: hasBalance ? 'Payable Due' : 'Settled',
                  fg: hasBalance ? AppColors.warning : AppColors.success,
                  bg: hasBalance
                      ? AppColors.warningLight
                      : AppColors.successLight,
                ),
              ),
            ),
            // Actions (existing supported actions: Pay, View, Edit, Delete)
            SizedBox(
              width: 148,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (hasBalance)
                    Tooltip(
                      message: 'Record payment to supplier',
                      child: IconButton(
                        icon: const Icon(
                          Icons.payments_outlined,
                          size: 17,
                          color: AppColors.success,
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _openPaySupplierDialog(sup),
                      ),
                    ),
                  IconButton(
                    icon: const Icon(
                      Icons.visibility_outlined,
                      size: 17,
                      color: AppColors.textSecondary,
                    ),
                    tooltip: 'View supplier details',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _showSupplierDetailDialog(sup),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.edit_outlined,
                      size: 17,
                      color: AppColors.primary,
                    ),
                    tooltip: 'Edit supplier',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _openAddSupplierDialog(supplier: sup),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 17,
                      color: AppColors.danger,
                    ),
                    tooltip: 'Delete supplier',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _confirmDeleteSupplier(sup),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef _InfoRowBuilder =
    Widget Function(
      String label,
      String value, {
      Color? valueColor,
      bool isBold,
    });

class _CreatePurchaseDialog extends StatefulWidget {
  final List<Supplier> suppliers;
  final List<Product> products;
  final Map<int, List<SellableProductVariant>> variantsMap;
  final PurchaseRepository purchaseRepo;
  final DateFormat dateFmt;
  final List<TextInputFormatter> intFormatters;
  final List<TextInputFormatter> decimalFormatters;
  final Future<({Supplier? created, List<Supplier> suppliers})> Function()
  onAddSupplier;
  final _InfoRowBuilder infoRowBuilder;

  const _CreatePurchaseDialog({
    required this.suppliers,
    required this.products,
    required this.variantsMap,
    required this.purchaseRepo,
    required this.dateFmt,
    required this.intFormatters,
    required this.decimalFormatters,
    required this.onAddSupplier,
    required this.infoRowBuilder,
  });

  @override
  State<_CreatePurchaseDialog> createState() => _CreatePurchaseDialogState();
}

class _CreatePurchaseDialogState extends State<_CreatePurchaseDialog> {
  late List<Supplier> _suppliers;
  Supplier? _selectedSupplier;
  Product? _selectedProduct;
  SellableProductVariant? _selectedVariant;
  DateTime _purchaseDate = DateTime.now();

  late final TextEditingController _invoiceCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _costPriceCtrl;
  late final TextEditingController _discountCtrl;
  late final TextEditingController _paidAmountCtrl;
  late final TextEditingController _notesCtrl;

  String _paymentMethod = 'Cash';
  bool _paidManuallyEdited = false;
  bool _isSaving = false;
  String? _formError;

  List<SellableProductVariant> _variantsFor(Product? product) {
    if (product?.id == null) return const [];
    return widget.variantsMap[product!.id!] ?? const [];
  }

  @override
  void initState() {
    super.initState();
    _suppliers = List<Supplier>.from(widget.suppliers);
    _selectedSupplier = _suppliers.isNotEmpty ? _suppliers.first : null;
    _selectedProduct = widget.products.isNotEmpty ? widget.products.first : null;

    final initialVariants = _variantsFor(_selectedProduct);
    _selectedVariant = initialVariants.length == 1
        ? initialVariants.first
        : null;

    _invoiceCtrl = TextEditingController(
      text:
          'PO-${DateTime.now().millisecondsSinceEpoch.toString().substring(6)}',
    );
    _qtyCtrl = TextEditingController(text: '1');
    final initialUnitCost = _selectedProduct != null
        ? CostingUtils.effectiveBuyingPrice(
            product: _selectedProduct!,
            variant: _selectedVariant,
          )
        : null;
    _costPriceCtrl = TextEditingController(
      text: initialUnitCost != null
          ? CostingUtils.formatDecimalInput(initialUnitCost)
          : '',
    );
    _discountCtrl = TextEditingController();
    _paidAmountCtrl = TextEditingController();
    _notesCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _invoiceCtrl.dispose();
    _qtyCtrl.dispose();
    _costPriceCtrl.dispose();
    _discountCtrl.dispose();
    _paidAmountCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final productVariants = _variantsFor(_selectedProduct);
    final bool hasVariants = productVariants.isNotEmpty;
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    final parsedCost = double.tryParse(_costPriceCtrl.text.trim());
    final cost = parsedCost ?? 0.0;
    final rawSubtotal = qty * cost;
    final parsedDiscount = _discountCtrl.text.trim().isEmpty
        ? 0.0
        : double.tryParse(_discountCtrl.text.trim());
    final discount = parsedDiscount ?? 0.0;
    final appliedDiscount = discount.clamp(0.0, rawSubtotal);
    final total = (rawSubtotal - appliedDiscount) > 0
        ? (rawSubtotal - appliedDiscount)
        : 0.0;
    final double effectiveNetUnitCost = qty > 0 ? (total / qty) : cost;

    final double paid = _paymentMethod == 'Credit'
        ? 0.0
        : (_paidManuallyEdited
              ? (double.tryParse(_paidAmountCtrl.text.trim()) ?? 0.0)
              : total);
    final remaining = (total - paid) > 0 ? (total - paid) : 0.0;

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      title: const Row(
        children: [
          Icon(
            Icons.shopping_bag_outlined,
            color: AppColors.primary,
            size: 20,
          ),
          SizedBox(width: 8),
          Text('New Purchase', style: AppTheme.cardTitleStyle),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Supplier + Purchase Date
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 6,
                    child: Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<Supplier?>(
                            key: ValueKey(
                              'sup-${_selectedSupplier?.id}-${_suppliers.length}',
                            ),
                            initialValue: _suppliers.contains(_selectedSupplier)
                                ? _selectedSupplier
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Supplier',
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem<Supplier?>(
                                value: null,
                                child: Text(
                                  'General Supplier',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                              ),
                              ..._suppliers.map(
                                (s) => DropdownMenuItem<Supplier?>(
                                  value: s,
                                  child: Text(
                                    s.company?.isNotEmpty == true
                                        ? '${s.name} (${s.company})'
                                        : s.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              ),
                            ],
                            onChanged: _isSaving
                                ? null
                                : (val) =>
                                      setState(() => _selectedSupplier = val),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'Add new supplier',
                          child: SizedBox(
                            height: 40,
                            width: 38,
                            child: OutlinedButton(
                              onPressed: _isSaving
                                  ? null
                                  : () async {
                                      final res = await widget.onAddSupplier();
                                      if (!mounted) return;
                                      setState(() {
                                        _suppliers = res.suppliers;
                                        if (res.created != null) {
                                          for (final s in _suppliers) {
                                            if (s.id == res.created!.id) {
                                              _selectedSupplier = s;
                                              break;
                                            }
                                          }
                                        }
                                      });
                                    },
                              style: OutlinedButton.styleFrom(
                                padding: EdgeInsets.zero,
                              ),
                              child: const Icon(
                                Icons.person_add_alt_1_outlined,
                                size: 17,
                                color: AppColors.primaryDark,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 4,
                    child: InkWell(
                      onTap: _isSaving
                          ? null
                          : () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _purchaseDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(DateTime.now().year + 1),
                              );
                              if (picked != null && mounted) {
                                setState(() => _purchaseDate = picked);
                              }
                            },
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Purchase Date',
                          isDense: true,
                          suffixIcon: Icon(
                            Icons.calendar_today_outlined,
                            size: 15,
                          ),
                        ),
                        child: Text(
                          widget.dateFmt.format(_purchaseDate),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Purchase ID + Product
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: TextField(
                      controller: _invoiceCtrl,
                      enabled: !_isSaving,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Purchase ID *',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 6,
                    child: DropdownButtonFormField<Product?>(
                      initialValue: _selectedProduct,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Product *',
                        isDense: true,
                      ),
                      items: widget.products
                          .map(
                            (p) => DropdownMenuItem<Product?>(
                              value: p,
                              child: Text(
                                '${p.name} (Stock: ${p.currentQuantity})',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _isSaving
                          ? null
                          : (val) {
                              setState(() {
                                _selectedProduct = val;
                                _formError = null;
                                final nextVariants = _variantsFor(val);
                                _selectedVariant = nextVariants.length == 1
                                    ? nextVariants.first
                                    : null;
                                if (val != null) {
                                  final nextCost =
                                      CostingUtils.effectiveBuyingPrice(
                                        product: val,
                                        variant: _selectedVariant,
                                      );
                                  _costPriceCtrl.text =
                                      CostingUtils.formatDecimalInput(nextCost);
                                } else {
                                  _costPriceCtrl.clear();
                                }
                              });
                            },
                    ),
                  ),
                ],
              ),

              if (hasVariants) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<SellableProductVariant?>(
                  key: ValueKey(
                    'var-${_selectedProduct?.id}-${_selectedVariant?.id}',
                  ),
                  initialValue: productVariants.contains(_selectedVariant)
                      ? _selectedVariant
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Variant *',
                    hintText: 'Select product variant',
                    isDense: true,
                  ),
                  items: productVariants.map((v) {
                    final vCost = v.effectiveBuyingPrice(
                      _selectedProduct!.buyingPrice,
                    );
                    return DropdownMenuItem<SellableProductVariant?>(
                      value: v,
                      child: Text(
                        '${v.displaySummary} (Stock: ${v.stockQuantity} • Cost: ${DashboardFormatters.currency(vCost, showDecimals: true)})',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    );
                  }).toList(),
                  onChanged: _isSaving
                      ? null
                      : (val) {
                          setState(() {
                            _selectedVariant = val;
                            _formError = null;
                            if (val != null && _selectedProduct != null) {
                              final vCost = val.effectiveBuyingPrice(
                                _selectedProduct!.buyingPrice,
                              );
                              _costPriceCtrl.text =
                                  CostingUtils.formatDecimalInput(vCost);
                            }
                          });
                        },
                ),
                if (_selectedVariant != null && _selectedProduct != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Current variant stock: ${_selectedVariant!.stockQuantity} ${_selectedProduct!.unit} • Current avg cost: ${DashboardFormatters.currency(_selectedVariant!.effectiveBuyingPrice(_selectedProduct!.buyingPrice), showDecimals: true)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 10),

              // Quantity, Purchase Price & Optional Discount
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _qtyCtrl,
                      enabled: !_isSaving,
                      inputFormatters: widget.intFormatters,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Quantity *',
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() => _formError = null),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _costPriceCtrl,
                      enabled: !_isSaving,
                      inputFormatters: widget.decimalFormatters,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Purchase Price *',
                        prefixText: '${AppStrings.currency} ',
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() => _formError = null),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _discountCtrl,
                      enabled: !_isSaving,
                      inputFormatters: widget.decimalFormatters,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: const TextStyle(fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'Discount (Optional)',
                        prefixText: '${AppStrings.currency} ',
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() => _formError = null),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Payment Method & Paid Amount
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _paymentMethod,
                      decoration: const InputDecoration(
                        labelText: 'Payment Method',
                        isDense: true,
                      ),
                      items: const ['Cash', 'Bank', 'Credit']
                          .map(
                            (m) => DropdownMenuItem(
                              value: m,
                              child: Text(
                                m,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _isSaving
                          ? null
                          : (val) {
                              if (val != null) {
                                setState(() {
                                  _paymentMethod = val;
                                  _formError = null;
                                  if (val == 'Credit') {
                                    _paidManuallyEdited = true;
                                    _paidAmountCtrl.text = '0';
                                  } else {
                                    _paidManuallyEdited = false;
                                    _paidAmountCtrl.text =
                                        CostingUtils.formatDecimalInput(total);
                                  }
                                });
                              }
                            },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _paidAmountCtrl,
                      enabled: !_isSaving && _paymentMethod != 'Credit',
                      inputFormatters: widget.decimalFormatters,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Paid Amount',
                        prefixText: '${AppStrings.currency} ',
                        hintText: _paymentMethod == 'Credit'
                            ? '0'
                            : CostingUtils.formatDecimalInput(total),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {
                        _paidManuallyEdited = true;
                        _formError = null;
                      }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Notes (Optional)
              TextField(
                controller: _notesCtrl,
                enabled: !_isSaving,
                maxLines: 2,
                style: const TextStyle(fontSize: 12.5),
                decoration: const InputDecoration(
                  labelText: 'Notes (Optional)',
                  hintText: 'Invoice reference, courier, or warranty notes',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),

              // Totals Summary Strip
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: AppTheme.subtlePanelDecoration(),
                child: Column(
                  children: [
                    if (qty > 0) ...[
                      widget.infoRowBuilder(
                        'Effective Net Unit Cost',
                        DashboardFormatters.currency(
                          effectiveNetUnitCost,
                          showDecimals: true,
                        ),
                        valueColor: AppColors.secondary,
                      ),
                      const SizedBox(height: 4),
                    ],
                    widget.infoRowBuilder(
                      'Total Amount',
                      DashboardFormatters.currency(total, showDecimals: true),
                      valueColor: AppColors.primaryDark,
                      isBold: true,
                    ),
                    const SizedBox(height: 4),
                    widget.infoRowBuilder(
                      'Paid Amount',
                      DashboardFormatters.currency(paid, showDecimals: true),
                      valueColor: AppColors.success,
                    ),
                    const SizedBox(height: 4),
                    widget.infoRowBuilder(
                      'Remaining Balance',
                      DashboardFormatters.currency(
                        remaining,
                        showDecimals: true,
                      ),
                      valueColor: remaining > 0
                          ? AppColors.danger
                          : AppColors.textSecondary,
                      isBold: remaining > 0,
                    ),
                  ],
                ),
              ),

              if (_formError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _formError!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: _isSaving
              ? null
              : () async {
                  if (_selectedProduct == null) {
                    setState(
                      () => _formError = 'Please select a product to purchase.',
                    );
                    return;
                  }
                  if (hasVariants && _selectedVariant == null) {
                    setState(
                      () => _formError =
                          'Please select a product variant to purchase.',
                    );
                    return;
                  }
                  if (qty <= 0) {
                    setState(
                      () => _formError = 'Quantity must be at least 1.',
                    );
                    return;
                  }
                  if (parsedCost == null || cost < 0) {
                    setState(
                      () => _formError =
                          'Enter a valid non-negative purchase price.',
                    );
                    return;
                  }
                  if (parsedDiscount == null || discount < 0) {
                    setState(
                      () => _formError = 'Discount cannot be negative.',
                    );
                    return;
                  }
                  if (discount > rawSubtotal + 0.0001) {
                    setState(
                      () => _formError = 'Discount cannot exceed item subtotal.',
                    );
                    return;
                  }
                  if (paid < 0 || paid > total + 0.01) {
                    setState(
                      () => _formError =
                          'Paid amount cannot exceed total purchase amount.',
                    );
                    return;
                  }

                  final due = (total - paid) > 0 ? (total - paid) : 0.0;
                  final status = due <= 0
                      ? 'Paid'
                      : (paid > 0 ? 'Partial' : 'Due');

                  final netUnitCost = CostingUtils.calculateNetPurchaseUnitCost(
                    quantity: qty,
                    grossUnitCost: cost,
                    discountAmount: appliedDiscount,
                  );
                  final item = PurchaseItem(
                    productId: _selectedProduct!.id!,
                    productName: _selectedProduct!.name,
                    variantId: _selectedVariant?.id,
                    variantLabel: _selectedVariant?.displaySummary,
                    sku: _selectedVariant?.sku ?? _selectedProduct!.sku,
                    quantity: qty,
                    grossUnitCost: cost,
                    discountAmount: appliedDiscount,
                    costPrice: netUnitCost,
                    subtotal: total,
                  );

                  final noteParts = <String>[];
                  if (appliedDiscount > 0) {
                    noteParts.add(
                      'Discount: ${DashboardFormatters.currency(appliedDiscount, showDecimals: true)}',
                    );
                  }
                  if (_notesCtrl.text.trim().isNotEmpty) {
                    noteParts.add(_notesCtrl.text.trim());
                  }

                  final purchase = Purchase(
                    supplierId: _selectedSupplier?.id,
                    supplierName: _selectedSupplier?.name ?? 'General Supplier',
                    invoiceNo: _invoiceCtrl.text.trim().isNotEmpty
                        ? _invoiceCtrl.text.trim()
                        : 'PO-${DateTime.now().millisecondsSinceEpoch}',
                    totalAmount: total,
                    paidAmount: paid,
                    dueAmount: due,
                    paymentStatus: status,
                    paymentMethod: _paymentMethod,
                    purchaseDate: _purchaseDate,
                    notes: noteParts.isNotEmpty ? noteParts.join(' • ') : null,
                    items: [item],
                  );

                  setState(() {
                    _isSaving = true;
                    _formError = null;
                  });
                  try {
                    await widget.purchaseRepo.addPurchase(purchase);
                  } catch (e) {
                    if (!mounted) return;
                    setState(() {
                      _isSaving = false;
                      _formError = e
                          .toString()
                          .replaceFirst('Bad state: ', '')
                          .replaceFirst('Invalid argument(s): ', '');
                    });
                    return;
                  }

                  if (!context.mounted) return;
                  Navigator.pop(context, qty);
                },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
          ),
          icon: _isSaving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_rounded, size: 16),
          label: Text(_isSaving ? 'Saving...' : 'Save Purchase'),
        ),
      ],
    );
  }
}

class _PurchaseReturnDialog extends StatefulWidget {
  final Purchase purchase;
  final double payablePreview;
  final double pendingRefundPreview;
  final PurchaseRepository purchaseRepo;
  final _InfoRowBuilder infoRowBuilder;

  const _PurchaseReturnDialog({
    required this.purchase,
    required this.payablePreview,
    required this.pendingRefundPreview,
    required this.purchaseRepo,
    required this.infoRowBuilder,
  });

  @override
  State<_PurchaseReturnDialog> createState() => _PurchaseReturnDialogState();
}

class _PurchaseReturnDialogState extends State<_PurchaseReturnDialog> {
  late final TextEditingController _reasonCtrl;
  bool _isSubmitting = false;
  String? _returnError;

  @override
  void initState() {
    super.initState();
    _reasonCtrl = TextEditingController(text: 'Damaged stock');
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final purchase = widget.purchase;

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      title: const Text(
        'Return Purchase to Supplier',
        style: AppTheme.cardTitleStyle,
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Purchase ID: ${purchase.invoiceNo} • Supplier: ${purchase.supplierName}',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
              ),
            ),
            if (purchase.items.isNotEmpty) ...[
              const SizedBox(height: 6),
              ...purchase.items.map(
                (it) => Text(
                  '• ${it.displayName} × ${it.quantity}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: AppTheme.subtlePanelDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  widget.infoRowBuilder(
                    'Return Value',
                    DashboardFormatters.currency(
                      purchase.totalAmount,
                      showDecimals: true,
                    ),
                    valueColor: AppColors.danger,
                    isBold: true,
                  ),
                  if (widget.payablePreview > 0)
                    widget.infoRowBuilder(
                      'Payable Balance Reduction',
                      DashboardFormatters.currency(
                        widget.payablePreview,
                        showDecimals: true,
                      ),
                      valueColor: AppColors.secondary,
                    ),
                  if (widget.pendingRefundPreview > 0) ...[
                    widget.infoRowBuilder(
                      'Pending Supplier Refund / Credit',
                      DashboardFormatters.currency(
                        widget.pendingRefundPreview,
                        showDecimals: true,
                      ),
                      valueColor: AppColors.warning,
                      isBold: true,
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Paid amount will be tracked as pending supplier refund/credit (not subtracted from unrelated payables).',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reasonCtrl,
              enabled: !_isSubmitting,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
              ),
              decoration: const InputDecoration(
                labelText: 'Return Reason',
                hintText: 'e.g. Defective, damaged packaging',
              ),
            ),
            if (_returnError != null) ...[
              const SizedBox(height: 8),
              Text(
                _returnError!,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isSubmitting
              ? null
              : () async {
                  setState(() {
                    _isSubmitting = true;
                    _returnError = null;
                  });
                  final ret = PurchaseReturn(
                    purchaseId: purchase.id,
                    supplierId: purchase.supplierId,
                    supplierName: purchase.supplierName,
                    totalAmount: purchase.totalAmount,
                    reason: _reasonCtrl.text.trim(),
                    itemsJson: PurchaseItem.encodeList(purchase.items),
                  );

                  try {
                    await widget.purchaseRepo.addPurchaseReturn(
                      ret,
                      purchase.items,
                    );
                  } catch (e) {
                    if (!mounted) return;
                    setState(() {
                      _isSubmitting = false;
                      _returnError = e
                          .toString()
                          .replaceFirst('Bad state: ', '')
                          .replaceFirst('Invalid argument(s): ', '');
                    });
                    return;
                  }

                  if (!context.mounted) return;
                  Navigator.pop(context, true);
                },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.danger,
            foregroundColor: Colors.white,
          ),
          child: Text(_isSubmitting ? 'Processing...' : 'Confirm Return'),
        ),
      ],
    );
  }
}

/// Compact desktop dropdown using [OverlayPortal] so menus always open cleanly
/// below the trigger without covering adjacent controls.
class _PurchasesFilterDropdown extends StatefulWidget {
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  const _PurchasesFilterDropdown({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  State<_PurchasesFilterDropdown> createState() =>
      _PurchasesFilterDropdownState();
}

class _PurchasesFilterDropdownState extends State<_PurchasesFilterDropdown> {
  final OverlayPortalController _overlayController = OverlayPortalController();
  final LayerLink _layerLink = LayerLink();
  final Object _tapRegionGroupId = Object();

  bool _isHovered = false;
  bool _isOpen = false;
  bool _openUpward = false;
  double _menuWidth = 152;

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
      _openUpward = spaceBelow < 210;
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
