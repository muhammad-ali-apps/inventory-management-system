import 'package:flutter/material.dart';
import '../database/compatibility_repository.dart';
import '../database/customer_repository.dart';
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
import '../models/supplier_model.dart';
import '../services/invoice_service.dart';
import '../utils/constants.dart';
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

class _DashboardScreenState extends State<DashboardScreen> {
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
  List<Sale> _sales = [];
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

  Future<void> _loadDashboardData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        _productRepo.getAllProducts(),
        _productRepo.getLowStockProducts(),
        _productRepo.getTotalStockValue(),
        _productRepo.getTotalRetailValue(),
        _compatRepo.getCategories(),
        _compatRepo.getCompatibilityMapForAllProducts(),
        _saleRepo.getAllSales(),
        _purchaseRepo.getAllPurchases(),
        _purchaseRepo.getAllPurchaseReturns(),
        _customerRepo.getAllCustomers(),
        _customerRepo.getUdhaarCustomers(),
        _customerRepo.getTotalUdhaarBalance(),
        _supplierRepo.getAllSuppliers(),
        _supplierRepo.getTotalSupplierBalance(),
      ]);

      if (!mounted) return;

      _products = results[0] as List<Product>;
      _lowStockProducts = results[1] as List<Product>;
      _inventoryCostValue = results[2] as double;
      _inventoryRetailValue = results[3] as double;
      _managedCategories = results[4] as List<AccessoryCategory>;
      _compatibilityMap = results[5] as Map<int, List<DeviceModel>>;
      _sales = results[6] as List<Sale>;
      _purchases = results[7] as List<Purchase>;
      _purchaseReturns = results[8] as List<PurchaseReturn>;
      _customers = results[9] as List<Customer>;
      _udhaarCustomers = results[10] as List<Customer>;
      _totalReceivables = results[11] as double;
      _suppliers = results[12] as List<Supplier>;
      _totalPayables = results[13] as double;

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
      purchases: _purchases,
      purchaseReturns: _purchaseReturns,
      udhaarCustomers: _udhaarCustomers,
      suppliers: _suppliers,
      inventoryCostValue: _inventoryCostValue,
      inventoryRetailValue: _inventoryRetailValue,
      totalReceivables: _totalReceivables,
      totalPayables: _totalPayables,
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

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: initial,
      helpText: 'Select Dashboard Date Range',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primary,
              onPrimary: Colors.white,
              surface: AppColors.surface,
              onSurface: AppColors.textPrimary,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null && mounted) {
      _customRange = picked;
      _selectedPreset = DashboardDatePreset.custom;
      _recomputeViewData();
    }
  }

  void _navigateAndReload(String route) {
    Navigator.pushNamed(context, route).then((_) {
      if (mounted) _loadDashboardData();
    });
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
          : RefreshIndicator(
              onRefresh: _loadDashboardData,
              color: AppColors.primary,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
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
                      onOpenCustomers: () => _navigateAndReload('/customers'),
                      onRestockProduct: (p) => ProductFormDialog.show(
                        context,
                        product: p,
                        onSaved: _loadDashboardData,
                      ),
                      onPrintInvoice: (s) =>
                          _invoiceService.openInvoicePreview(context, s),
                      onNavigate: _navigateAndReload,
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
