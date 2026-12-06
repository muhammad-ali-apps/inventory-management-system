import 'dart:io';
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../database/product_repository.dart';
import '../models/compatibility_models.dart';
import '../models/dashboard_models.dart';
import '../models/product_model.dart';
import '../utils/constants.dart';
import '../utils/costing_utils.dart';
import '../utils/inventory_exceptions.dart';
import '../utils/stock_utils.dart';
import '../widgets/app_shell.dart';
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

class _ProductsScreenState extends State<ProductsScreen>
    with AppShellTabRefreshMixin<ProductsScreen> {
  @override
  String get shellTabRoute => '/products';

  @override
  void onShellTabRefreshed() => _loadProducts(showFullLoader: false);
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

  Future<void> _loadProducts({bool showFullLoader = true}) async {
    if (showFullLoader) {
      setState(() => _isLoading = true);
    }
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

        // 1. Search by name, SKU, barcode, accessory brand, or compatible device/model
        bool matchesSearch = q.isEmpty;
        if (!matchesSearch) {
          matchesSearch =
              p.name.toLowerCase().contains(q) ||
              (p.sku?.toLowerCase().contains(q) ?? false) ||
              (p.barcode?.toLowerCase().contains(q) ?? false) ||
              (p.brand?.toLowerCase().contains(q) ?? false) ||
              (p.category?.toLowerCase().contains(q) ?? false) ||
              (p.deviceType == 'universal' && 'universal'.contains(q)) ||
              mappedModels.any(
                (m) =>
                    m.name.toLowerCase().contains(q) ||
                    m.brandName.toLowerCase().contains(q) ||
                    m.fullLabel.toLowerCase().contains(q),
              ) ||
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

        // 6. Stock Status (variant-aware effective stock)
        final effQty = _effectiveStock(p);
        bool matchesStatus = true;
        if (_selectedStatus == 'In Stock') {
          matchesStatus = StockUtils.isHealthyStock(effQty, p.minStockLevel);
        } else if (_selectedStatus == 'Low Stock') {
          matchesStatus = StockUtils.isLowStock(effQty, p.minStockLevel);
        } else if (_selectedStatus == 'Out of Stock') {
          matchesStatus = StockUtils.isOutOfStock(effQty);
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

  int _effectiveStock(Product p) {
    final variants = p.id != null
        ? (_variantsMap[p.id!] ?? const <SellableProductVariant>[])
        : const <SellableProductVariant>[];
    return StockUtils.effectiveStock(p, variants);
  }

  String _stockStatusLabel(Product p) {
    final qty = _effectiveStock(p);
    if (StockUtils.isOutOfStock(qty)) return 'Out of Stock';
    if (StockUtils.isLowStock(qty, p.minStockLevel)) return 'Low Stock';
    if (StockUtils.isOverStock(qty, p.maxStockLevel)) return 'Over Stock';
    return 'In Stock';
  }

  Color _stockColor(Product p) {
    final qty = _effectiveStock(p);
    if (StockUtils.isOutOfStock(qty)) return AppColors.danger;
    if (StockUtils.isLowStock(qty, p.minStockLevel)) return AppColors.warning;
    if (StockUtils.isOverStock(qty, p.maxStockLevel)) return AppColors.info;
    return AppColors.success;
  }

  Color _stockBg(Product p) {
    final qty = _effectiveStock(p);
    if (StockUtils.isOutOfStock(qty)) return AppColors.dangerLight;
    if (StockUtils.isLowStock(qty, p.minStockLevel)) return AppColors.warningLight;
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
      try {
        await _productRepo.deleteProductSafely(product.id!);
        _loadProducts();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Accessory deleted from catalog'),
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
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Unable to delete "${product.name}" because it is referenced by existing records.',
            ),
            backgroundColor: AppColors.danger,
          ),
        );
      }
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
    final stockVal = CostingUtils.calculateProductInventoryCostValue(
      product: product,
      variants: variants,
    );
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
                  '${_effectiveStock(product)} ${product.unit} (${_stockStatusLabel(product)})',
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
                        '• ${v.displaySummary} — Stock: ${v.stockQuantity} • Cost: ${DashboardFormatters.currency(v.effectiveBuyingPrice(product.buyingPrice), showDecimals: true)}${v.sku != null ? ' • SKU: ${v.sku}' : ''}',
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

  void _showCompatibilityDialog(Product product, List<DeviceModel> models) {
    final grouped = <String, List<DeviceModel>>{};
    for (final m in models) {
      grouped.putIfAbsent(m.brandName, () => []).add(m);
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Compatible Devices',
              style: AppTheme.cardTitleStyle,
            ),
            const SizedBox(height: 2),
            Text(
              product.name,
              style: AppTheme.cardSubtitleStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in grouped.entries) ...[
                    Text(
                      entry.key.toUpperCase(),
                      style: AppTheme.tableHeaderStyle,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: entry.value
                          .map(
                            (m) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primaryLight,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: AppColors.accentSoft,
                                ),
                              ),
                              child: Text(
                                m.name,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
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
              _openEditProduct(product);
            },
            icon: const Icon(Icons.edit_outlined, size: 15),
            label: const Text('Edit Compatibility'),
          ),
        ],
      ),
    );
  }

  Widget _buildCatalogHeader(BuildContext context) {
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
                  'Accessories Product Catalog',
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
                  'Manage accessories, stock, pricing and device compatibility.',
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
          OutlinedButton.icon(
            onPressed: () =>
                CategoryManagementDialog.show(context, onChanged: _loadProducts),
            icon: const Icon(Icons.category_outlined, size: 15),
            label: const Text('Categories'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              minimumSize: const Size(0, 36),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _openAddProduct,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('Add Accessory'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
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
    final inStockCount = _products
        .where((p) => StockUtils.isHealthyStock(_effectiveStock(p), p.minStockLevel))
        .length;
    final lowStockCount = _products
        .where((p) => StockUtils.isLowStock(_effectiveStock(p), p.minStockLevel))
        .length;
    final outOfStockCount = _products
        .where((p) => StockUtils.isOutOfStock(_effectiveStock(p)))
        .length;

    return ResponsiveScaffold(
      title: 'Accessories Product Catalog',
      currentRoute: '/products',
      showAppBar: false,
      customHeader: _buildCatalogHeader(context),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // Four Summary Cards (Clickable Status Filters)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = [
                        _statusSummaryTile(
                          label: 'Total Accessories',
                          count: '${_products.length}',
                          icon: Icons.devices_other_outlined,
                          color: AppColors.secondary,
                          iconBg: AppColors.surfaceSubtle,
                          active: _selectedStatus == 'All',
                          onTap: () {
                            _selectedStatus = 'All';
                            _applyFilters();
                          },
                        ),
                        _statusSummaryTile(
                          label: 'In Stock',
                          count: '$inStockCount',
                          icon: Icons.check_circle_outline_rounded,
                          color: AppColors.success,
                          iconBg: AppColors.successLight,
                          active: _selectedStatus == 'In Stock',
                          onTap: () {
                            _selectedStatus = 'In Stock';
                            _applyFilters();
                          },
                        ),
                        _statusSummaryTile(
                          label: 'Low Stock',
                          count: '$lowStockCount',
                          icon: Icons.warning_amber_rounded,
                          color: AppColors.warning,
                          iconBg: AppColors.warningLight,
                          active: _selectedStatus == 'Low Stock',
                          onTap: () {
                            _selectedStatus = 'Low Stock';
                            _applyFilters();
                          },
                        ),
                        _statusSummaryTile(
                          label: 'Out of Stock',
                          count: '$outOfStockCount',
                          icon: Icons.error_outline_rounded,
                          color: AppColors.danger,
                          iconBg: AppColors.dangerLight,
                          active: _selectedStatus == 'Out of Stock',
                          onTap: () {
                            _selectedStatus = 'Out of Stock';
                            _applyFilters();
                          },
                        ),
                      ];

                      if (constraints.maxWidth >= 680) {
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

                  // Search & Structured Multi-Filter Bar
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: AppTheme.cardDecoration(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Row 1: Wide Search + Count + Clear Filters + Table/Grid Alternative
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 38,
                                child: TextField(
                                  controller: _searchController,
                                  onChanged: (v) {
                                    _searchQuery = v;
                                    _applyFilters();
                                  },
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: InputDecoration(
                                    hintText:
                                        'Search by product name, SKU, barcode, accessory brand, or compatible model...',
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
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              '${_filteredProducts.length} of ${_products.length}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            if (_hasActiveFilters) ...[
                              const SizedBox(width: 8),
                              TextButton.icon(
                                onPressed: _resetFilters,
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  minimumSize: const Size(0, 32),
                                ),
                                icon: const Icon(
                                  Icons.clear_all_rounded,
                                  size: 15,
                                ),
                                label: const Text('Clear Filters'),
                              ),
                            ],
                            const SizedBox(width: 10),
                            _buildViewModeToggle(),
                          ],
                        ),

                        const SizedBox(height: 10),

                        // Row 2: 5 Filters Efficiently Distributed Across Desktop Width
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final categoryDropdown = _dropdownFilter<String>(
                              label: 'Category',
                              value:
                                  _categoryOptions.contains(_selectedCategory)
                                  ? _selectedCategory
                                  : 'All',
                              options: _categoryOptions
                                  .map(
                                    (c) => _FilterOption<String>(
                                      value: c,
                                      label: c == 'All' ? 'All Categories' : c,
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  _selectedCategory = v;
                                  _applyFilters();
                                }
                              },
                            );

                            final accessoryBrandDropdown =
                                _dropdownFilter<String>(
                                  label: 'Accessory Brand',
                                  value: _brandOptions.contains(_selectedBrand)
                                      ? _selectedBrand
                                      : 'All',
                                  options: _brandOptions
                                      .map(
                                        (b) => _FilterOption<String>(
                                          value: b,
                                          label: b == 'All'
                                              ? 'All Accessory Brands'
                                              : b,
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      _selectedBrand = v;
                                      _applyFilters();
                                    }
                                  },
                                );

                            final deviceBrandDropdown = _dropdownFilter<int?>(
                              label: 'Device Brand',
                              value: _selectedCompatBrandId,
                              options: [
                                const _FilterOption<int?>(
                                  value: null,
                                  label: 'All Device Brands',
                                ),
                                ..._deviceBrands.map(
                                  (b) => _FilterOption<int?>(
                                    value: b.id,
                                    label: b.name,
                                  ),
                                ),
                              ],
                              onChanged: (v) {
                                _selectedCompatBrandId = v;
                                _selectedCompatModelId = null;
                                _applyFilters();
                              },
                            );

                            final compatModelDropdown = _dropdownFilter<int?>(
                              label: 'Compatible Model',
                              value: _selectedCompatModelId,
                              options: [
                                const _FilterOption<int?>(
                                  value: null,
                                  label: 'All Models',
                                ),
                                ..._filteredModelOptions.map(
                                  (m) => _FilterOption<int?>(
                                    value: m.id,
                                    label: m.fullLabel,
                                  ),
                                ),
                              ],
                              onChanged: (v) {
                                _selectedCompatModelId = v;
                                _applyFilters();
                              },
                            );

                            final statusDropdown = _dropdownFilter<String>(
                              label: 'Status',
                              value: _selectedStatus,
                              options:
                                  const [
                                        'All',
                                        'In Stock',
                                        'Low Stock',
                                        'Out of Stock',
                                      ]
                                      .map(
                                        (s) => _FilterOption<String>(
                                          value: s,
                                          label: s == 'All'
                                              ? 'All Statuses'
                                              : s,
                                        ),
                                      )
                                      .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  _selectedStatus = v;
                                  _applyFilters();
                                }
                              },
                            );

                            if (constraints.maxWidth >= 820) {
                              return Row(
                                children: [
                                  Expanded(flex: 20, child: categoryDropdown),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    flex: 20,
                                    child: accessoryBrandDropdown,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    flex: 19,
                                    child: deviceBrandDropdown,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    flex: 24,
                                    child: compatModelDropdown,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(flex: 17, child: statusDropdown),
                                ],
                              );
                            }

                            return Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                SizedBox(width: 185, child: categoryDropdown),
                                SizedBox(
                                  width: 185,
                                  child: accessoryBrandDropdown,
                                ),
                                SizedBox(
                                  width: 175,
                                  child: deviceBrandDropdown,
                                ),
                                SizedBox(
                                  width: 200,
                                  child: compatModelDropdown,
                                ),
                                SizedBox(width: 155, child: statusDropdown),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Table (Default) / Grid (Optional Alternative) Body
                  Expanded(
                    child: _filteredProducts.isEmpty
                        ? Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 460),
                              child: ErpEmptyState(
                                icon: Icons.inventory_2_outlined,
                                title: _hasActiveFilters
                                    ? 'No accessories match your filters'
                                    : 'Your accessory catalog is empty',
                                description: _hasActiveFilters
                                    ? 'Adjust your search, accessory brand, device brand, or compatible model filter to see more items.'
                                    : 'Add your first mobile or laptop accessory to start managing stock, prices and device compatibility.',
                                actionLabel: _hasActiveFilters
                                    ? 'Clear Filters'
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

  Widget _buildViewModeToggle() {
    return Container(
      height: 36,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _viewToggleButton(
            icon: Icons.table_rows_outlined,
            tooltip: 'Table View',
            active: !_isGridView,
            onTap: () => setState(() => _isGridView = false),
          ),
          _viewToggleButton(
            icon: Icons.grid_view_outlined,
            tooltip: 'Grid View',
            active: _isGridView,
            onTap: () => setState(() => _isGridView = true),
          ),
        ],
      ),
    );
  }

  Widget _viewToggleButton({
    required IconData icon,
    required String tooltip,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: active ? AppColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
            border: active
                ? Border.all(color: AppColors.cardBorder, width: 0.8)
                : null,
          ),
          child: Icon(
            icon,
            size: 16,
            color: active ? AppColors.primary : AppColors.textMuted,
          ),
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
          final double tableWidth = constraints.maxWidth > 1180
              ? constraints.maxWidth
              : 1180;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              child: Column(
                children: [
                  // Header (10 Recommended ERP Columns)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    color: AppColors.background,
                    child: const Row(
                      children: [
                        Expanded(
                          flex: 24,
                          child: Text(
                            'PRODUCT',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 12,
                          child: Text(
                            'ACCESSORY BRAND',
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
                          flex: 20,
                          child: Text(
                            'COMPATIBLE DEVICES',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 13,
                          child: Text(
                            'SKU / BARCODE',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 10,
                          child: Text(
                            'COST PRICE',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 10,
                          child: Text(
                            'SELLING PRICE',
                            textAlign: TextAlign.right,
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
                            'STATUS',
                            textAlign: TextAlign.center,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        SizedBox(
                          width: 100,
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

  Widget _buildCompatibilityCell(Product p) {
    final models = p.id != null
        ? (_compatibilityMap[p.id!] ?? const <DeviceModel>[])
        : const <DeviceModel>[];

    if (models.isNotEmpty) {
      final visible = models.take(2).toList();
      final remaining = models.length - visible.length;
      return Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...visible.map(
            (m) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Text(
                m.fullLabel,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          if (remaining > 0)
            InkWell(
              onTap: () => _showCompatibilityDialog(p, models),
              borderRadius: BorderRadius.circular(4),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: AppColors.accentSoft),
                ),
                child: Text(
                  '+$remaining more',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    if (p.deviceType == 'universal') {
      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: AppColors.accentSoft),
          ),
          child: const Text(
            'Universal',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDark,
            ),
          ),
        ),
      );
    }

    return const Text(
      'Not specified',
      style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
    );
  }

  Widget _buildTableRow(Product p) {
    final statusColor = _stockColor(p);
    final statusBg = _stockBg(p);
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
            // 1. Product (Thumbnail + Name + Variants)
            Expanded(
              flex: 24,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Row(
                  children: [
                    _buildThumbnail(p, size: 36),
                    const SizedBox(width: 10),
                    Expanded(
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
                  ],
                ),
              ),
            ),
            // 2. Accessory Brand
            Expanded(
              flex: 12,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  p.brand?.isNotEmpty == true ? p.brand! : '—',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: p.brand?.isNotEmpty == true
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: p.brand?.isNotEmpty == true
                        ? AppColors.textPrimary
                        : AppColors.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            // 3. Category
            Expanded(
              flex: 13,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  p.category?.isNotEmpty == true ? p.category! : 'Uncategorized',
                  style: TextStyle(
                    fontSize: 12,
                    color: p.category?.isNotEmpty == true
                        ? AppColors.textSecondary
                        : AppColors.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            // 4. Compatible Devices (Compact Chips + Full Details Modal)
            Expanded(
              flex: 20,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: _buildCompatibilityCell(p),
              ),
            ),
            // 5. SKU / Barcode
            Expanded(
              flex: 13,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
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
            ),
            // 6. Cost Price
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
            // 7. Selling Price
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
            // 8. Stock Quantity
            Expanded(
              flex: 9,
              child: Text(
                '${_effectiveStock(p)} ${p.unit}',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            // 9. Stock Status
            Expanded(
              flex: 10,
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
                    _stockStatusLabel(p),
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
            // 10. Actions
            SizedBox(
              width: 100,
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

  Widget _statusSummaryTile({
    required String label,
    required String count,
    required IconData icon,
    required Color color,
    required Color iconBg,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        hoverColor: AppColors.surfaceHover,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: AppTheme.cardDecoration(
            borderColor: active ? color : null,
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                ),
                child: Icon(icon, size: 17, color: color),
              ),
              const SizedBox(width: 10),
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
                    const SizedBox(height: 1),
                    Text(
                      count,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: color,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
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
    required List<_FilterOption<T>> options,
    required ValueChanged<T?> onChanged,
  }) {
    return _DesktopFilterDropdown<T>(
      label: label,
      value: value,
      options: options,
      onChanged: onChanged,
    );
  }
}

class _FilterOption<T> {
  final T value;
  final String label;

  const _FilterOption({required this.value, required this.label});
}

/// Compact desktop select dropdown that always opens cleanly below its trigger
/// box with tight item spacing instead of Material's default centered overlay.
class _DesktopFilterDropdown<T> extends StatefulWidget {
  final String label;
  final T value;
  final List<_FilterOption<T>> options;
  final ValueChanged<T?> onChanged;

  const _DesktopFilterDropdown({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  State<_DesktopFilterDropdown<T>> createState() =>
      _DesktopFilterDropdownState<T>();
}

class _DesktopFilterDropdownState<T> extends State<_DesktopFilterDropdown<T>> {
  final OverlayPortalController _overlayController = OverlayPortalController();
  final LayerLink _layerLink = LayerLink();
  final Object _tapRegionGroupId = Object();

  bool _isOpen = false;
  bool _isHovered = false;
  bool _openUpward = false;
  double _menuWidth = 180.0;

  String get _selectedLabel {
    for (final opt in widget.options) {
      if (opt.value == widget.value) return opt.label;
    }
    return widget.options.isNotEmpty ? widget.options.first.label : '';
  }

  void _openMenu() {
    final renderObj = context.findRenderObject();
    if (renderObj is RenderBox && renderObj.hasSize) {
      final topLeft = renderObj.localToGlobal(Offset.zero);
      final size = renderObj.size;
      final screenHeight = MediaQuery.of(context).size.height;
      final spaceBelow = screenHeight - (topLeft.dy + size.height);
      _openUpward = spaceBelow < 220 && topLeft.dy > spaceBelow;
      _menuWidth = size.width < 176 ? 176.0 : size.width;
    }
    _overlayController.show();
    setState(() => _isOpen = true);
  }

  void _closeMenu() {
    if (!_isOpen && !_overlayController.isShowing) return;
    if (_overlayController.isShowing) {
      _overlayController.hide();
    }
    if (mounted && _isOpen) {
      setState(() => _isOpen = false);
    }
  }

  void _toggleMenu() {
    if (_isOpen || _overlayController.isShowing) {
      _closeMenu();
    } else {
      _openMenu();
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
            shadowColor: AppColors.secondary.withValues(alpha: 0.14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: AppColors.cardBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.options.map((opt) {
                    final bool isSelected = opt.value == widget.value;
                    return InkWell(
                      onTap: () {
                        _closeMenu();
                        widget.onChanged(opt.value);
                      },
                      borderRadius: BorderRadius.circular(6),
                      hoverColor: AppColors.surfaceHover,
                      child: Container(
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.primaryLight
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                opt.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: isSelected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: isSelected
                                      ? AppColors.primary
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _isOpen
                            ? AppColors.accent
                            : (_isHovered
                                  ? AppColors.borderStrong
                                  : AppColors.cardBorder),
                        width: _isOpen ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _selectedLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        AnimatedRotation(
                          turns: _isOpen ? 0.5 : 0.0,
                          duration: const Duration(milliseconds: 150),
                          child: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: _isOpen
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 8,
                    top: -7,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      color: AppColors.surface,
                      child: Text(
                        widget.label,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: _isOpen
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
