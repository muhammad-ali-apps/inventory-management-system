import 'dart:io';
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../database/product_repository.dart';
import '../models/compatibility_models.dart';
import '../models/dashboard_models.dart';
import '../models/product_model.dart';
import '../utils/constants.dart';
import '../widgets/category_management_dialog.dart';
import '../widgets/dashboard/common/erp_empty_state.dart';
import '../widgets/product_form_dialog.dart';
import '../widgets/responsive_scaffold.dart';

/// Professional Desktop ERP Product Catalog for Mobile & Laptop Accessories.
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  _ProductsScreenState createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final ProductRepository _productRepo = ProductRepository();
  final CompatibilityRepository _compatRepo = CompatibilityRepository();
  final TextEditingController _searchController = TextEditingController();

  List<Product> _products = [];
  List<Product> _filteredProducts = [];
  List<AccessoryCategory> _managedCategories = [];
  List<DeviceBrand> _deviceBrands = [];
  List<DeviceModel> _deviceModels = [];
  Map<int, List<DeviceModel>> _compatibilityMap = {};
  Map<int, List<SellableProductVariant>> _variantsMap = {};

  bool _isLoading = true;
  bool _isGridView = false;

  // Filters
  String _searchQuery = '';
  String _selectedCategory = 'All';
  String _selectedBrand = 'All';
  int? _selectedCompatBrandId;
  int? _selectedCompatModelId;
  String _selectedStatus = 'All'; // All, In Stock, Low Stock, Out of Stock

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadProducts() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait<dynamic>([
        _productRepo.getAllProducts(),
        _compatRepo.getCategories(),
        _compatRepo.getDeviceBrands(),
        _compatRepo.getDeviceModels(),
        _compatRepo.getCompatibilityMapForAllProducts(),
        _compatRepo.getVariantsMapForAllProducts(),
      ]);

      if (!mounted) return;
      setState(() {
        _products = results[0] as List<Product>;
        _managedCategories = results[1] as List<AccessoryCategory>;
        _deviceBrands = results[2] as List<DeviceBrand>;
        _deviceModels = results[3] as List<DeviceModel>;
        _compatibilityMap = results[4] as Map<int, List<DeviceModel>>;
        _variantsMap = results[5] as Map<int, List<SellableProductVariant>>;
        _isLoading = false;
      });
      _applyFilters();
    } catch (e) {
      debugPrint('Error loading products: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<String> get _categoryOptions {
    final names = <String>{
      ..._managedCategories.map((c) => c.name),
      ..._products
          .map((p) => p.category?.trim() ?? '')
          .where((c) => c.isNotEmpty),
    }.toList()..sort();
    return ['All', ...names];
  }

  List<String> get _brandOptions {
    final brands =
        _products
            .map((p) => p.brand?.trim() ?? '')
            .where((b) => b.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return ['All', ...brands];
  }

  List<DeviceModel> get _filteredModelOptions {
    if (_selectedCompatBrandId == null) return _deviceModels;
    return _deviceModels
        .where((m) => m.brandId == _selectedCompatBrandId)
        .toList();
  }

  bool get _hasActiveFilters =>
      _searchQuery.isNotEmpty ||
      _selectedCategory != 'All' ||
      _selectedBrand != 'All' ||
      _selectedCompatBrandId != null ||
      _selectedCompatModelId != null ||
      _selectedStatus != 'All';

  void _resetFilters() {
    _searchController.clear();
    _searchQuery = '';
    _selectedCategory = 'All';
    _selectedBrand = 'All';
    _selectedCompatBrandId = null;
    _selectedCompatModelId = null;
    _selectedStatus = 'All';
    _applyFilters();
  }

  void _applyFilters() {
    final q = _searchQuery.trim().toLowerCase();
    setState(() {
      _filteredProducts = _products.where((p) {
        final mappedModels = p.id != null
            ? (_compatibilityMap[p.id!] ?? const <DeviceModel>[])
            : const <DeviceModel>[];
        final variants = p.id != null
            ? (_variantsMap[p.id!] ?? const <SellableProductVariant>[])
            : const <SellableProductVariant>[];

        // 1. Search by name, SKU, barcode (+ variant SKU/barcode)
        bool matchesSearch = q.isEmpty;
        if (!matchesSearch) {
          matchesSearch =
              p.name.toLowerCase().contains(q) ||
              (p.sku?.toLowerCase().contains(q) ?? false) ||
              (p.barcode?.toLowerCase().contains(q) ?? false) ||
              variants.any(
                (v) =>
                    (v.sku?.toLowerCase().contains(q) ?? false) ||
                    (v.barcode?.toLowerCase().contains(q) ?? false),
              );
        }

        // 2. Category
        final matchesCategory =
            _selectedCategory == 'All' || p.category == _selectedCategory;

        // 3. Accessory Brand
        final matchesBrand =
            _selectedBrand == 'All' || p.brand == _selectedBrand;

        // 4. Compatible Device Brand (only explicit mappings)
        final matchesCompatBrand =
            _selectedCompatBrandId == null ||
            mappedModels.any((m) => m.brandId == _selectedCompatBrandId);

        // 5. Compatible Device Model (only explicit mappings)
        final matchesCompatModel =
            _selectedCompatModelId == null ||
            mappedModels.any((m) => m.id == _selectedCompatModelId);

        // 6. Stock Status
        bool matchesStatus = true;
        if (_selectedStatus == 'In Stock') {
          matchesStatus =
              p.currentQuantity >= p.minStockLevel && p.currentQuantity > 0;
        } else if (_selectedStatus == 'Low Stock') {
          matchesStatus =
              p.currentQuantity < p.minStockLevel && p.currentQuantity > 0;
        } else if (_selectedStatus == 'Out of Stock') {
          matchesStatus = p.currentQuantity <= 0;
        }

        return matchesSearch &&
            matchesCategory &&
            matchesBrand &&
            matchesCompatBrand &&
            matchesCompatModel &&
            matchesStatus;
      }).toList();
    });
  }

  String _compatibilitySummary(Product p) {
    final models = p.id != null
        ? (_compatibilityMap[p.id!] ?? const <DeviceModel>[])
        : const <DeviceModel>[];
    if (models.isNotEmpty) {
      if (models.length == 1) return models.first.fullLabel;
      if (models.length == 2) {
        return '${models[0].fullLabel}, ${models[1].fullLabel}';
      }
      return '${models[0].fullLabel}, ${models[1].fullLabel} +${models.length - 2}';
    }
    if (p.deviceType == 'universal') {
      return 'Universal';
    }
    return '${p.deviceTypeLabel} (Unspecified)';
  }

  Color _stockColor(Product p) {
    if (p.currentQuantity <= 0) return AppColors.danger;
    if (p.currentQuantity < p.minStockLevel) return AppColors.warning;
    if (p.currentQuantity > p.maxStockLevel) return AppColors.info;
    return AppColors.success;
  }

  Color _stockBg(Product p) {
    if (p.currentQuantity <= 0) return AppColors.dangerLight;
    if (p.currentQuantity < p.minStockLevel) return AppColors.warningLight;
    if (p.currentQuantity > p.maxStockLevel) return AppColors.infoLight;
    return AppColors.successLight;
  }

  void _openAddProduct() {
    ProductFormDialog.show(context, onSaved: _loadProducts);
  }

  void _openEditProduct(Product product) {
    ProductFormDialog.show(context, product: product, onSaved: _loadProducts);
  }

  Future<void> _deleteProduct(Product product) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.danger),
            SizedBox(width: 8),
            Text('Delete Accessory?'),
          ],
        ),
        content: Text(
          'Permanently delete "${product.name}" and its compatibility mappings?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true && product.id != null) {
      await _productRepo.deleteProduct(product.id!);
      _loadProducts();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Accessory deleted from catalog'),
          backgroundColor: AppColors.secondary,
        ),
      );
    }
  }

  void _showProductDetails(Product product) {
    final models = product.id != null
        ? (_compatibilityMap[product.id!] ?? const <DeviceModel>[])
        : const <DeviceModel>[];
    final variants = product.id != null
        ? (_variantsMap[product.id!] ?? const <SellableProductVariant>[])
        : const <SellableProductVariant>[];
    final specs = product.specifications.nonEmptyEntries;
    final stockVal = product.currentQuantity * product.buyingPrice;
    final profitPerUnit = product.sellingPrice - product.buyingPrice;
    final marginPct = product.buyingPrice > 0
        ? (profitPerUnit / product.buyingPrice) * 100
        : 0.0;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: Row(
          children: [
            _buildThumbnail(product, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    '${product.brand ?? 'Unbranded'} • ${product.category ?? 'Uncategorized'}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Divider(color: AppColors.cardBorder),
                _detailRow('SKU', product.sku ?? 'Not set'),
                _detailRow('Barcode', product.barcode ?? 'Not set'),
                _detailRow('Device Type', product.deviceTypeLabel),
                _detailRow(
                  'Compatibility',
                  models.isNotEmpty
                      ? models.map((m) => m.fullLabel).join(', ')
                      : (product.deviceType == 'universal'
                            ? 'Universal (No specific model required)'
                            : 'No compatible models mapped'),
                ),
                _detailRow(
                  'Stock',
                  '${product.currentQuantity} ${product.unit} (${product.stockStatus})',
                ),
                _detailRow(
                  'Min / Max Alert',
                  'Min: ${product.minStockLevel} • Max: ${product.maxStockLevel}',
                ),
                _detailRow(
                  'Purchase Price',
                  DashboardFormatters.currency(product.buyingPrice),
                ),
                _detailRow(
                  'Selling Price',
                  DashboardFormatters.currency(product.sellingPrice),
                ),
                _detailRow(
                  'Est. Margin / Unit',
                  '${profitPerUnit >= 0 ? '+' : ''}${DashboardFormatters.currency(profitPerUnit)} (${marginPct.toStringAsFixed(1)}%)',
                ),
                _detailRow(
                  'Stock Cost Value',
                  DashboardFormatters.currency(stockVal),
                ),
                if (specs.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Specifications',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: specs.entries
                        .map(
                          (e) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: AppTheme.subtlePanelDecoration(),
                            child: Text(
                              '${e.key}: ${e.value}',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
                if (variants.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Sellable Variants',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...variants.map(
                    (v) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• ${v.displaySummary} — Stock: ${v.stockQuantity}${v.sku != null ? ' • SKU: ${v.sku}' : ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
                if (product.description != null &&
                    product.description!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Notes',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    product.description!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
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
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _openEditProduct(product);
            },
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('Edit Accessory'),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              '$label:',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inStockCount = _products
        .where(
          (p) => p.currentQuantity >= p.minStockLevel && p.currentQuantity > 0,
        )
        .length;
    final lowStockCount = _products
        .where(
          (p) => p.currentQuantity < p.minStockLevel && p.currentQuantity > 0,
        )
        .length;
    final outOfStockCount = _products
        .where((p) => p.currentQuantity <= 0)
        .length;

    return ResponsiveScaffold(
      title: 'Accessories Product Catalog',
      currentRoute: '/products',
      actions: [
        OutlinedButton.icon(
          onPressed: () =>
              CategoryManagementDialog.show(context, onChanged: _loadProducts),
          icon: const Icon(Icons.category_outlined, size: 15),
          label: const Text('Categories'),
        ),
        const SizedBox(width: 8),
        ElevatedButton.icon(
          onPressed: _openAddProduct,
          icon: const Icon(Icons.add_rounded, size: 16),
          label: const Text('Add Accessory'),
        ),
        const SizedBox(width: 8),
        IconButton(
          icon: Icon(
            _isGridView ? Icons.table_rows_outlined : Icons.grid_view_outlined,
          ),
          tooltip: _isGridView ? 'Switch to Table View' : 'Switch to Grid View',
          onPressed: () => setState(() => _isGridView = !_isGridView),
        ),
        IconButton(
          icon: const Icon(Icons.refresh_rounded),
          tooltip: 'Refresh Catalog',
          onPressed: _loadProducts,
        ),
        const SizedBox(width: 6),
      ],
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // Summary Strip + Multi-Filter Bar
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: AppTheme.cardDecoration(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _statusSummaryTile(
                              'Total Accessories',
                              '${_products.length}',
                              AppColors.secondary,
                              _selectedStatus == 'All',
                              () {
                                _selectedStatus = 'All';
                                _applyFilters();
                              },
                            ),
                            const SizedBox(width: 10),
                            _statusSummaryTile(
                              'In Stock',
                              '$inStockCount',
                              AppColors.success,
                              _selectedStatus == 'In Stock',
                              () {
                                _selectedStatus = 'In Stock';
                                _applyFilters();
                              },
                            ),
                            const SizedBox(width: 10),
                            _statusSummaryTile(
                              'Low Stock',
                              '$lowStockCount',
                              AppColors.warning,
                              _selectedStatus == 'Low Stock',
                              () {
                                _selectedStatus = 'Low Stock';
                                _applyFilters();
                              },
                            ),
                            const SizedBox(width: 10),
                            _statusSummaryTile(
                              'Out of Stock',
                              '$outOfStockCount',
                              AppColors.danger,
                              _selectedStatus == 'Out of Stock',
                              () {
                                _selectedStatus = 'Out of Stock';
                                _applyFilters();
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Divider(height: 1, color: AppColors.cardBorder),
                        const SizedBox(height: 12),
                        // Filter Controls
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: 260,
                              height: 38,
                              child: TextField(
                                controller: _searchController,
                                onChanged: (v) {
                                  _searchQuery = v;
                                  _applyFilters();
                                },
                                style: const TextStyle(fontSize: 12.5),
                                decoration: InputDecoration(
                                  hintText: 'Search name, SKU, or barcode...',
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
                            ),
                            _dropdownFilter<String>(
                              label: 'Category',
                              value:
                                  _categoryOptions.contains(_selectedCategory)
                                  ? _selectedCategory
                                  : 'All',
                              width: 170,
                              items: _categoryOptions
                                  .map(
                                    (c) => DropdownMenuItem(
                                      value: c,
                                      child: Text(
                                        c,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  _selectedCategory = v;
                                  _applyFilters();
                                }
                              },
                            ),
                            _dropdownFilter<String>(
                              label: 'Brand',
                              value: _brandOptions.contains(_selectedBrand)
                                  ? _selectedBrand
                                  : 'All',
                              width: 145,
                              items: _brandOptions
                                  .map(
                                    (b) => DropdownMenuItem(
                                      value: b,
                                      child: Text(
                                        b,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  _selectedBrand = v;
                                  _applyFilters();
                                }
                              },
                            ),
                            _dropdownFilter<int?>(
                              label: 'Device Brand',
                              value: _selectedCompatBrandId,
                              width: 155,
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text(
                                    'All Device Brands',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                                ..._deviceBrands.map(
                                  (b) => DropdownMenuItem<int?>(
                                    value: b.id,
                                    child: Text(
                                      b.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (v) {
                                _selectedCompatBrandId = v;
                                _selectedCompatModelId = null;
                                _applyFilters();
                              },
                            ),
                            _dropdownFilter<int?>(
                              label: 'Compatible Model',
                              value: _selectedCompatModelId,
                              width: 175,
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text(
                                    'All Models',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                                ..._filteredModelOptions.map(
                                  (m) => DropdownMenuItem<int?>(
                                    value: m.id,
                                    child: Text(
                                      m.fullLabel,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (v) {
                                _selectedCompatModelId = v;
                                _applyFilters();
                              },
                            ),
                            _dropdownFilter<String>(
                              label: 'Status',
                              value: _selectedStatus,
                              width: 135,
                              items:
                                  const [
                                        'All',
                                        'In Stock',
                                        'Low Stock',
                                        'Out of Stock',
                                      ]
                                      .map(
                                        (s) => DropdownMenuItem(
                                          value: s,
                                          child: Text(
                                            s,
                                            style: const TextStyle(
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  _selectedStatus = v;
                                  _applyFilters();
                                }
                              },
                            ),
                            if (_hasActiveFilters)
                              TextButton.icon(
                                onPressed: _resetFilters,
                                icon: const Icon(
                                  Icons.clear_all_rounded,
                                  size: 15,
                                ),
                                label: const Text('Clear'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Table / Grid Body
                  Expanded(
                    child: _filteredProducts.isEmpty
                        ? Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 460),
                              child: ErpEmptyState(
                                icon: Icons.inventory_2_outlined,
                                title: _hasActiveFilters
                                    ? 'No accessories match the current filters'
                                    : 'No accessories in catalog yet',
                                description: _hasActiveFilters
                                    ? 'Clear one or more filters to view all products.'
                                    : 'Add mobile and laptop accessories with structured compatibility, specifications, and pricing.',
                                actionLabel: _hasActiveFilters
                                    ? 'Reset Filters'
                                    : 'Add First Accessory',
                                onAction: _hasActiveFilters
                                    ? _resetFilters
                                    : _openAddProduct,
                              ),
                            ),
                          )
                        : _isGridView
                        ? _buildGridView()
                        : _buildDesktopTableView(),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildDesktopTableView() {
    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double tableWidth = constraints.maxWidth > 1120
              ? constraints.maxWidth
              : 1120;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              child: Column(
                children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    color: AppColors.background,
                    child: const Row(
                      children: [
                        SizedBox(
                          width: 48,
                          child: Text('IMG', style: AppTheme.tableHeaderStyle),
                        ),
                        Expanded(
                          flex: 22,
                          child: Text(
                            'PRODUCT NAME',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 14,
                          child: Text(
                            'SKU / BARCODE',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 11,
                          child: Text(
                            'BRAND',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 13,
                          child: Text(
                            'CATEGORY',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 17,
                          child: Text(
                            'COMPATIBLE DEVICE / MODEL',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 9,
                          child: Text(
                            'STOCK',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 10,
                          child: Text(
                            'PURCHASE',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 10,
                          child: Text(
                            'SELLING',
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
                          width: 104,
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
                      onRefresh: _loadProducts,
                      color: AppColors.primary,
                      child: ListView.separated(
                        itemCount: _filteredProducts.length,
                        separatorBuilder: (_, __) => const Divider(
                          height: 1,
                          color: AppColors.cardBorder,
                        ),
                        itemBuilder: (context, idx) =>
                            _buildTableRow(_filteredProducts[idx]),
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

  Widget _buildTableRow(Product p) {
    final statusColor = _stockColor(p);
    final statusBg = _stockBg(p);
    final compatText = _compatibilitySummary(p);
    final variants = p.id != null
        ? (_variantsMap[p.id!] ?? const <SellableProductVariant>[])
        : const <SellableProductVariant>[];

    return InkWell(
      onTap: () => _showProductDetails(p),
      hoverColor: AppColors.surfaceHover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          children: [
            // Product Image
            SizedBox(
              width: 48,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _buildThumbnail(p, size: 36),
              ),
            ),
            // Product Name
            Expanded(
              flex: 22,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (variants.isNotEmpty)
                      Text(
                        '${variants.length} variant${variants.length == 1 ? '' : 's'}',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.primaryDark,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // SKU / Barcode
            Expanded(
              flex: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.sku?.isNotEmpty == true ? p.sku! : '—',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (p.barcode?.isNotEmpty == true)
                    Text(
                      p.barcode!,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textMuted,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            // Brand
            Expanded(
              flex: 11,
              child: Text(
                p.brand?.isNotEmpty == true ? p.brand! : '—',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            // Category
            Expanded(
              flex: 13,
              child: Text(
                p.category?.isNotEmpty == true ? p.category! : 'Uncategorized',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            // Compatible Device / Model
            Expanded(
              flex: 17,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  compatText,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: compatText == 'Universal'
                        ? FontWeight.w500
                        : FontWeight.w600,
                    color: compatText.contains('Unspecified')
                        ? AppColors.textMuted
                        : AppColors.textPrimary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            // Stock Quantity
            Expanded(
              flex: 9,
              child: Text(
                '${p.currentQuantity} ${p.unit}',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // Purchase Price
            Expanded(
              flex: 10,
              child: Text(
                DashboardFormatters.currency(p.buyingPrice),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // Selling Price
            Expanded(
              flex: 10,
              child: Text(
                DashboardFormatters.currency(p.sellingPrice),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // Stock Status
            Expanded(
              flex: 11,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    p.stockStatus,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            // Actions
            SizedBox(
              width: 104,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.visibility_outlined,
                      size: 17,
                      color: AppColors.textSecondary,
                    ),
                    tooltip: 'View Details',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _showProductDetails(p),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.edit_outlined,
                      size: 17,
                      color: AppColors.primary,
                    ),
                    tooltip: 'Edit Accessory',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _openEditProduct(p),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 17,
                      color: AppColors.danger,
                    ),
                    tooltip: 'Delete Accessory',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _deleteProduct(p),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGridView() {
    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 330,
        mainAxisExtent: 196,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemCount: _filteredProducts.length,
      itemBuilder: (context, idx) {
        final p = _filteredProducts[idx];
        final statusColor = _stockColor(p);
        final statusBg = _stockBg(p);
        return InkWell(
          onTap: () => _showProductDetails(p),
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: AppTheme.cardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _buildThumbnail(p, size: 42),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${p.brand ?? 'Unbranded'} • ${p.category ?? 'Uncategorized'}',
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
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        p.stockStatus,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Fits: ${_compatibilitySummary(p)}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  'SKU: ${p.sku ?? '—'} • Stock: ${p.currentQuantity} ${p.unit}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const Spacer(),
                const Divider(height: 1, color: AppColors.cardBorder),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          DashboardFormatters.currency(p.sellingPrice),
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primaryDark,
                          ),
                        ),
                        Text(
                          'Cost: ${DashboardFormatters.currency(p.buyingPrice)}',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 17,
                        color: AppColors.primary,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _openEditProduct(p),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 17,
                        color: AppColors.danger,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _deleteProduct(p),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildThumbnail(Product product, {double size = 36}) {
    final hasFile =
        product.imagePath != null && File(product.imagePath!).existsSync();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasFile
          ? Image.file(File(product.imagePath!), fit: BoxFit.cover)
          : Center(
              child: Text(
                product.name.isNotEmpty ? product.name[0].toUpperCase() : 'A',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondary,
                ),
              ),
            ),
    );
  }

  Widget _statusSummaryTile(
    String label,
    String count,
    Color color,
    bool active,
    VoidCallback onTap,
  ) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: active
                ? color.withValues(alpha: 0.08)
                : AppColors.background,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: Border.all(color: active ? color : AppColors.cardBorder),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                count,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dropdownFilter<T>({
    required String label,
    required T value,
    required double width,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return SizedBox(
      width: width,
      height: 38,
      child: DropdownButtonFormField<T>(
        key: ValueKey('$label-$value'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(fontSize: 11),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 0,
          ),
        ),
        items: items,
        onChanged: onChanged,
      ),
    );
  }
}
