import 'package:flutter/material.dart';
import '../database/compatibility_repository.dart';
import '../database/customer_repository.dart';
import '../database/database_helper.dart';
import '../database/product_repository.dart';
import '../database/purchase_repository.dart';
import '../database/sale_repository.dart';
import '../database/supplier_repository.dart';
import '../models/compatibility_models.dart';
import '../models/customer_model.dart';
import '../models/dashboard_models.dart';
import '../models/product_model.dart';
import '../models/purchase_model.dart';
import '../models/sale_model.dart';
import '../models/sale_return_model.dart';
import '../models/supplier_model.dart';
import '../services/invoice_service.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/custom_date_range_dialog.dart';
import '../widgets/dashboard/dashboard_chatbot.dart';
import '../widgets/dashboard/dashboard_header.dart';
import '../widgets/product_form_dialog.dart';
import '../widgets/responsive_scaffold.dart';
import '../widgets/shop_settings_dialog.dart';
import 'dashboards/accessories/accessories_dashboard.dart';

/// Main `/` Dashboard screen for the Mobile & Laptop Accessories Shop.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({Key? key}) : super(key: key);

  @override
  _DashboardScreenState createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with AppShellTabRefreshMixin<DashboardScreen> {
  @override
  String get shellTabRoute => '/';

  @override
  void onShellTabRefreshed() => _loadDashboardData(showFullLoader: false);
  final ProductRepository _productRepo = ProductRepository();
  final CompatibilityRepository _compatRepo = CompatibilityRepository();
  final SaleRepository _saleRepo = SaleRepository();
  final PurchaseRepository _purchaseRepo = PurchaseRepository();
  final CustomerRepository _customerRepo = CustomerRepository();
  final SupplierRepository _supplierRepo = SupplierRepository();
  final InvoiceService _invoiceService = InvoiceService();

  // Cached real records loaded from SQLite
  List<Product> _products = [];
  List<Product> _lowStockProducts = [];
  List<AccessoryCategory> _managedCategories = [];
  Map<int, List<DeviceModel>> _compatibilityMap = {};
  Map<int, List<SellableProductVariant>> _variantsMap = {};
  List<Sale> _sales = [];
  List<SaleReturn> _saleReturns = [];
  List<Purchase> _purchases = [];
  List<PurchaseReturn> _purchaseReturns = [];
  List<Customer> _customers = [];
  List<Customer> _udhaarCustomers = [];
  List<Supplier> _suppliers = [];
  double _inventoryCostValue = 0.0;
  double _inventoryRetailValue = 0.0;
  double _totalReceivables = 0.0;
  double _totalPayables = 0.0;

  // Date range state (default: Last 30 Days)
  DashboardDatePreset _selectedPreset = DashboardDatePreset.last30Days;
  DateTimeRange? _customRange;
  DashboardViewData? _viewData;
  bool _isLoading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData({bool showFullLoader = true}) async {
    if (showFullLoader || _viewData == null) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    } else {
      _loadError = null;
    }
    try {
      final results = await Future.wait<dynamic>([
        _productRepo.getAllProducts(),
        _productRepo.getLowStockProducts(),
        _productRepo.getTotalStockValue(),
        _productRepo.getTotalRetailValue(),
        _compatRepo.getCategories(),
        _compatRepo.getCompatibilityMapForAllProducts(),
        _saleRepo.getAllSales(),
        _saleRepo.getAllSaleReturns(),
        _purchaseRepo.getAllPurchases(),
        _purchaseRepo.getAllPurchaseReturns(),
        _customerRepo.getAllCustomers(),
        _customerRepo.getUdhaarCustomers(),
        _customerRepo.getTotalUdhaarBalance(),
        _supplierRepo.getAllSuppliers(),
        _supplierRepo.getTotalSupplierBalance(),
        _compatRepo.getVariantsMapForAllProducts(),
      ]);

      if (!mounted) return;

      _products = results[0] as List<Product>;
      _lowStockProducts = results[1] as List<Product>;
      _inventoryCostValue = results[2] as double;
      _inventoryRetailValue = results[3] as double;
      _managedCategories = results[4] as List<AccessoryCategory>;
      _compatibilityMap = results[5] as Map<int, List<DeviceModel>>;
      _sales = results[6] as List<Sale>;
      _saleReturns = results[7] as List<SaleReturn>;
      _purchases = results[8] as List<Purchase>;
      _purchaseReturns = results[9] as List<PurchaseReturn>;
      _customers = results[10] as List<Customer>;
      _udhaarCustomers = results[11] as List<Customer>;
      _totalReceivables = results[12] as double;
      _suppliers = results[13] as List<Supplier>;
      _totalPayables = results[14] as double;
      _variantsMap = results[15] as Map<int, List<SellableProductVariant>>;

      _recomputeViewData(stopLoading: true);
    } catch (e) {
      debugPrint('Error loading dashboard data: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = 'Unable to load dashboard data from SQLite: $e';
        });
      }
    }
  }

  void _recomputeViewData({bool stopLoading = false}) {
    final computed = DashboardAnalytics.compute(
      preset: _selectedPreset,
      customRange: _customRange,
      products: _products,
      lowStockProducts: _lowStockProducts,
      managedCategories: _managedCategories,
      sales: _sales,
      saleReturns: _saleReturns,
      purchases: _purchases,
      purchaseReturns: _purchaseReturns,
      udhaarCustomers: _udhaarCustomers,
      suppliers: _suppliers,
      inventoryCostValue: _inventoryCostValue,
      inventoryRetailValue: _inventoryRetailValue,
      totalReceivables: _totalReceivables,
      totalPayables: _totalPayables,
      variantsMap: _variantsMap,
    );

    setState(() {
      _viewData = computed;
      if (stopLoading) {
        _isLoading = false;
      }
    });
  }

  void _onPresetSelected(DashboardDatePreset preset) {
    _selectedPreset = preset;
    _recomputeViewData();
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final initial =
        _customRange ??
        DateTimeRange(start: now.subtract(const Duration(days: 29)), end: now);

    final picked = await CustomDateRangeDialog.show(
      context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialRange: initial,
    );

    if (picked != null && mounted) {
      _customRange = picked;
      _selectedPreset = DashboardDatePreset.custom;
      _recomputeViewData();
    }
  }

  void _navigateAndReload(String route) {
    final shell = AppShellScope.readOf(context);
    if (shell != null && AppShell.isTabRoute(route)) {
      shell.selectRoute(route);
      return;
    }
    Navigator.pushNamed(context, route).then((_) {
      if (mounted) _loadDashboardData(showFullLoader: false);
    });
  }

  /// Opens the existing ProductFormDialog directly for products missing a
  /// category or brand, or a compact selector dialog if multiple need updating.
  Future<void> _openAssignProductField({required bool forCategory}) async {
    final matching = _products.where((p) {
      if (forCategory) {
        return p.category == null || p.category!.trim().isEmpty;
      }
      return p.brand == null || p.brand!.trim().isEmpty;
    }).toList();

    if (matching.isEmpty) {
      _navigateAndReload('/products');
      return;
    }

    if (matching.length == 1) {
      await ProductFormDialog.show(
        context,
        product: matching.first,
        onSaved: _loadDashboardData,
      );
      return;
    }

    final title = forCategory
        ? 'Assign Category to Products'
        : 'Assign Brand to Products';
    final subtitle = forCategory
        ? 'Select an uncategorized product to assign its category.'
        : 'Select a product to assign its brand.';

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
          contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: matching.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, color: AppColors.cardBorder),
                itemBuilder: (context, idx) {
                  final product = matching[idx];
                  return ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    title: Text(
                      product.name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      'Stock: ${product.currentQuantity} ${product.unit} • Cost: ${DashboardFormatters.currency(product.buyingPrice)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    trailing: const Text(
                      'Edit',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryDark,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(dialogCtx).pop();
                      ProductFormDialog.show(
                        this.context,
                        product: product,
                        onSaved: _loadDashboardData,
                      );
                    },
                  );
                },
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                _navigateAndReload('/products');
              },
              child: const Text('Open Product Catalog'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  List<GlobalSearchResult> _handleGlobalSearch(String query) {
    return DashboardAnalytics.searchLoadedData(
      query: query,
      products: _products,
      compatibilityMap: _compatibilityMap,
      customers: _customers,
      suppliers: _suppliers,
      sales: _sales,
      purchases: _purchases,
    );
  }

  void _handleSearchResultSelected(GlobalSearchResult result) {
    switch (result.category) {
      case GlobalSearchCategory.product:
        if (result.product != null) {
          ProductFormDialog.show(
            context,
            product: result.product,
            onSaved: _loadDashboardData,
          );
        } else {
          _navigateAndReload('/products');
        }
        break;
      case GlobalSearchCategory.customer:
        _navigateAndReload('/customers');
        break;
      case GlobalSearchCategory.supplier:
      case GlobalSearchCategory.purchase:
        _navigateAndReload('/purchases');
        break;
      case GlobalSearchCategory.sale:
        if (result.sale != null) {
          _invoiceService.openInvoicePreview(context, result.sale!);
        } else {
          _navigateAndReload('/sales');
        }
        break;
    }
  }

  void _handleNotificationSelected(DashboardNotificationItem item) {
    if (item.productToRestock != null) {
      ProductFormDialog.show(
        context,
        product: item.productToRestock,
        onSaved: _loadDashboardData,
      );
      return;
    }
    _navigateAndReload(item.route);
  }

  Future<void> _confirmAndResetAllData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          title: const Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: AppColors.danger,
                size: 22,
              ),
              SizedBox(width: 8),
              Text(
                'Reset All Data?',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          content: const SizedBox(
            width: 420,
            child: Text(
              'This will permanently delete all products, sales, purchases, returns, customers, suppliers, payments, investments, and custom store settings. Default accessory categories will be restored.\n\nThis action cannot be undone.',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
                elevation: 0,
              ),
              child: const Text('Reset All Data'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isLoading = true);
    try {
      await DatabaseHelper().resetAllData();
      await ShopProfileService().resetToDefaults();
      _selectedPreset = DashboardDatePreset.last30Days;
      _customRange = null;
      await _loadDashboardData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('All application data has been reset.'),
            backgroundColor: AppColors.secondary,
          ),
        );
      }
    } catch (e) {
      debugPrint('Error resetting application data: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to reset data: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _viewData;

    return ResponsiveScaffold(
      title: 'Dashboard',
      currentRoute: '/',
      showAppBar: false,
      customHeader: DashboardHeader(
        title: 'Dashboard',
        isLoading: _isLoading,
        onRefresh: _loadDashboardData,
        onResetData: _confirmAndResetAllData,
        onOpenStoreSettings: () => ShopSettingsDialog.show(context),
        onNavigate: _navigateAndReload,
      ),
      body: _isLoading && data == null
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : _loadError != null && data == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 32,
                      color: AppColors.danger,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _loadError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: _loadDashboardData,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : data == null
          ? const Center(
              child: Text(
                'No dashboard data available.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            )
          : Stack(
              children: [
                RefreshIndicator(
                  onRefresh: _loadDashboardData,
                  color: AppColors.primary,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 76),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1520),
                        child: AccessoriesDashboard(
                          data: data,
                          selectedPreset: _selectedPreset,
                          onPresetSelected: _onPresetSelected,
                          onPickCustomRange: _pickCustomDateRange,
                          onNewSale: () => _navigateAndReload('/add_sale'),
                          onAddProduct: () => ProductFormDialog.show(
                            context,
                            onSaved: _loadDashboardData,
                          ),
                          onAddPurchase: () => _navigateAndReload('/purchases'),
                          onOpenCustomers: () =>
                              _navigateAndReload('/customers'),
                          onRestockProduct: (p) => ProductFormDialog.show(
                            context,
                            product: p,
                            onSaved: _loadDashboardData,
                          ),
                          onPrintInvoice: (s) =>
                              _invoiceService.openInvoicePreview(context, s),
                          onNavigate: _navigateAndReload,
                          onAssignBrand: () =>
                              _openAssignProductField(forCategory: false),
                          onAssignCategory: () =>
                              _openAssignProductField(forCategory: true),
                          onOpenCategory: (_) =>
                              _navigateAndReload('/products'),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 20,
                  bottom: 18,
                  child: DashboardChatbot(
                    data: data,
                    products: _products,
                    customers: _customers,
                    suppliers: _suppliers,
                    onNavigate: _navigateAndReload,
                  ),
                ),
              ],
            ),
    );
  }
}
