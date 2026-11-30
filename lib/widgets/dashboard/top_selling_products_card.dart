import 'package:flutter/material.dart';
import '../../models/dashboard_models.dart';
import '../../utils/constants.dart';

enum _TopProductSort { revenue, units }

class TopSellingProductsCard extends StatefulWidget {
  final String title;
  final List<TopSellingProductStat> products;
  final String rangeDescription;
  final VoidCallback onViewProducts;

  const TopSellingProductsCard({
    super.key,
    this.title = 'Top-Selling Products',
    required this.products,
    required this.rangeDescription,
    required this.onViewProducts,
  });

  @override
  State<TopSellingProductsCard> createState() => _TopSellingProductsCardState();
}

class _TopSellingProductsCardState extends State<TopSellingProductsCard> {
  _TopProductSort _sortBy = _TopProductSort.revenue;

  List<TopSellingProductStat> get _ranked {
    final list = List<TopSellingProductStat>.from(widget.products);
    if (_sortBy == _TopProductSort.units) {
      list.sort((a, b) => b.unitsSold.compareTo(a.unitsSold));
    } else {
      list.sort((a, b) => b.revenue.compareTo(a.revenue));
    }
    return list.take(5).toList();
  }

  @override
  Widget build(BuildContext context) {
    final topItems = _ranked;
    final double maxMetric = topItems.isEmpty
        ? 1.0
        : (_sortBy == _TopProductSort.units
            ? topItems.first.unitsSold.toDouble()
            : topItems.first.revenue);
    final double safeMax = maxMetric > 0 ? maxMetric : 1.0;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: AppColors.secondary.withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Best performers • ${widget.rangeDescription}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildSortToggle(),
            ],
          ),

          const SizedBox(height: 16),

          if (topItems.isEmpty)
            _buildEmptyState()
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: topItems.length,
              separatorBuilder: (_, __) => const SizedBox(height: 14),
              itemBuilder: (context, idx) {
                final stat = topItems[idx];
                final double metric = _sortBy == _TopProductSort.units
                    ? stat.unitsSold.toDouble()
                    : stat.revenue;
                final double ratio = (metric / safeMax).clamp(0.05, 1.0);
                final bool isLeader = idx == 0;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: isLeader
                                ? AppColors.primary
                                : AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Center(
                            child: Text(
                              '${idx + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: isLeader
                                    ? Colors.white
                                    : AppColors.textSecondary,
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
                                stat.productName,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${stat.unitsSold} unit${stat.unitsSold == 1 ? '' : 's'} sold',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              DashboardFormatters.currency(stat.revenue),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            Text(
                              '${stat.profit >= 0 ? '+' : ''}${DashboardFormatters.currency(stat.profit)} profit',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: stat.profit >= 0
                                    ? AppColors.success
                                    : AppColors.danger,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 6,
                        backgroundColor: AppColors.surfaceSubtle,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isLeader ? AppColors.primary : AppColors.accent,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),

          const SizedBox(height: 14),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: widget.onViewProducts,
              icon: const Icon(Icons.inventory_2_outlined, size: 15),
              label: const Text('Open Product Catalog'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSortToggle() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(8),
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
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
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
      padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: const Column(
        children: [
          Icon(
            Icons.leaderboard_outlined,
            size: 28,
            color: AppColors.textMuted,
          ),
          SizedBox(height: 8),
          Text(
            'No product sales in this period',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          SizedBox(height: 3),
          Text(
            'Top-performing items will rank automatically as sales are recorded.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

