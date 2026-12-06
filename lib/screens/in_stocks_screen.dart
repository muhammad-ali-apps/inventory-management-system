import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../database/product_repository.dart';
import '../models/compatibility_models.dart';
import '../models/dashboard_models.dart';
import '../models/product_model.dart';
import '../utils/constants.dart';
import '../utils/costing_utils.dart';
import '../utils/stock_utils.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/erp_empty_state.dart';
import '../widgets/product_form_dialog.dart';
import '../widgets/responsive_scaffold.dart';

class InStocksScreen extends StatefulWidget {
  const InStocksScreen({super.key});

  @override
  State<InStocksScreen> createState() => _InStocksScreenState();
}

class _InStocksScreenState extends State<InStocksScreen>
    with AppShellTabRefreshMixin<InStocksScreen> {
  @override
  String get shellTabRoute => '/in_stocks';

  @override
  void onShellTabRefreshed() => _loadInStockProducts(showFullLoader: false);
  final ProductRepository _productRepo = ProductRepository();
  final CompatibilityRepository _compatRepo = CompatibilityRepository();
  final TextEditingController _searchController = TextEditingController();

  List<Product> _allProducts = [];
  List<Product> _inStockProducts = [];
  Map<int, List<SellableProductVariant>> _variantsMap = {};
  bool _isLoading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadInStockProducts(showFullLoader: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInStockProducts({bool showFullLoader = false}) async {
    if (showFullLoader) {
      setState(() => _isLoading = true);
    }

    try {
      final results = await Future.wait<dynamic>([
        _productRepo.getAllProducts(),
        _compatRepo.getVariantsMapForAllProducts(),
      ]);
      if (!mounted) return;
      final allProducts = results[0] as List<Product>;
      final variantsMap = results[1] as Map<int, List<SellableProductVariant>>;

      int effStock(Product product) => StockUtils.effectiveStock(
        product,
        product.id != null
            ? (variantsMap[product.id!] ?? const <SellableProductVariant>[])
            : const <SellableProductVariant>[],
      );

      final inStock =
          allProducts.where((product) => StockUtils.isInStock(effStock(product))).toList()
            ..sort((a, b) => effStock(b).compareTo(effStock(a)));

      setState(() {
        _allProducts = allProducts;
        _inStockProducts = inStock;
        _variantsMap = variantsMap;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading in-stock products: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  List<Product> _getFilteredProducts(List<Product> products) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return products;
    return products.where((product) {
      return product.name.toLowerCase().contains(q) ||
          (product.sku?.toLowerCase() ?? '').contains(q) ||
          (product.barcode?.toLowerCase() ?? '').contains(q) ||
          (product.category?.toLowerCase() ?? '').contains(q);
    }).toList();
  }

  void _openAddProduct() {
    ProductFormDialog.show(
      context,
      onSaved: () {
        if (mounted) _loadInStockProducts();
      },
    );
  }

  void _openPosSale() {
    Navigator.pushNamed(context, '/add_sale').then((_) {
      if (mounted) _loadInStockProducts();
    });
  }

  // ---------------------------------------------------------------------------
  // Section 1: Header
  // ---------------------------------------------------------------------------

  Widget _buildPageHeader(BuildContext context) {
    final bool isWide = MediaQuery.of(context).size.width >= 900;

    return Container(
      height: 64,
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
              icon: const Icon(Icons.menu_rounded, color: AppColors.secondary),
              tooltip: 'Open Navigation',
              onPressed: () => Scaffold.maybeOf(context)?.openDrawer(),
            ),
            const SizedBox(width: 4),
          ],
          const Icon(
            Icons.inventory_2_outlined,
            size: 19,
            color: AppColors.secondary,
          ),
          const SizedBox(width: 9),
          const Expanded(
            child: Text(
              'Inventory Overview',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
                letterSpacing: -0.2,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 2: Four Compact Summary Cards
  // ---------------------------------------------------------------------------

  Widget _buildSummaryCards({
    required int inStockProductsCount,
    required int availableUnits,
    required int lowStockCount,
    required double stockValue,
  }) {
    final cards = [
      _buildSummaryCard(
        label: 'In-Stock Products',
        value: '$inStockProductsCount',
        icon: Icons.fact_check_outlined,
        iconColor: AppColors.primary,
        iconBg: AppColors.primaryLight,
        valueColor: AppColors.secondary,
      ),
      _buildSummaryCard(
        label: 'Available Units',
        value: '$availableUnits',
        icon: Icons.inventory_2_outlined,
        iconColor: AppColors.info,
        iconBg: AppColors.infoLight,
        valueColor: AppColors.secondary,
      ),
      _buildSummaryCard(
        label: 'Low Stock',
        value: '$lowStockCount',
        icon: Icons.warning_amber_rounded,
        iconColor: AppColors.warning,
        iconBg: AppColors.warningLight,
        valueColor: lowStockCount > 0 ? AppColors.warning : AppColors.secondary,
      ),
      _buildSummaryCard(
        label: 'Stock Value',
        value: DashboardFormatters.currency(stockValue),
        icon: Icons.account_balance_wallet_outlined,
        iconColor: AppColors.primary,
        iconBg: AppColors.primaryLight,
        valueColor: AppColors.secondary,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 820) {
          return Row(
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                Expanded(child: cards[i]),
                if (i < cards.length - 1) const SizedBox(width: 12),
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
    );
  }

  Widget _buildSummaryCard({
    required String label,
    required String value,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required Color valueColor,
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
            child: Icon(icon, color: iconColor, size: 18),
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
                    color: valueColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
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
  // Section 3: Search Bar
  // ---------------------------------------------------------------------------

  Widget _buildSearchBar(int visibleCount) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: AppTheme.cardDecoration(),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 38,
              child: TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _searchQuery = val),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText:
                      'Search by product name, SKU, barcode or category...',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 16),
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
            ),
          ),
          if (_inStockProducts.isNotEmpty) ...[
            const SizedBox(width: 12),
            Text(
              'Showing $visibleCount of ${_inStockProducts.length}',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 4: Empty States
  // ---------------------------------------------------------------------------

  Widget _buildNoInventoryEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(
              color: AppColors.surfaceSubtle,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.inventory_2_outlined,
              size: 26,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'No Inventory Available',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: const Text(
              'There are no products with available stock. Add a product or record a stock purchase to get started.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _openAddProduct,
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Add Product'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              minimumSize: const Size(0, 38),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoSearchMatchesState() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: ErpEmptyState(
          icon: Icons.search_off_rounded,
          title: 'No matching products found',
          description:
              'Try searching by another product name, SKU, barcode or category.',
          actionLabel: 'Clear Search',
          onAction: () {
            _searchController.clear();
            setState(() => _searchQuery = '');
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Active Inventory Desktop Table
  // ---------------------------------------------------------------------------

  Widget _buildInventoryTable(List<Product> products) {
    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tableWidth = constraints.maxWidth < 960
              ? 960.0
              : constraints.maxWidth;

          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              height: constraints.maxHeight,
              child: Column(
                children: [
                  // Table Header
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: const BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      border: Border(
                        bottom: BorderSide(
                          color: AppColors.cardBorder,
                          width: 1,
                        ),
                      ),
                    ),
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
                          flex: 15,
                          child: Text(
                            'SKU / BARCODE',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 14,
                          child: Text(
                            'CATEGORY',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 12,
                          child: Text(
                            'AVAILABLE',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 14,
                          child: Text(
                            'SELL / COST PRICE',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 13,
                          child: Text(
                            'STOCK VALUE',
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
                          width: 108,
                          child: Text(
                            'ACTION',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Table Rows
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () =>
                          _loadInStockProducts(showFullLoader: false),
                      color: AppColors.primary,
                      child: ListView.separated(
                        padding: const EdgeInsets.only(bottom: 72),
                        itemCount: products.length,
                        separatorBuilder: (_, __) => const Divider(
                          height: 1,
                          color: AppColors.cardBorder,
                        ),
                        itemBuilder: (context, idx) =>
                            _buildInventoryRow(products[idx]),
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

  int _effectiveStock(Product product) {
    final productVariants = product.id != null
        ? (_variantsMap[product.id!] ?? const <SellableProductVariant>[])
        : const <SellableProductVariant>[];
    return StockUtils.effectiveStock(product, productVariants);
  }

  Widget _buildInventoryRow(Product product) {
    final effQty = _effectiveStock(product);
    final isLowStock = StockUtils.isLowStock(effQty, product.minStockLevel);
    final isOverStock = StockUtils.isOverStock(effQty, product.maxStockLevel);

    final String statusLabel;
    final Color statusFg;
    final Color statusBg;
    if (isLowStock) {
      statusLabel = 'Low Stock';
      statusFg = AppColors.warning;
      statusBg = AppColors.warningLight;
    } else if (isOverStock) {
      statusLabel = 'Over Stock';
      statusFg = AppColors.info;
      statusBg = AppColors.infoLight;
    } else {
      statusLabel = 'In Stock';
      statusFg = AppColors.success;
      statusBg = AppColors.successLight;
    }

    final productVariants = product.id != null
        ? (_variantsMap[product.id!] ?? const <SellableProductVariant>[])
        : const <SellableProductVariant>[];
    final totalVal = CostingUtils.calculateProductInventoryCostValue(
      product: product,
      variants: productVariants,
    );
    final skuPart = (product.sku != null && product.sku!.trim().isNotEmpty)
        ? product.sku!.trim()
        : null;
    final barcodePart =
        (product.barcode != null && product.barcode!.trim().isNotEmpty)
        ? product.barcode!.trim()
        : null;
    final primaryId = skuPart ?? barcodePart ?? '—';
    final secondaryId = (skuPart != null && barcodePart != null)
        ? barcodePart
        : null;
    final categoryText =
        (product.category != null && product.category!.trim().isNotEmpty)
        ? product.category!.trim()
        : '—';

    return Material(
      color: AppColors.surface,
      child: InkWell(
        hoverColor: AppColors.surfaceSubtle,
        onTap: _openPosSale,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              // Product
              Expanded(
                flex: 24,
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        product.name,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (product.brand != null &&
                          product.brand!.trim().isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          product.brand!.trim(),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // SKU / Barcode
              Expanded(
                flex: 15,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        primaryId,
                        style: TextStyle(
                          fontSize: 12,
                          color: primaryId == '—'
                              ? AppColors.textMuted
                              : AppColors.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (secondaryId != null)
                        Text(
                          secondaryId,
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

              // Category
              Expanded(
                flex: 14,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    categoryText,
                    style: TextStyle(
                      fontSize: 12,
                      color: categoryText == '—'
                          ? AppColors.textMuted
                          : AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),

              // Available Stock
              Expanded(
                flex: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$effQty ${product.unit}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: isLowStock
                            ? AppColors.warning
                            : AppColors.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Min ${product.minStockLevel}',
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

              // Sell / Cost Price
              Expanded(
                flex: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      DashboardFormatters.currency(product.sellingPrice),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Cost ${DashboardFormatters.currency(product.buyingPrice)}',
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

              // Stock Value (Purchase Cost)
              Expanded(
                flex: 13,
                child: Text(
                  DashboardFormatters.currency(totalVal),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),

              // Status
              Expanded(
                flex: 12,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: statusFg,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),

              // Action (Existing Sell / POS navigation)
              SizedBox(
                width: 108,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ElevatedButton(
                    onPressed: _openPosSale,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Sell (POS)'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredProducts = _getFilteredProducts(_inStockProducts);
    final availableUnits = _inStockProducts.fold<int>(
      0,
      (sum, item) => sum + _effectiveStock(item),
    );
    final lowStockCount = _allProducts.where((item) {
      final qty = _effectiveStock(item);
      return StockUtils.isOutOfStock(qty) ||
          StockUtils.isLowStock(qty, item.minStockLevel);
    }).length;
    final stockValue = _inStockProducts.fold<double>(
      0.0,
      (sum, item) =>
          sum +
          CostingUtils.calculateProductInventoryCostValue(
            product: item,
            variants: item.id != null
                ? (_variantsMap[item.id!] ?? const <SellableProductVariant>[])
                : const <SellableProductVariant>[],
          ),
    );

    return ResponsiveScaffold(
      title: 'Inventory Overview',
      currentRoute: '/in_stocks',
      showAppBar: false,
      customHeader: _buildPageHeader(context),
      floatingActionButton: _inStockProducts.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _openAddProduct,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text(
                'Add Product',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
            ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _buildSummaryCards(
                    inStockProductsCount: _inStockProducts.length,
                    availableUnits: availableUnits,
                    lowStockCount: lowStockCount,
                    stockValue: stockValue,
                  ),
                  const SizedBox(height: 12),
                  _buildSearchBar(filteredProducts.length),
                  const SizedBox(height: 12),
                  Expanded(
                    child: _inStockProducts.isEmpty
                        ? SingleChildScrollView(
                            child: _buildNoInventoryEmptyState(),
                          )
                        : filteredProducts.isEmpty
                        ? _buildNoSearchMatchesState()
                        : _buildInventoryTable(filteredProducts),
                  ),
                ],
              ),
            ),
    );
  }
}
