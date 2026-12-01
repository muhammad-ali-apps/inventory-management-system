import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../models/product_model.dart';
import '../../utils/constants.dart';

enum _StockAlertFilter { all, outOfStock, lowStock }

class StockAlertsCard extends StatefulWidget {
  final List<Product> allAlertProducts;
  final List<Product> outOfStockProducts;
  final List<Product> lowStockOnlyProducts;
  final ValueChanged<Product> onRestock;
  final VoidCallback onViewAll;

  const StockAlertsCard({
    super.key,
    required this.allAlertProducts,
    required this.outOfStockProducts,
    required this.lowStockOnlyProducts,
    required this.onRestock,
    required this.onViewAll,
  });

  @override
  State<StockAlertsCard> createState() => _StockAlertsCardState();
}

class _StockAlertsCardState extends State<StockAlertsCard> {
  _StockAlertFilter _filter = _StockAlertFilter.all;

  List<Product> get _visibleItems {
    switch (_filter) {
      case _StockAlertFilter.outOfStock:
        return widget.outOfStockProducts;
      case _StockAlertFilter.lowStock:
        return widget.lowStockOnlyProducts;
      case _StockAlertFilter.all:
        return widget.allAlertProducts;
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _visibleItems.take(6).toList();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Low Stock Alerts',
                      style: AppTheme.cardTitleStyle,
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Products at or below minimum stock levels.',
                      style: AppTheme.cardSubtitleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: widget.onViewAll,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
                child: const Text('View All'),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Filter Tabs with Live Counts
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _AlertTabPill(
                label: 'All',
                count: widget.allAlertProducts.length,
                active: _filter == _StockAlertFilter.all,
                activeBg: AppColors.secondary,
                activeFg: Colors.white,
                onTap: () => setState(() => _filter = _StockAlertFilter.all),
              ),
              _AlertTabPill(
                label: 'Out of Stock',
                count: widget.outOfStockProducts.length,
                active: _filter == _StockAlertFilter.outOfStock,
                activeBg: AppColors.danger,
                activeFg: Colors.white,
                dotColor: AppColors.danger,
                onTap: () =>
                    setState(() => _filter = _StockAlertFilter.outOfStock),
              ),
              _AlertTabPill(
                label: 'Low Stock',
                count: widget.lowStockOnlyProducts.length,
                active: _filter == _StockAlertFilter.lowStock,
                activeBg: AppColors.warning,
                activeFg: Colors.white,
                dotColor: AppColors.warning,
                onTap: () =>
                    setState(() => _filter = _StockAlertFilter.lowStock),
              ),
            ],
          ),

          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 8),

          if (items.isEmpty)
            _buildEmptyState()
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 1, color: AppColors.cardBorder),
              itemBuilder: (context, idx) => _buildAlertRow(items[idx]),
            ),

          if (_visibleItems.length > 6) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: widget.onViewAll,
                icon: const Icon(Icons.open_in_new_rounded, size: 14),
                label: Text(
                  'See ${_visibleItems.length - 6} more alert(s)',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _metadataLine(Product product) {
    final parts = <String>[];
    if (product.brand != null && product.brand!.trim().isNotEmpty) {
      parts.add(product.brand!.trim());
    }
    if (product.category != null && product.category!.trim().isNotEmpty) {
      parts.add(product.category!.trim());
    }
    return parts.isEmpty ? 'General Accessory' : parts.join(' • ');
  }

  Widget _buildAlertRow(Product product) {
    final bool isOut = product.currentQuantity <= 0;
    final Color statusColor = isOut ? AppColors.danger : AppColors.warning;
    final Color statusBg =
        isOut ? AppColors.dangerLight : AppColors.warningLight;
    final int minTarget = product.minStockLevel > 0 ? product.minStockLevel : 1;
    final double ratio =
        (product.currentQuantity / minTarget).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: statusBg,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(
              isOut
                  ? Icons.error_outline_rounded
                  : Icons.warning_amber_rounded,
              size: 17,
              color: statusColor,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        product.name,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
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
                        isOut ? 'Out of Stock' : 'Low Stock',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _metadataLine(product),
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: isOut ? 0.0 : ratio.clamp(0.08, 1.0),
                          minHeight: 4.5,
                          backgroundColor: AppColors.surfaceSubtle,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(statusColor),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Qty: ${product.currentQuantity} / Min: ${product.minStockLevel} ${product.unit}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: () => widget.onRestock(product),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primaryDark,
              side: const BorderSide(color: AppColors.accentSoft),
              backgroundColor: AppColors.primaryLight,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 30),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              textStyle: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('Restock'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    String message = 'All products are sufficiently stocked.';
    if (_filter == _StockAlertFilter.outOfStock) {
      message = 'No out-of-stock products.';
    } else if (_filter == _StockAlertFilter.lowStock) {
      message = 'No low-stock products.';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: AppTheme.subtlePanelDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.check_circle_outline_rounded,
            color: AppColors.success,
            size: 24,
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'Items falling at or below minimum stock levels will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertTabPill extends StatelessWidget {
  final String label;
  final int count;
  final bool active;
  final Color activeBg;
  final Color activeFg;
  final Color? dotColor;
  final VoidCallback onTap;

  const _AlertTabPill({
    required this.label,
    required this.count,
    required this.active,
    required this.activeBg,
    required this.activeFg,
    this.dotColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? activeBg : AppColors.background,
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(
              color: active ? activeBg : AppColors.cardBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null && !active) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: active ? activeFg : AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: active
                      ? Colors.white.withValues(alpha: 0.22)
                      : AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: active ? activeFg : AppColors.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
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
