import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/dashboard_models.dart';
import '../../../utils/accounting_display_utils.dart';
import '../../../utils/constants.dart';
import '../common/erp_empty_state.dart';

/// Mobile & Laptop Accessories: Brand Performance computed from actual
/// `Product.brand` records and non-returned sales in the selected period.
class AccessoriesBrandPerformanceCard extends StatelessWidget {
  final List<BrandPerformanceStat> brands;
  final String rangeDescription;
  final VoidCallback onViewBrands;
  final VoidCallback? onAssignBrands;
  final bool expandBody;

  const AccessoriesBrandPerformanceCard({
    super.key,
    required this.brands,
    required this.rangeDescription,
    required this.onViewBrands,
    this.onAssignBrands,
    this.expandBody = false,
  });

  @override
  Widget build(BuildContext context) {
    final visible = brands.take(5).toList();
    final bool hasSales = visible.any(
      (b) => (b.revenue ?? b.verifiedBasisRevenue) > 0 || !b.isRevenueComplete,
    );
    final double maxMetric = visible.isEmpty
        ? 1.0
        : visible.fold<double>(0.0, (maxVal, b) {
            final metric = hasSales
                ? (b.revenue ?? b.verifiedBasisRevenue)
                : b.stockValue;
            return metric > maxVal ? metric : maxVal;
          });
    final double safeMax = maxMetric > 0 ? maxMetric : 1.0;

    final Widget bodyContent = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 152),
      child: visible.isEmpty
          ? _buildEmptyState()
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int idx = 0; idx < visible.length; idx++) ...[
                  _buildBrandRow(visible[idx], idx, hasSales, safeMax),
                  if (idx < visible.length - 1) const SizedBox(height: 11),
                ],
              ],
            ),
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: expandBody ? MainAxisSize.max : MainAxisSize.min,
        children: [
          // Header (fixed 40px height to align cleanly with Top-Selling Products)
          SizedBox(
            height: 40,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Brand Performance',
                        style: AppTheme.cardTitleStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Sales, inventory and revenue by brand.',
                        style: AppTheme.cardSubtitleStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onViewBrands,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('View Brands'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 12),
          if (expandBody) Expanded(child: bodyContent) else bodyContent,
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 8),
          SizedBox(
            height: 30,
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: visible.isEmpty
                    ? (onAssignBrands ?? onViewBrands)
                    : onViewBrands,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.sell_outlined, size: 15),
                label: Text(visible.isEmpty ? 'Assign Brands' : 'Manage Brands'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBrandRow(
    BrandPerformanceStat b,
    int idx,
    bool hasSales,
    double safeMax,
  ) {
    final bool revIncomplete = !b.isRevenueComplete || b.revenue == null;
    final bool qtyIncomplete = !b.isQuantityComplete || b.unitsSold == null;
    final double metric = hasSales
        ? (b.revenue ?? b.verifiedBasisRevenue)
        : b.stockValue;
    final double ratio = metric > 0 ? (metric / safeMax).clamp(0.05, 1.0) : 0.04;

    final String unitsSubtitle = qtyIncomplete
        ? 'Sold: Incomplete (verified: ${b.verifiedBasisUnitsSold})'
        : '${b.unitsSold} sold';
    final String rightSubtitle = revIncomplete
        ? AccountingDisplayUtils.verifiedBasisCurrencyNote(
            b.verifiedBasisRevenue,
            b.incompleteItemCount,
            recordNoun: 'item',
          )
        : 'Stock: ${DashboardFormatters.currency(b.stockValue)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    b.brand,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '${b.productCount} product${b.productCount == 1 ? '' : 's'} • $unitsSubtitle',
                    style: TextStyle(
                      fontSize: 11,
                      color: qtyIncomplete
                          ? AppColors.warning
                          : AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (revIncomplete) ...[
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 13,
                        color: AppColors.warning,
                      ),
                      const SizedBox(width: 3),
                    ],
                    Text(
                      revIncomplete
                          ? AccountingDisplayUtils.incompleteLabel
                          : DashboardFormatters.currency(b.revenue!),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: revIncomplete
                            ? AppColors.warning
                            : AppColors.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  rightSubtitle,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: revIncomplete
                        ? AppColors.warning
                        : AppColors.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 4.5,
            backgroundColor: AppColors.surfaceSubtle,
            valueColor: AlwaysStoppedAnimation<Color>(
              revIncomplete
                  ? AppColors.warning
                  : (idx == 0 ? AppColors.primary : AppColors.navyMuted),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      decoration: AppTheme.subtlePanelDecoration(),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.branding_watermark_outlined,
              size: 22,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: 8),
            const Text(
              'No brands assigned yet',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            const Text(
              'Assign brands to products to track sales, stock value, and revenue by brand.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onAssignBrands ?? onViewBrands,
              icon: const Icon(Icons.edit_outlined, size: 14),
              label: const Text('Assign Brands to Products'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryDark,
                side: const BorderSide(color: AppColors.accentSoft),
                backgroundColor: AppColors.primaryLight,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                textStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mobile & Laptop Accessories: Full-width Category-wise Stock table showing
/// category, group, product count, stock units, low/out count, purchase-cost
/// valuation, and actionable Uncategorized handling.
class AccessoriesCategoryStockCard extends StatefulWidget {
  final List<CategoryStockStat> categories;
  final VoidCallback onOpenCatalog;
  final ValueChanged<String>? onCategoryTap;
  final VoidCallback? onAssignCategory;

  const AccessoriesCategoryStockCard({
    super.key,
    required this.categories,
    required this.onOpenCatalog,
    this.onCategoryTap,
    this.onAssignCategory,
  });

  @override
  State<AccessoriesCategoryStockCard> createState() =>
      _AccessoriesCategoryStockCardState();
}

class _AccessoriesCategoryStockCardState
    extends State<AccessoriesCategoryStockCard> {
  String _groupFilter = 'all';

  List<CategoryStockStat> get _filteredRows {
    if (_groupFilter == 'all') return widget.categories;
    return widget.categories
        .where((c) => c.groupType == _groupFilter)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filteredRows;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              const titleBlock = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Category-wise Stock', style: AppTheme.cardTitleStyle),
                  SizedBox(height: 2),
                  Text(
                    'Current stock units and purchase-cost value by category.',
                    style: AppTheme.cardSubtitleStyle,
                  ),
                ],
              );

              final controls = Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _groupChip('All', 'all'),
                  _groupChip('Mobile', 'mobile'),
                  _groupChip('Laptop', 'laptop'),
                  const SizedBox(width: 4),
                  TextButton(
                    onPressed: widget.onOpenCatalog,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                    ),
                    child: const Text('Catalog'),
                  ),
                ],
              );

              if (constraints.maxWidth >= 680) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(child: titleBlock),
                    const SizedBox(width: 12),
                    controls,
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  titleBlock,
                  const SizedBox(height: 10),
                  controls,
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            ErpEmptyState(
              icon: Icons.category_outlined,
              title: _emptyTitle(),
              description: _emptyDescription(),
              actionLabel:
                  _groupFilter == 'all' ? 'Open Product Catalog' : null,
              onAction: _groupFilter == 'all' ? widget.onOpenCatalog : null,
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final double tableWidth =
                    constraints.maxWidth > 740 ? constraints.maxWidth : 740;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: tableWidth,
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: AppTheme.subtlePanelDecoration(),
                          child: const Row(
                            children: [
                              Expanded(
                                flex: 24,
                                child: Text(
                                  'CATEGORY',
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 20,
                                child: Text(
                                  'GROUP',
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 10,
                                child: Text(
                                  'PRODUCTS',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 12,
                                child: Text(
                                  'STOCK UNITS',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 11,
                                child: Text(
                                  'LOW / OUT',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 15,
                                child: Text(
                                  'PURCHASE COST',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              SizedBox(
                                width: 128,
                                child: Text(
                                  'ACTION',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        for (int idx = 0;
                            idx < rows.take(10).length;
                            idx++) ...[
                          _CategoryRow(
                            stat: rows[idx],
                            onTap: () {
                              if (rows[idx].isUncategorized) {
                                (widget.onAssignCategory ??
                                    widget.onOpenCatalog)();
                              } else if (widget.onCategoryTap != null) {
                                widget.onCategoryTap!(rows[idx].categoryName);
                              } else {
                                widget.onOpenCatalog();
                              }
                            },
                            onAssignCategory:
                                widget.onAssignCategory ?? widget.onOpenCatalog,
                          ),
                          if (idx < rows.take(10).length - 1)
                            const Divider(
                              height: 1,
                              color: AppColors.cardBorder,
                            ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  String _emptyTitle() {
    if (_groupFilter == 'mobile') {
      return 'No Mobile Accessories stock recorded';
    }
    if (_groupFilter == 'laptop') {
      return 'No Laptop Accessories stock recorded';
    }
    return 'No category stock data available';
  }

  String _emptyDescription() {
    if (_groupFilter == 'mobile') {
      return 'Products assigned to Mobile Accessories categories will appear here.';
    }
    if (_groupFilter == 'laptop') {
      return 'Products assigned to Laptop Accessories categories will appear here.';
    }
    return 'Add products to view stock units and purchase-cost value by category.';
  }

  Widget _groupChip(String label, String value) {
    final active = _groupFilter == value;
    return InkWell(
      onTap: () => setState(() => _groupFilter = value),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _CategoryRow extends StatefulWidget {
  final CategoryStockStat stat;
  final VoidCallback onTap;
  final VoidCallback onAssignCategory;

  const _CategoryRow({
    required this.stat,
    required this.onTap,
    required this.onAssignCategory,
  });

  @override
  State<_CategoryRow> createState() => _CategoryRowState();
}

class _CategoryRowState extends State<_CategoryRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.stat;
    final bool isUncategorized = c.isUncategorized;
    final bool isMobile = c.groupType == 'mobile';
    final bool isLaptop = c.groupType == 'laptop';

    final Color badgeBg = isUncategorized
        ? AppColors.warningLight
        : isMobile
            ? AppColors.primaryLight
            : AppColors.surfaceSubtle;
    final Color badgeBorder = isUncategorized
        ? AppColors.warning.withValues(alpha: 0.35)
        : isMobile
            ? AppColors.accentSoft
            : AppColors.cardBorder;
    final Color badgeFg = isUncategorized
        ? AppColors.warning
        : isMobile
            ? AppColors.primaryDark
            : isLaptop
                ? AppColors.secondary
                : AppColors.textSecondary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        hoverColor: AppColors.surfaceHover,
        child: Container(
          color: _hovered ? AppColors.surfaceHover : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              // Category Name
              Expanded(
                flex: 24,
                child: Row(
                  children: [
                    if (isUncategorized) ...[
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 14,
                        color: AppColors.warning,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        c.categoryName,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),

              // Group Badge
              Expanded(
                flex: 20,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: badgeBorder),
                    ),
                    child: Text(
                      c.groupLabel,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: badgeFg,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),

              // Product Count
              Expanded(
                flex: 10,
                child: Text(
                  '${c.productCount}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),

              // Stock Units
              Expanded(
                flex: 12,
                child: Text(
                  '${c.totalUnits}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),

              // Low / Out of Stock
              Expanded(
                flex: 11,
                child: Text(
                  '${c.lowStockCount}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.lowStockCount > 0
                        ? AppColors.danger
                        : AppColors.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),

              // Purchase-Cost Value
              Expanded(
                flex: 15,
                child: Text(
                  DashboardFormatters.currency(c.costValue),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),

              // Action
              SizedBox(
                width: 128,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: isUncategorized
                      ? OutlinedButton(
                          onPressed: widget.onAssignCategory,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primaryDark,
                            side: const BorderSide(color: AppColors.accentSoft),
                            backgroundColor: AppColors.primaryLight,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            minimumSize: const Size(0, 28),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusSm),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: const Text('Assign Category'),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'View',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: _hovered
                                    ? AppColors.primaryDark
                                    : AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: _hovered
                                  ? AppColors.primaryDark
                                  : AppColors.textMuted,
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
