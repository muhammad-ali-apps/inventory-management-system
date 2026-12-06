import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../database/product_repository.dart';
import '../models/compatibility_models.dart';
import '../models/product_model.dart';
import '../utils/constants.dart';
import '../utils/stock_utils.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/erp_empty_state.dart';
import '../widgets/product_form_dialog.dart';
import '../widgets/responsive_scaffold.dart';

class LowStocksScreen extends StatefulWidget {
  const LowStocksScreen({super.key});

  @override
  State<LowStocksScreen> createState() => _LowStocksScreenState();
}

class _LowStocksScreenState extends State<LowStocksScreen>
    with AppShellTabRefreshMixin<LowStocksScreen> {
  @override
  String get shellTabRoute => '/low_stocks';

  @override
  void onShellTabRefreshed() => _loadLowStockProducts(showFullLoader: false);
  final ProductRepository _productRepo = ProductRepository();
  final CompatibilityRepository _compatRepo = CompatibilityRepository();

  List<Product> _outOfStockProducts = [];
  List<Product> _lowStockProducts = [];
  Map<int, List<SellableProductVariant>> _variantsMap = {};
  String _selectedFilter = 'all'; // all, out_of_stock, low_stock
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadLowStockProducts(showFullLoader: true);
  }

  Future<void> _loadLowStockProducts({bool showFullLoader = false}) async {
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

      final outOfStock =
          allProducts
              .where((product) => StockUtils.isOutOfStock(effStock(product)))
              .toList()
            ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            );

      final lowStock =
          allProducts
              .where(
                (product) =>
                    StockUtils.isLowStock(effStock(product), product.minStockLevel),
              )
              .toList()
            ..sort((a, b) {
              final cmp = effStock(a).compareTo(effStock(b));
              if (cmp != 0) return cmp;
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });

      setState(() {
        _outOfStockProducts = outOfStock;
        _lowStockProducts = lowStock;
        _variantsMap = variantsMap;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading stock alerts: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  List<Product> get _visibleAlerts {
    switch (_selectedFilter) {
      case 'out_of_stock':
        return _outOfStockProducts;
      case 'low_stock':
        return _lowStockProducts;
      case 'all':
      default:
        return [..._outOfStockProducts, ..._lowStockProducts];
    }
  }

  void _setFilter(String filter) {
    if (_selectedFilter == filter) return;
    setState(() => _selectedFilter = filter);
  }

  void _openRestockWorkflow() {
    Navigator.pushNamed(context, '/purchases').then((_) {
      if (mounted) _loadLowStockProducts();
    });
  }

  void _openViewProduct(Product product) {
    ProductFormDialog.show(
      context,
      product: product,
      onSaved: () {
        if (mounted) _loadLowStockProducts();
      },
    );
  }

  void _openProductCatalog() {
    Navigator.pushNamed(context, '/products').then((_) {
      if (mounted) _loadLowStockProducts();
    });
  }

  // ---------------------------------------------------------------------------
  // Section 1: Page Header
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
              icon: const Icon(Icons.menu_rounded, color: AppColors.secondary),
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
                  'Stock Alerts',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                    letterSpacing: -0.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1),
                Text(
                  'Monitor out-of-stock and low-stock products requiring restocking.',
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

  // ---------------------------------------------------------------------------
  // Section 2: Three Compact Stock Summary Cards
  // ---------------------------------------------------------------------------

  Widget _buildSummaryCards(int totalAlerts) {
    final outCount = _outOfStockProducts.length;
    final lowCount = _lowStockProducts.length;

    final cards = [
      _buildSummaryCard(
        label: 'Out of Stock',
        value: '$outCount',
        subtitle: outCount == 0
            ? 'No zero-stock products'
            : 'Immediate restock required',
        icon: Icons.error_outline_rounded,
        iconColor: AppColors.danger,
        iconBg: AppColors.dangerLight,
        valueColor: outCount > 0 ? AppColors.danger : AppColors.secondary,
        isSelected: _selectedFilter == 'out_of_stock',
        onTap: () => _setFilter(
          _selectedFilter == 'out_of_stock' ? 'all' : 'out_of_stock',
        ),
      ),
      _buildSummaryCard(
        label: 'Low Stock',
        value: '$lowCount',
        subtitle: lowCount == 0
            ? 'No low-stock warnings'
            : 'Below minimum stock level',
        icon: Icons.warning_amber_rounded,
        iconColor: AppColors.warning,
        iconBg: AppColors.warningLight,
        valueColor: lowCount > 0 ? AppColors.warning : AppColors.secondary,
        isSelected: _selectedFilter == 'low_stock',
        onTap: () =>
            _setFilter(_selectedFilter == 'low_stock' ? 'all' : 'low_stock'),
      ),
      _buildSummaryCard(
        label: 'Total Alerts',
        value: '$totalAlerts',
        subtitle: totalAlerts == 0
            ? 'Inventory levels healthy'
            : 'Products requiring attention',
        icon: Icons.notifications_none_rounded,
        iconColor: AppColors.primary,
        iconBg: AppColors.primaryLight,
        valueColor: AppColors.secondary,
        isSelected: _selectedFilter == 'all',
        onTap: () => _setFilter('all'),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 660) {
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
            cards[2],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 10),
                Expanded(child: cards[1]),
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
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required Color valueColor,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: AppTheme.cardDecoration().copyWith(
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.cardBorder,
              width: isSelected ? 1.4 : 1,
            ),
          ),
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
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 3: Filter Control
  // ---------------------------------------------------------------------------

  Widget _buildFilterToolbar(int totalAlerts) {
    final visibleCount = _visibleAlerts.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: AppTheme.cardDecoration(),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildFilterButton('all', 'All Alerts', totalAlerts),
              _buildFilterButton(
                'out_of_stock',
                'Out of Stock',
                _outOfStockProducts.length,
              ),
              _buildFilterButton(
                'low_stock',
                'Low Stock',
                _lowStockProducts.length,
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Showing $visibleCount of $totalAlerts alert${totalAlerts == 1 ? '' : 's'}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (_selectedFilter != 'all') ...[
                const SizedBox(width: 6),
                TextButton(
                  onPressed: () => _setFilter('all'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 28),
                  ),
                  child: const Text('Clear', style: TextStyle(fontSize: 12)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterButton(String key, String label, int count) {
    final active = _selectedFilter == key;
    return InkWell(
      onTap: () => _setFilter(key),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : AppColors.background,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: active ? AppColors.secondary : AppColors.cardBorder,
          ),
        ),
        child: Text(
          '$label ($count)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? Colors.white : AppColors.textSecondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 4: Alerts Desktop Table
  // ---------------------------------------------------------------------------

  Widget _buildAlertsTable(List<Product> alerts) {
    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tableWidth = constraints.maxWidth < 940
              ? 940.0
              : constraints.maxWidth;

          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              height: constraints.maxHeight,
              child: Column(
                children: [
                  // Header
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
                            'PRODUCT NAME',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 16,
                          child: Text(
                            'SKU / BARCODE',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 15,
                          child: Text(
                            'CATEGORY',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 12,
                          child: Text(
                            'CURRENT STOCK',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 12,
                          child: Text(
                            'MINIMUM STOCK',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 13,
                          child: Text(
                            'STATUS',
                            textAlign: TextAlign.center,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        SizedBox(
                          width: 168,
                          child: Text(
                            'ACTION',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Rows
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.only(bottom: 72),
                      itemCount: alerts.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, color: AppColors.cardBorder),
                      itemBuilder: (context, idx) =>
                          _buildAlertRow(alerts[idx]),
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
    final variants = product.id != null
        ? (_variantsMap[product.id!] ?? const <SellableProductVariant>[])
        : const <SellableProductVariant>[];
    return StockUtils.effectiveStock(product, variants);
  }

  Widget _buildAlertRow(Product product) {
    final effQty = _effectiveStock(product);
    final isOutOfStock = StockUtils.isOutOfStock(effQty);
    final statusColor = isOutOfStock ? AppColors.danger : AppColors.warning;
    final statusBg = isOutOfStock
        ? AppColors.dangerLight
        : AppColors.warningLight;
    final statusLabel = isOutOfStock ? 'Out of Stock' : 'Low Stock';
    final needed = product.minStockLevel - effQty;

    final skuPart = (product.sku != null && product.sku!.trim().isNotEmpty)
        ? product.sku!.trim()
        : null;
    final barcodePart =
        (product.barcode != null && product.barcode!.trim().isNotEmpty)
        ? product.barcode!.trim()
        : null;
    final identifierText = skuPart ?? barcodePart ?? '—';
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
        onTap: () => _openViewProduct(product),
        hoverColor: AppColors.surfaceSubtle,
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: statusColor, width: 3)),
          ),
          padding: const EdgeInsets.fromLTRB(13, 10, 16, 10),
          child: Row(
            children: [
              // Product Name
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
                flex: 16,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        identifierText,
                        style: TextStyle(
                          fontSize: 12,
                          color: identifierText == '—'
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
                flex: 15,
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

              // Current Stock
              Expanded(
                flex: 12,
                child: Text(
                  '$effQty ${product.unit}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),

              // Minimum Stock
              Expanded(
                flex: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${product.minStockLevel} ${product.unit}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (needed > 0)
                      Text(
                        'Need +$needed',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: statusColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),

              // Status Badge
              Expanded(
                flex: 13,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),

              // Actions (Restock + View Product)
              SizedBox(
                width: 168,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _openRestockWorkflow,
                      icon: const Icon(Icons.add_box_outlined, size: 15),
                      label: const Text('Restock'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        side: BorderSide(
                          color: AppColors.primary.withValues(alpha: 0.45),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 32),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSm,
                          ),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(
                        Icons.visibility_outlined,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                      tooltip: 'View Product',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => _openViewProduct(product),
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

  // ---------------------------------------------------------------------------
  // Section 5: Healthy Empty State & Filtered Empty State
  // ---------------------------------------------------------------------------

  Widget _buildHealthyEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(
              color: AppColors.successLight,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_circle_outline_rounded,
              size: 28,
              color: AppColors.success,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'All Stock Levels Are Healthy',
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
              'No products currently require restocking. Your inventory is above the minimum stock levels.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _openProductCatalog,
            icon: const Icon(Icons.inventory_2_outlined, size: 16),
            label: const Text('View Product Catalog'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.secondary,
              side: const BorderSide(color: AppColors.cardBorder),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              minimumSize: const Size(0, 36),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilteredEmptyState() {
    final isOutFilter = _selectedFilter == 'out_of_stock';
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: ErpEmptyState(
          icon: Icons.check_circle_outline_rounded,
          title: isOutFilter
              ? 'No out-of-stock products'
              : 'No low-stock products',
          description: isOutFilter
              ? 'All products currently have stock on hand. Switch to All Alerts to review low-stock items.'
              : 'No products are currently in the low-stock warning range. Switch to All Alerts to view out-of-stock items.',
          actionLabel: 'Show All Alerts',
          onAction: () => _setFilter('all'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalAlerts = _outOfStockProducts.length + _lowStockProducts.length;
    final visibleAlerts = _visibleAlerts;

    return ResponsiveScaffold(
      title: 'Stock Alerts',
      currentRoute: '/low_stocks',
      showAppBar: false,
      customHeader: _buildPageHeader(context),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openRestockWorkflow,
        icon: const Icon(Icons.add_box_outlined, size: 18),
        label: const Text(
          'Add Stock',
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
                  _buildSummaryCards(totalAlerts),
                  const SizedBox(height: 12),
                  if (totalAlerts == 0)
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(bottom: 72),
                        child: _buildHealthyEmptyState(),
                      ),
                    )
                  else ...[
                    _buildFilterToolbar(totalAlerts),
                    const SizedBox(height: 12),
                    Expanded(
                      child: visibleAlerts.isEmpty
                          ? _buildFilteredEmptyState()
                          : _buildAlertsTable(visibleAlerts),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
