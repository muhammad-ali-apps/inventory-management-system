import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/dashboard_models.dart';
import '../../../utils/constants.dart';
import '../common/erp_empty_state.dart';

/// Mobile & Laptop Accessories: Brand Performance computed from real `Product.brand`
/// and non-returned sales in the selected period.
class AccessoriesBrandPerformanceCard extends StatelessWidget {
  final List<BrandPerformanceStat> brands;
  final String rangeDescription;
  final VoidCallback onViewProducts;

  const AccessoriesBrandPerformanceCard({
    super.key,
    required this.brands,
    required this.rangeDescription,
    required this.onViewProducts,
  });

  @override
  Widget build(BuildContext context) {
    final visible = brands.take(6).toList();
    final double topRev = visible.isEmpty ? 1.0 : visible.first.revenue;
    final double safeMax = topRev > 0 ? topRev : 1.0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Brand Performance',
                      style: AppTheme.cardTitleStyle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Sales & stock by accessory brand • $rangeDescription',
                      style: AppTheme.cardSubtitleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: onViewProducts,
                child: const Text('Catalog'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 12),
          if (visible.isEmpty)
            ErpEmptyState(
              icon: Icons.branding_watermark_outlined,
              title: 'No brand data recorded yet',
              description:
                  'Assign an accessory brand (e.g. Anker, Baseus, UGREEN, Audionic, Logitech) on products to track brand performance.',
              actionLabel: 'Open Product Catalog',
              onAction: onViewProducts,
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visible.length,
              separatorBuilder: (_, __) => const SizedBox(height: 11),
              itemBuilder: (context, idx) {
                final b = visible[idx];
                final double ratio =
                    b.revenue > 0 ? (b.revenue / safeMax).clamp(0.06, 1.0) : 0.04;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  b.brand,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${b.productCount} SKUs • ${b.totalStockUnits} pcs',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${b.unitsSold} sold',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          DashboardFormatters.currency(b.revenue),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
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
                          idx == 0 ? AppColors.primary : AppColors.navyMuted,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Mobile & Laptop Accessories: Category-wise Stock table showing real SKU counts,
/// units on hand, low-stock counts, and purchase-cost valuation grouped by category.
class AccessoriesCategoryStockCard extends StatefulWidget {
  final List<CategoryStockStat> categories;
  final VoidCallback onOpenCatalog;

  const AccessoriesCategoryStockCard({
    super.key,
    required this.categories,
    required this.onOpenCatalog,
  });

  @override
  State<AccessoriesCategoryStockCard> createState() =>
      _AccessoriesCategoryStockCardState();
}

class _AccessoriesCategoryStockCardState
    extends State<AccessoriesCategoryStockCard> {
  String _groupFilter = 'all'; // 'all', 'mobile', 'laptop'

  List<CategoryStockStat> get _filtered {
    if (_groupFilter == 'all') return widget.categories;
    return widget.categories
        .where((c) => c.groupType == _groupFilter)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filtered;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Category-wise Stock', style: AppTheme.cardTitleStyle),
                  SizedBox(height: 2),
                  Text(
                    'Current stock units and purchase-cost value by accessory category',
                    style: AppTheme.cardSubtitleStyle,
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _groupChip('All', 'all'),
                  const SizedBox(width: 6),
                  _groupChip('Mobile', 'mobile'),
                  const SizedBox(width: 6),
                  _groupChip('Laptop', 'laptop'),
                  const SizedBox(width: 10),
                  TextButton(
                    onPressed: widget.onOpenCatalog,
                    child: const Text('Catalog'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            ErpEmptyState(
              icon: Icons.category_outlined,
              title: 'No categorized accessory stock yet',
              description:
                  'Add Mobile or Laptop accessories with categories (e.g. Chargers & Adapters, USB Cables, Laptop Bags, Keyboards & Mice) to monitor category-wise stock value.',
              actionLabel: 'Open Product Catalog',
              onAction: widget.onOpenCatalog,
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final double tableWidth =
                    constraints.maxWidth > 680 ? constraints.maxWidth : 680;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: tableWidth,
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8.5,
                          ),
                          decoration: AppTheme.subtlePanelDecoration(),
                          child: const Row(
                            children: [
                              Expanded(
                                flex: 32,
                                child: Text(
                                  'CATEGORY',
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 16,
                                child: Text(
                                  'GROUP',
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 14,
                                child: Text(
                                  'PRODUCTS',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 14,
                                child: Text(
                                  'STOCK UNITS',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 12,
                                child: Text(
                                  'LOW / OUT',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                              Expanded(
                                flex: 20,
                                child: Text(
                                  'COST VALUE',
                                  textAlign: TextAlign.right,
                                  style: AppTheme.tableHeaderStyle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: rows.take(10).length,
                          separatorBuilder: (_, __) => const Divider(
                            height: 1,
                            color: AppColors.cardBorder,
                          ),
                          itemBuilder: (context, idx) {
                            final c = rows[idx];
                            final bool isLaptop = c.groupType == 'laptop';
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 32,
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
                                  Expanded(
                                    flex: 16,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isLaptop
                                              ? AppColors.surfaceSubtle
                                              : AppColors.primaryLight,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                          border: Border.all(
                                            color: isLaptop
                                                ? AppColors.cardBorder
                                                : AppColors.accentSoft,
                                          ),
                                        ),
                                        child: Text(
                                          c.groupLabel,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: isLaptop
                                                ? AppColors.secondary
                                                : AppColors.primaryDark,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 14,
                                    child: Text(
                                      '${c.productCount}',
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 14,
                                    child: Text(
                                      '${c.totalUnits}',
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 12,
                                    child: Text(
                                      '${c.lowStockCount}',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: c.lowStockCount > 0
                                            ? AppColors.danger
                                            : AppColors.textMuted,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 20,
                                    child: Text(
                                      DashboardFormatters.currency(c.costValue),
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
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

  Widget _groupChip(String label, String value) {
    final active = _groupFilter == value;
    return InkWell(
      onTap: () => setState(() => _groupFilter = value),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : AppColors.background,
          borderRadius: BorderRadius.circular(6),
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
