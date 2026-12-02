import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../core/theme/app_theme.dart';
import '../database/product_repository.dart';
import '../database/purchase_repository.dart';
import '../database/supplier_repository.dart';
import '../models/dashboard_models.dart';
import '../models/product_model.dart';
import '../models/purchase_model.dart';
import '../models/supplier_model.dart';
import '../utils/constants.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/erp_empty_state.dart';
import '../widgets/responsive_scaffold.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  _PurchasesScreenState createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen>
    with SingleTickerProviderStateMixin, AppShellTabRefreshMixin<PurchasesScreen> {
  @override
  String get shellTabRoute => '/purchases';

  @override
  void onShellTabRefreshed() => _loadData(showFullLoader: false);
  static final DateFormat _dateFmt = DateFormat('dd MMM yyyy');
  static final List<TextInputFormatter> _intFormatters = [
    FilteringTextInputFormatter.digitsOnly,
  ];
  static final List<TextInputFormatter> _decimalFormatters = [
    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
  ];

  final PurchaseRepository _purchaseRepo = PurchaseRepository();
  final SupplierRepository _supplierRepo = SupplierRepository();
  final ProductRepository _productRepo = ProductRepository();

  late TabController _tabController;

  List<Purchase> _purchases = [];
  List<PurchaseReturn> _purchaseReturns = [];
  Map<int, double> _returnedAmountByPurchaseId = {};
  List<Supplier> _suppliers = [];
  List<Product> _products = [];

  bool _isLoading = true;
  double _totalSupplierBalance = 0.0;
  double _totalPurchasesAmount = 0.0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData(showFullLoader: true);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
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
      ]);

      if (!mounted) return;
      final purchases = results[0] as List<Purchase>;
      final returns = results[1] as List<PurchaseReturn>;
      final suppliers = results[2] as List<Supplier>;
      final products = results[3] as List<Product>;
      final totalBalance = results[4] as double;
      final totalPurchases = results[5] as double;

      final returnedMap = <int, double>{};
      for (final r in returns) {
        if (r.purchaseId != null) {
          returnedMap[r.purchaseId!] =
              (returnedMap[r.purchaseId!] ?? 0.0) + r.totalAmount;
        }
      }

      setState(() {
        _purchases = purchases;
        _purchaseReturns = returns;
        _returnedAmountByPurchaseId = returnedMap;
        _suppliers = suppliers;
        _products = products;
        _totalSupplierBalance = totalBalance;
        _totalPurchasesAmount = totalPurchases;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading purchases data: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  double _returnedAmountForPurchase(Purchase po) {
    if (po.id == null) return 0.0;
    return _returnedAmountByPurchaseId[po.id!] ?? 0.0;
  }

  bool _isFullyReturned(Purchase po) {
    final ret = _returnedAmountForPurchase(po);
    return po.totalAmount > 0 && ret >= (po.totalAmount - 0.01);
  }

  bool _isPartiallyReturned(Purchase po) {
    final ret = _returnedAmountForPurchase(po);
    return ret > 0 && !_isFullyReturned(po);
  }

  int get _pendingOrdersCount => _purchases
      .where((po) => po.dueAmount > 0 && !_isFullyReturned(po))
      .length;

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
                ? '"${supplier.name}" still has an outstanding balance of ${DashboardFormatters.currency(supplier.balance)}. Deleting removes the supplier profile while keeping historical purchase records intact.'
                : 'Remove "${supplier.name}" from your suppliers list? Historical purchase records will remain intact.',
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
      await _supplierRepo.deleteSupplier(supplier.id!);
      await _loadData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Supplier "${supplier.name}" removed.'),
          backgroundColor: AppColors.secondary,
        ),
      );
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

  void _openCreatePurchaseDialog() {
    Supplier? selectedSupplier = _suppliers.isNotEmpty
        ? _suppliers.first
        : null;
    Product? selectedProduct = _products.isNotEmpty ? _products.first : null;
    DateTime purchaseDate = DateTime.now();

    final invoiceCtrl = TextEditingController(
      text:
          'PO-${DateTime.now().millisecondsSinceEpoch.toString().substring(6)}',
    );
    final qtyCtrl = TextEditingController(text: '1');
    final costPriceCtrl = TextEditingController(
      text: selectedProduct != null
          ? selectedProduct.buyingPrice.toStringAsFixed(0)
          : '',
    );
    final discountCtrl = TextEditingController();
    final paidAmountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String paymentMethod = 'Cash';
    bool paidManuallyEdited = false;
    String? formError;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
          final cost = double.tryParse(costPriceCtrl.text.trim()) ?? 0.0;
          final rawSubtotal = qty * cost;
          final discount = double.tryParse(discountCtrl.text.trim()) ?? 0.0;
          final appliedDiscount = discount.clamp(0.0, rawSubtotal);
          final total = (rawSubtotal - appliedDiscount) > 0
              ? (rawSubtotal - appliedDiscount)
              : 0.0;

          final double paid = paymentMethod == 'Credit'
              ? 0.0
              : (paidManuallyEdited
                    ? (double.tryParse(paidAmountCtrl.text.trim()) ?? 0.0)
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
                                    'sup-${selectedSupplier?.id}-${_suppliers.length}',
                                  ),
                                  initialValue:
                                      _suppliers.contains(selectedSupplier)
                                      ? selectedSupplier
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
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  onChanged: (val) => setModalState(
                                    () => selectedSupplier = val,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Tooltip(
                                message: 'Add new supplier',
                                child: SizedBox(
                                  height: 40,
                                  width: 38,
                                  child: OutlinedButton(
                                    onPressed: () async {
                                      final created =
                                          await _openAddSupplierDialog();
                                      if (created != null) {
                                        setModalState(() {
                                          for (final s in _suppliers) {
                                            if (s.id == created.id) {
                                              selectedSupplier = s;
                                              break;
                                            }
                                          }
                                        });
                                      }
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
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: purchaseDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(DateTime.now().year + 1),
                              );
                              if (picked != null) {
                                setModalState(() => purchaseDate = picked);
                              }
                            },
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusMd,
                            ),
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
                                _dateFmt.format(purchaseDate),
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
                            controller: invoiceCtrl,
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
                            initialValue: selectedProduct,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Product / Accessory *',
                              isDense: true,
                            ),
                            items: _products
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
                            onChanged: (val) {
                              setModalState(() {
                                selectedProduct = val;
                                if (val != null) {
                                  costPriceCtrl.text = val.buyingPrice
                                      .toStringAsFixed(0);
                                }
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Quantity, Purchase Price & Optional Discount
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: qtyCtrl,
                            inputFormatters: _intFormatters,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Quantity *',
                              isDense: true,
                            ),
                            onChanged: (_) => setModalState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: costPriceCtrl,
                            inputFormatters: _decimalFormatters,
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
                            onChanged: (_) => setModalState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: discountCtrl,
                            inputFormatters: _decimalFormatters,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              labelText: 'Discount (Optional)',
                              prefixText: '${AppStrings.currency} ',
                              isDense: true,
                            ),
                            onChanged: (_) => setModalState(() {}),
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
                            initialValue: paymentMethod,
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
                            onChanged: (val) {
                              if (val != null) {
                                setModalState(() {
                                  paymentMethod = val;
                                  if (val == 'Credit') {
                                    paidManuallyEdited = true;
                                    paidAmountCtrl.text = '0';
                                  } else {
                                    paidManuallyEdited = false;
                                    paidAmountCtrl.text = total.toStringAsFixed(
                                      0,
                                    );
                                  }
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: paidAmountCtrl,
                            enabled: paymentMethod != 'Credit',
                            inputFormatters: _decimalFormatters,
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
                              hintText: paymentMethod == 'Credit'
                                  ? '0'
                                  : total.toStringAsFixed(0),
                              isDense: true,
                            ),
                            onChanged: (_) => setModalState(() {
                              paidManuallyEdited = true;
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Notes (Optional)
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      style: const TextStyle(fontSize: 12.5),
                      decoration: const InputDecoration(
                        labelText: 'Notes (Optional)',
                        hintText:
                            'Invoice reference, courier, or warranty notes',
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
                          _infoRow(
                            'Total Amount',
                            DashboardFormatters.currency(
                              total,
                              showDecimals: true,
                            ),
                            valueColor: AppColors.primaryDark,
                            isBold: true,
                          ),
                          const SizedBox(height: 4),
                          _infoRow(
                            'Paid Amount',
                            DashboardFormatters.currency(
                              paid,
                              showDecimals: true,
                            ),
                            valueColor: AppColors.success,
                          ),
                          const SizedBox(height: 4),
                          _infoRow(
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

                    if (formError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        formError!,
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
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                onPressed: () async {
                  if (selectedProduct == null) {
                    setModalState(
                      () => formError = 'Please select a product to purchase.',
                    );
                    return;
                  }
                  if (qty <= 0) {
                    setModalState(
                      () => formError = 'Quantity must be at least 1.',
                    );
                    return;
                  }
                  if (cost < 0) {
                    setModalState(
                      () => formError = 'Purchase price cannot be negative.',
                    );
                    return;
                  }
                  if (discount > rawSubtotal) {
                    setModalState(
                      () => formError = 'Discount cannot exceed item subtotal.',
                    );
                    return;
                  }
                  if (paid > total) {
                    setModalState(
                      () => formError =
                          'Paid amount cannot exceed total purchase amount.',
                    );
                    return;
                  }

                  final due = (total - paid) > 0 ? (total - paid) : 0.0;
                  final status = due <= 0
                      ? 'Paid'
                      : (paid > 0 ? 'Partial' : 'Due');

                  final effectiveUnitCost = qty > 0 ? (total / qty) : cost;
                  final item = PurchaseItem(
                    productId: selectedProduct!.id!,
                    productName: selectedProduct!.name,
                    sku: selectedProduct!.sku,
                    quantity: qty,
                    costPrice: effectiveUnitCost,
                    subtotal: total,
                  );

                  final noteParts = <String>[];
                  if (appliedDiscount > 0) {
                    noteParts.add(
                      'Discount: ${DashboardFormatters.currency(appliedDiscount)}',
                    );
                  }
                  if (notesCtrl.text.trim().isNotEmpty) {
                    noteParts.add(notesCtrl.text.trim());
                  }

                  final purchase = Purchase(
                    supplierId: selectedSupplier?.id,
                    supplierName: selectedSupplier?.name ?? 'General Supplier',
                    invoiceNo: invoiceCtrl.text.trim().isNotEmpty
                        ? invoiceCtrl.text.trim()
                        : 'PO-${DateTime.now().millisecondsSinceEpoch}',
                    totalAmount: total,
                    paidAmount: paid,
                    dueAmount: due,
                    paymentStatus: status,
                    paymentMethod: paymentMethod,
                    purchaseDate: purchaseDate,
                    notes: noteParts.isNotEmpty ? noteParts.join(' • ') : null,
                    items: [item],
                  );

                  await _purchaseRepo.addPurchase(purchase);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _loadData();
                  if (!mounted) return;
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Purchase saved. Stock increased by $qty unit${qty == 1 ? '' : 's'}.',
                      ),
                      backgroundColor: AppColors.success,
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('Save Purchase'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showPurchaseDetailDialog(Purchase po) {
    final returned = _returnedAmountForPurchase(po);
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
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '${it.productName} × ${it.quantity}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                          Text(
                            DashboardFormatters.currency(it.subtotal),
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
                if (returned > 0)
                  _infoRow(
                    'Returned Amount',
                    DashboardFormatters.currency(returned, showDecimals: true),
                    valueColor: AppColors.danger,
                  ),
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

  void _openPurchaseReturnDialog(Purchase purchase) {
    final reasonCtrl = TextEditingController(text: 'Damaged stock');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: const Text(
          'Return Purchase to Supplier',
          style: AppTheme.cardTitleStyle,
        ),
        content: SizedBox(
          width: 420,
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
              const SizedBox(height: 8),
              Text(
                'Return Value: ${DashboardFormatters.currency(purchase.totalAmount, showDecimals: true)}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                  color: AppColors.danger,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                ),
                decoration: const InputDecoration(
                  labelText: 'Return Reason',
                  hintText: 'e.g. Defective, damaged packaging',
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
              final ret = PurchaseReturn(
                purchaseId: purchase.id,
                supplierId: purchase.supplierId,
                supplierName: purchase.supplierName,
                totalAmount: purchase.totalAmount,
                reason: reasonCtrl.text.trim(),
              );

              await _purchaseRepo.addPurchaseReturn(ret, purchase.items);
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              await _loadData();
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Purchase return recorded and stock adjusted.'),
                  backgroundColor: AppColors.secondary,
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
      ),
    );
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
                  'Purchases & Suppliers',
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
                  'Record incoming accessory stock, supplier accounts and payables.',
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
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // 1. Four Clean Summary Cards
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = [
                        _buildSummaryCard(
                          label: 'Total Purchase Amount',
                          value: DashboardFormatters.currency(
                            _totalPurchasesAmount,
                          ),
                          subtitle:
                              '${_purchases.length} purchase${_purchases.length == 1 ? '' : 's'} recorded',
                          color: AppColors.primary,
                          iconBg: AppColors.primaryLight,
                          icon: Icons.shopping_bag_outlined,
                        ),
                        _buildSummaryCard(
                          label: 'Outstanding Payables',
                          value: DashboardFormatters.currency(
                            _totalSupplierBalance,
                          ),
                          subtitle: _totalSupplierBalance > 0
                              ? 'Unpaid balance owed to suppliers'
                              : 'All supplier accounts settled',
                          color: _totalSupplierBalance > 0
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
                          subtitle: 'Active vendor accounts',
                          color: AppColors.secondary,
                          iconBg: AppColors.surfaceSubtle,
                          icon: Icons.business_outlined,
                        ),
                        _buildSummaryCard(
                          label: 'Pending Orders',
                          value: '$_pendingOrdersCount',
                          subtitle: _pendingOrdersCount > 0
                              ? 'Purchases with remaining balance'
                              : 'No pending balances',
                          color: _pendingOrdersCount > 0
                              ? AppColors.warning
                              : AppColors.success,
                          iconBg: _pendingOrdersCount > 0
                              ? AppColors.warningLight
                              : AppColors.successLight,
                          icon: Icons.pending_actions_outlined,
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

                  const SizedBox(height: 14),

                  // 2. Navigation Tabs + Tab Content Card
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
                    fontSize: 17.5,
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

  // ---------------------------------------------------------------------------
  // 3. Purchases Tab (Purchase History Table + Compact Empty State)
  // ---------------------------------------------------------------------------

  Widget _buildPurchaseStatusBadge(Purchase po) {
    final bool fullyReturned = _isFullyReturned(po);
    final bool partiallyReturned = _isPartiallyReturned(po);

    String label;
    Color fg;
    Color bg;

    if (fullyReturned) {
      label = 'Returned';
      fg = AppColors.danger;
      bg = AppColors.dangerLight;
    } else if (partiallyReturned) {
      label = 'Partial Return';
      fg = AppColors.warning;
      bg = AppColors.warningLight;
    } else if (po.dueAmount <= 0) {
      label = 'Received';
      fg = AppColors.success;
      bg = AppColors.successLight;
    } else if (po.paidAmount > 0) {
      label = 'Partial';
      fg = AppColors.warning;
      bg = AppColors.warningLight;
    } else {
      label = 'Pending';
      fg = AppColors.danger;
      bg = AppColors.dangerLight;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildPurchasesTab() {
    return Column(
      children: [
        // Section Header Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.cardBorder)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Purchase History',
                    style: AppTheme.cardTitleStyle,
                  ),
                  if (_purchaseReturns.isNotEmpty)
                    Text(
                      '${_purchaseReturns.length} supplier return${_purchaseReturns.length == 1 ? '' : 's'} recorded',
                      style: AppTheme.cardSubtitleStyle,
                    ),
                ],
              ),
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
                  minimumSize: const Size(0, 34),
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: _purchases.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: ErpEmptyState(
                        icon: Icons.shopping_bag_outlined,
                        title: 'No purchases recorded yet',
                        description:
                            'Create your first purchase to record incoming stock.',
                        actionLabel: 'Create First Purchase',
                        onAction: _openCreatePurchaseDialog,
                      ),
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final double tableWidth = constraints.maxWidth > 1040
                        ? constraints.maxWidth
                        : 1040;
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: tableWidth,
                        child: Column(
                          children: [
                            // 9-Column Table Header
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                              color: AppColors.background,
                              child: const Row(
                                children: [
                                  Expanded(
                                    flex: 14,
                                    child: Text(
                                      'PURCHASE ID',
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
                                      'PAID',
                                      textAlign: TextAlign.right,
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  Expanded(
                                    flex: 10,
                                    child: Text(
                                      'BALANCE',
                                      textAlign: TextAlign.right,
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  Expanded(
                                    flex: 11,
                                    child: Text(
                                      'STATUS',
                                      textAlign: TextAlign.center,
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  SizedBox(
                                    width: 78,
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
                                itemCount: _purchases.length,
                                separatorBuilder: (_, __) => const Divider(
                                  height: 1,
                                  color: AppColors.cardBorder,
                                ),
                                itemBuilder: (context, idx) =>
                                    _buildPurchaseRow(_purchases[idx]),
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
              ? po.items.first.productName
              : '${po.items.first.productName} +${po.items.length - 1} more');
    final fullyReturned = _isFullyReturned(po);

    return InkWell(
      onTap: () => _showPurchaseDetailDialog(po),
      hoverColor: AppColors.surfaceHover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            // Purchase ID
            Expanded(
              flex: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    po.invoiceNo,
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
                    po.paymentMethod,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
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
              child: Text(
                _dateFmt.format(po.purchaseDate),
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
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
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (totalUnits > 0)
                      Text(
                        '$totalUnits unit${totalUnits == 1 ? '' : 's'}',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Total Amount
            Expanded(
              flex: 11,
              child: Text(
                DashboardFormatters.currency(po.totalAmount),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: fullyReturned
                      ? AppColors.textMuted
                      : AppColors.textPrimary,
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
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // Balance
            Expanded(
              flex: 10,
              child: Text(
                DashboardFormatters.currency(po.dueAmount),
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
              flex: 11,
              child: Center(child: _buildPurchaseStatusBadge(po)),
            ),
            // Actions
            SizedBox(
              width: 78,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.visibility_outlined,
                      size: 17,
                      color: AppColors.textSecondary,
                    ),
                    tooltip: 'View purchase details',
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
                      tooltip: 'Return purchase to supplier',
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
  // 5. Suppliers Tab (Clean 6-Column Supplier Table)
  // ---------------------------------------------------------------------------

  Widget _buildSuppliersTab() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.cardBorder)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Suppliers', style: AppTheme.cardTitleStyle),
              ElevatedButton.icon(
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
                  minimumSize: const Size(0, 34),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _suppliers.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: ErpEmptyState(
                        icon: Icons.business_outlined,
                        title: 'No suppliers added yet',
                        description:
                            'Add your first supplier to track purchases and payables.',
                        actionLabel: 'Add First Supplier',
                        onAction: () => _openAddSupplierDialog(),
                      ),
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final double tableWidth = constraints.maxWidth > 920
                        ? constraints.maxWidth
                        : 920;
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
                                vertical: 9,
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
                                    flex: 17,
                                    child: Text(
                                      'TOTAL PURCHASES',
                                      textAlign: TextAlign.right,
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  Expanded(
                                    flex: 16,
                                    child: Text(
                                      'OUTSTANDING BALANCE',
                                      textAlign: TextAlign.right,
                                      style: AppTheme.tableHeaderStyle,
                                    ),
                                  ),
                                  Expanded(
                                    flex: 14,
                                    child: Text(
                                      'LAST PURCHASE',
                                      textAlign: TextAlign.right,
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
                                itemCount: _suppliers.length,
                                separatorBuilder: (_, __) => const Divider(
                                  height: 1,
                                  color: AppColors.cardBorder,
                                ),
                                itemBuilder: (context, idx) =>
                                    _buildSupplierRow(_suppliers[idx]),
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
    final supPurchases = _purchasesForSupplier(sup);
    final totalPurchased = supPurchases.fold<double>(
      0.0,
      (sum, p) => sum + p.totalAmount,
    );
    final DateTime? lastDate = supPurchases.isNotEmpty
        ? supPurchases.first.purchaseDate
        : null;

    return InkWell(
      onTap: () => _showSupplierDetailDialog(sup),
      hoverColor: AppColors.surfaceHover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            // Supplier Name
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
                        color: AppColors.textPrimary,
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
            // Total Purchases
            Expanded(
              flex: 17,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    DashboardFormatters.currency(totalPurchased),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    '${supPurchases.length} order${supPurchases.length == 1 ? '' : 's'}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            // Outstanding Balance
            Expanded(
              flex: 16,
              child: Text(
                DashboardFormatters.currency(sup.balance),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: sup.balance > 0 ? AppColors.danger : AppColors.success,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // Last Purchase
            Expanded(
              flex: 14,
              child: Text(
                lastDate != null ? _dateFmt.format(lastDate) : 'No purchases',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  color: lastDate != null
                      ? AppColors.textSecondary
                      : AppColors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // Actions
            SizedBox(
              width: 148,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (sup.balance > 0)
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
