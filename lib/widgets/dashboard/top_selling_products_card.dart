import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../models/dashboard_models.dart';
import '../../utils/accounting_display_utils.dart';
import '../../utils/constants.dart';

enum _TopProductSort { revenue, units }

class TopSellingProductsCard extends StatefulWidget {
  final String title;
  final List<TopSellingProductStat> products;
  final String rangeDescription;
  final VoidCallback onViewProducts;
  final bool expandBody;

  const TopSellingProductsCard({
    super.key,
    this.title = 'Top-Selling Products',
    required this.products,
    required this.rangeDescription,
    required this.onViewProducts,
    this.expandBody = false,
  });

  @override
  State<TopSellingProductsCard> createState() => _TopSellingProductsCardState();
}

class _TopSellingProductsCardState extends State<TopSellingProductsCard> {
  _TopProductSort _sortBy = _TopProductSort.revenue;

  List<TopSellingProductStat> get _ranked {
    final list = List<TopSellingProductStat>.from(widget.products);
    if (_sortBy == _TopProductSort.units) {
      list.sort(
        (a, b) => (b.unitsSold ?? b.verifiedBasisUnitsSold).compareTo(
          a.unitsSold ?? a.verifiedBasisUnitsSold,
        ),
      );
    } else {
      list.sort(
        (a, b) => (b.revenue ?? b.verifiedBasisRevenue).compareTo(
          a.revenue ?? a.verifiedBasisRevenue,
        ),
      );
    }
    return list.take(5).toList();
  }

  String _subtitleForStat(TopSellingProductStat stat) {
    final unitsLabel = stat.isQuantityComplete && stat.unitsSold != null
        ? '${stat.unitsSold} net unit${stat.unitsSold == 1 ? '' : 's'}'
        : 'Units: Incomplete (verified: ${stat.verifiedBasisUnitsSold})';
    final revNote = !stat.isRevenueComplete
        ? ' • Verified rev: ${DashboardFormatters.currency(stat.verifiedBasisRevenue)}'
        : '';
    if (stat.brand != null && stat.brand!.trim().isNotEmpty) {
      return '${stat.brand!.trim()} • $unitsLabel$revNote';
    }
    return '$unitsLabel$revNote';
  }

  @override
  Widget build(BuildContext context) {
    final topItems = _ranked;
    final double maxMetric = topItems.isEmpty
        ? 1.0
        : (_sortBy == _TopProductSort.units
              ? (topItems.first.unitsSold ??
                        topItems.first.verifiedBasisUnitsSold)
                    .toDouble()
              : (topItems.first.revenue ??
                    topItems.first.verifiedBasisRevenue));
    final double safeMax = maxMetric > 0 ? maxMetric : 1.0;

    final Widget bodyContent = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 152),
      child: topItems.isEmpty
          ? _buildEmptyState()
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int idx = 0; idx < topItems.length; idx++) ...[
                  _buildRankedRow(topItems[idx], idx, safeMax),
                  if (idx < topItems.length - 1) const SizedBox(height: 11),
                ],
              ],
            ),
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: widget.expandBody ? MainAxisSize.max : MainAxisSize.min,
        children: [
          // Header (fixed 40px height to align cleanly with Brand Performance)
          SizedBox(
            height: 40,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: AppTheme.cardTitleStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Top products ranked by sales revenue or units sold.',
                        style: AppTheme.cardSubtitleStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                _buildSortToggle(),
              ],
            ),
          ),

          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 12),

          if (widget.expandBody)
            Expanded(child: bodyContent)
          else
            bodyContent,

          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 8),
          SizedBox(
            height: 30,
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: widget.onViewProducts,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.inventory_2_outlined, size: 15),
                label: const Text('View All Products'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRankedRow(
    TopSellingProductStat stat,
    int idx,
    double safeMax,
  ) {
    final double metric = _sortBy == _TopProductSort.units
        ? (stat.unitsSold ?? stat.verifiedBasisUnitsSold).toDouble()
        : (stat.revenue ?? stat.verifiedBasisRevenue);
    final double ratio = (metric / safeMax).clamp(0.05, 1.0);
    final bool isLeader = idx == 0;
    final bool revIncomplete = !stat.isRevenueComplete || stat.revenue == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: isLeader ? AppColors.primary : AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              child: Center(
                child: Text(
                  '${idx + 1}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: isLeader ? Colors.white : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stat.displayName,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    _subtitleForStat(stat),
                    style: TextStyle(
                      fontSize: 11,
                      color: stat.hasIncompleteAccounting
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
                      : DashboardFormatters.currency(stat.revenue!),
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
                  : (isLeader ? AppColors.primary : AppColors.navyMuted),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSortToggle() {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _sortPill('Revenue', _TopProductSort.revenue),
          _sortPill('Units', _TopProductSort.units),
        ],
      ),
    );
  }

  Widget _sortPill(String label, _TopProductSort value) {
    final bool active = _sortBy == value;
    return InkWell(
      onTap: () => setState(() => _sortBy = value),
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      decoration: AppTheme.subtlePanelDecoration(),
      child: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.leaderboard_outlined,
              size: 22,
              color: AppColors.textMuted,
            ),
            SizedBox(height: 8),
            Text(
              'No sales recorded for this period',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            SizedBox(height: 3),
            Text(
              'Top-selling products will appear here after sales are recorded.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
