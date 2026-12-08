import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../models/dashboard_models.dart';
import '../../utils/accounting_display_utils.dart';
import '../../utils/constants.dart';

enum _ChartDisplayMode { bars, line }

class SalesPurchaseChart extends StatefulWidget {
  final List<DashboardChartBucket> buckets;
  final String rangeDescription;
  final double? totalSales;
  final double totalSalesVerifiedBasis;
  final int incompleteSalesCount;
  final double totalNetPurchases;
  final double? totalSalesProfit;
  final double totalSalesProfitVerifiedBasis;
  final int incompleteProfitCount;

  const SalesPurchaseChart({
    super.key,
    required this.buckets,
    required this.rangeDescription,
    required this.totalSales,
    double? totalSalesVerifiedBasis,
    this.incompleteSalesCount = 0,
    required this.totalNetPurchases,
    required this.totalSalesProfit,
    double? totalSalesProfitVerifiedBasis,
    this.incompleteProfitCount = 0,
  }) : totalSalesVerifiedBasis = totalSalesVerifiedBasis ?? (totalSales ?? 0.0),
       totalSalesProfitVerifiedBasis =
           totalSalesProfitVerifiedBasis ?? (totalSalesProfit ?? 0.0);

  @override
  State<SalesPurchaseChart> createState() => _SalesPurchaseChartState();
}

class _SalesPurchaseChartState extends State<SalesPurchaseChart> {
  _ChartDisplayMode _mode = _ChartDisplayMode.bars;
  int? _hoveredIndex;

  static const double _leftAxisWidth = 54.0;
  static const double _rightPadding = 16.0;
  static const double _topPadding = 14.0;
  static const double _bottomAxisHeight = 28.0;

  @override
  Widget build(BuildContext context) {
    final bool hasAnyData = widget.buckets.any(
      (b) =>
          b.plotSalesTotal > 0 ||
          b.salesCount > 0 ||
          b.netPurchasesTotal != 0 ||
          b.grossPurchasesTotal > 0,
    );
    final bool salesIncomplete = widget.totalSales == null;
    final bool profitIncomplete = widget.totalSalesProfit == null;
    final double? salesMinusPurchases = widget.totalSales != null
        ? (widget.totalSales! - widget.totalNetPurchases)
        : null;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row: Title + Legend + Bar/Line Toggle
          LayoutBuilder(
            builder: (context, constraints) {
              final bool isWide = constraints.maxWidth >= 680;
              const titleBlock = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sales & Purchase Performance',
                    style: AppTheme.cardTitleStyle,
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Track sales, purchases and profit over time.',
                    style: AppTheme.cardSubtitleStyle,
                  ),
                ],
              );

              final controls = Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 14,
                runSpacing: 8,
                children: [
                  const _LegendDot(color: AppColors.primary, label: 'Sales'),
                  const _LegendDot(
                    color: AppColors.navyMuted,
                    label: 'Net Purchases',
                  ),
                  _ModeToggle(
                    mode: _mode,
                    onChanged: (m) => setState(() => _mode = m),
                  ),
                ],
              );

              if (isWide) {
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

          // Aligned Summary Figures Strip
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: AppTheme.subtlePanelDecoration(),
            child: Wrap(
              spacing: 28,
              runSpacing: 10,
              children: [
                _MiniSummaryItem(
                  label: 'Period Net Sales (Pre-Tax)',
                  value: salesIncomplete
                      ? AccountingDisplayUtils.incompleteLabel
                      : DashboardFormatters.currency(widget.totalSales!),
                  subtitle: salesIncomplete
                      ? AccountingDisplayUtils.verifiedBasisCurrencyNote(
                          widget.totalSalesVerifiedBasis,
                          widget.incompleteSalesCount,
                        )
                      : null,
                  showWarningIcon: salesIncomplete,
                  color: salesIncomplete
                      ? AppColors.warning
                      : AppColors.primaryDark,
                ),
                _MiniSummaryItem(
                  label: 'Net Purchases',
                  value: DashboardFormatters.currency(widget.totalNetPurchases),
                  color: AppColors.secondary,
                ),
                _MiniSummaryItem(
                  label: 'Sales - Net Purchases',
                  value: salesMinusPurchases == null
                      ? AccountingDisplayUtils.incompleteLabel
                      : DashboardFormatters.currency(salesMinusPurchases),
                  showWarningIcon: salesMinusPurchases == null,
                  color: salesMinusPurchases == null
                      ? AppColors.warning
                      : (salesMinusPurchases >= 0
                            ? AppColors.textPrimary
                            : AppColors.danger),
                ),
                _MiniSummaryItem(
                  label: 'Gross Profit',
                  value: profitIncomplete
                      ? AccountingDisplayUtils.incompleteLabel
                      : DashboardFormatters.currency(widget.totalSalesProfit!),
                  subtitle: profitIncomplete
                      ? AccountingDisplayUtils.verifiedBasisCurrencyNote(
                          widget.totalSalesProfitVerifiedBasis,
                          widget.incompleteProfitCount,
                        )
                      : null,
                  showWarningIcon: profitIncomplete,
                  color: profitIncomplete
                      ? AppColors.warning
                      : (widget.totalSalesProfit! >= 0
                            ? AppColors.success
                            : AppColors.danger),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Compact Full-Width Chart Area
          SizedBox(
            height: 215,
            child: !hasAnyData
                ? _buildEmptyChartState()
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      final height = constraints.maxHeight;
                      final plotWidth = math.max(
                        1.0,
                        width - _leftAxisWidth - _rightPadding,
                      );

                      return MouseRegion(
                        onExit: (_) => setState(() => _hoveredIndex = null),
                        onHover: (event) {
                          final localX =
                              event.localPosition.dx - _leftAxisWidth;
                          if (localX < 0 ||
                              localX > plotWidth ||
                              widget.buckets.isEmpty) {
                            if (_hoveredIndex != null) {
                              setState(() => _hoveredIndex = null);
                            }
                            return;
                          }
                          final step = plotWidth / widget.buckets.length;
                          final idx = (localX / step)
                              .floor()
                              .clamp(0, widget.buckets.length - 1);
                          if (_hoveredIndex != idx) {
                            setState(() => _hoveredIndex = idx);
                          }
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            CustomPaint(
                              size: Size(width, height),
                              painter: _SalesPurchaseChartPainter(
                                buckets: widget.buckets,
                                mode: _mode,
                                hoveredIndex: _hoveredIndex,
                                leftAxisWidth: _leftAxisWidth,
                                rightPadding: _rightPadding,
                                topPadding: _topPadding,
                                bottomAxisHeight: _bottomAxisHeight,
                              ),
                            ),
                            if (_hoveredIndex != null &&
                                _hoveredIndex! < widget.buckets.length)
                              _buildTooltip(
                                bucket: widget.buckets[_hoveredIndex!],
                                index: _hoveredIndex!,
                                totalBuckets: widget.buckets.length,
                                totalWidth: width,
                                plotWidth: plotWidth,
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTooltip({
    required DashboardChartBucket bucket,
    required int index,
    required int totalBuckets,
    required double totalWidth,
    required double plotWidth,
  }) {
    const double tooltipWidth = 224;
    final double step = plotWidth / totalBuckets;
    final double centerX = _leftAxisWidth + (index + 0.5) * step;
    double left = centerX - (tooltipWidth / 2);
    if (left < _leftAxisWidth) left = _leftAxisWidth;
    if (left + tooltipWidth > totalWidth - 4) {
      left = math.max(4, totalWidth - tooltipWidth - 4);
    }

    return Positioned(
      left: left,
      top: 4,
      child: IgnorePointer(
        child: Container(
          width: tooltipWidth,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.secondary,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: Border.all(color: AppColors.sidebarDivider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                bucket.tooltipTitle,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              _TooltipRow(
                dotColor: bucket.isSalesComplete
                    ? AppColors.accent
                    : AppColors.warning,
                label: 'Net Sales (${bucket.salesCount})',
                value: bucket.salesTotal != null
                    ? DashboardFormatters.currency(bucket.salesTotal!)
                    : AccountingDisplayUtils.incompleteLabel,
              ),
              if (!bucket.isSalesComplete) ...[
                const SizedBox(height: 2),
                Text(
                  AccountingDisplayUtils.verifiedBasisCurrencyNote(
                    bucket.verifiedBasisSalesTotal,
                    bucket.incompleteSalesCount,
                  ),
                  style: const TextStyle(
                    color: Color(0xFFFCD34D),
                    fontSize: 9.5,
                  ),
                ),
              ],
              const SizedBox(height: 3),
              _TooltipRow(
                dotColor: const Color(0xFF93C5FD),
                label: 'Net Purchases (${bucket.purchasesCount})',
                value: DashboardFormatters.currency(bucket.netPurchasesTotal),
              ),
              if (bucket.purchaseReturnsTotal > 0) ...[
                const SizedBox(height: 2),
                Text(
                  'Returns: ${DashboardFormatters.currency(bucket.purchaseReturnsTotal)}',
                  style: const TextStyle(
                    color: Color(0xFFFCA5A5),
                    fontSize: 10,
                  ),
                ),
              ],
              const SizedBox(height: 5),
              const Divider(height: 1, color: Colors.white12),
              const SizedBox(height: 5),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Sales - Net Purchases',
                    style: TextStyle(
                      color: AppColors.sidebarTextMuted,
                      fontSize: 10,
                    ),
                  ),
                  Text(
                    bucket.netCashFlow != null
                        ? DashboardFormatters.currency(bucket.netCashFlow!)
                        : AccountingDisplayUtils.incompleteLabel,
                    style: TextStyle(
                      color: bucket.netCashFlow == null
                          ? const Color(0xFFFCD34D)
                          : (bucket.netCashFlow! >= 0
                                ? AppColors.accent
                                : const Color(0xFFFDA4AF)),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyChartState() {
    return Container(
      width: double.infinity,
      decoration: AppTheme.subtlePanelDecoration(),
      child: const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.bar_chart_rounded,
              size: 26,
              color: AppColors.textMuted,
            ),
            SizedBox(height: 8),
            Text(
              'No sales or purchases recorded for this period.',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            SizedBox(height: 3),
            Text(
              'Record a sale or purchase, or select another date range.',
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SalesPurchaseChartPainter extends CustomPainter {
  final List<DashboardChartBucket> buckets;
  final _ChartDisplayMode mode;
  final int? hoveredIndex;
  final double leftAxisWidth;
  final double rightPadding;
  final double topPadding;
  final double bottomAxisHeight;

  _SalesPurchaseChartPainter({
    required this.buckets,
    required this.mode,
    required this.hoveredIndex,
    required this.leftAxisWidth,
    required this.rightPadding,
    required this.topPadding,
    required this.bottomAxisHeight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty) return;

    final double plotLeft = leftAxisWidth;
    final double plotTop = topPadding;
    final double plotWidth =
        math.max(1.0, size.width - leftAxisWidth - rightPadding);
    final double plotHeight =
        math.max(1.0, size.height - topPadding - bottomAxisHeight);
    final double plotBottom = plotTop + plotHeight;

    double maxVal = 0.0;
    for (final b in buckets) {
      maxVal = math.max(maxVal, math.max(0.0, b.plotSalesTotal));
      maxVal = math.max(maxVal, math.max(0.0, b.netPurchasesTotal));
    }
    if (maxVal <= 0) maxVal = 1000.0;

    final double niceMax = _niceCeiling(maxVal);

    // Horizontal gridlines & Y-axis labels
    const int gridSteps = 4;
    final Paint gridPaint = Paint()
      ..color = AppColors.cardBorder
      ..strokeWidth = 1;

    for (int i = 0; i <= gridSteps; i++) {
      final double fraction = i / gridSteps;
      final double y = plotBottom - (fraction * plotHeight);
      final double tickVal = niceMax * fraction;

      canvas.drawLine(
        Offset(plotLeft, y),
        Offset(plotLeft + plotWidth, y),
        gridPaint,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: DashboardFormatters.compactAxis(tickVal),
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftAxisWidth - 8);

      tp.paint(
        canvas,
        Offset(leftAxisWidth - tp.width - 10, y - tp.height / 2),
      );
    }

    final double stepX = plotWidth / buckets.length;

    // Hover column highlight
    if (hoveredIndex != null && hoveredIndex! < buckets.length) {
      final double hx = plotLeft + hoveredIndex! * stepX;
      final Paint hoverPaint = Paint()
        ..color = AppColors.primary.withValues(alpha: 0.06);
      canvas.drawRect(
        Rect.fromLTWH(hx + 1, plotTop, math.max(1, stepX - 2), plotHeight),
        hoverPaint,
      );
    }

    if (mode == _ChartDisplayMode.bars) {
      _paintBars(canvas, plotLeft, plotBottom, plotHeight, stepX, niceMax);
    } else {
      _paintLines(canvas, plotLeft, plotBottom, plotHeight, stepX, niceMax);
    }

    // X-axis labels
    final int labelSkip = buckets.length > 10 ? 2 : 1;
    for (int i = 0; i < buckets.length; i++) {
      if (i % labelSkip != 0 && i != buckets.length - 1) continue;
      final double cx = plotLeft + (i + 0.5) * stepX;
      final bool isHover = hoveredIndex == i;

      final tp = TextPainter(
        text: TextSpan(
          text: buckets[i].label,
          style: TextStyle(
            color: isHover ? AppColors.textPrimary : AppColors.textSecondary,
            fontSize: 10.5,
            fontWeight: isHover ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: stepX * labelSkip + 12);

      tp.paint(canvas, Offset(cx - tp.width / 2, plotBottom + 7));
    }
  }

  void _paintBars(
    Canvas canvas,
    double plotLeft,
    double plotBottom,
    double plotHeight,
    double stepX,
    double niceMax,
  ) {
    final double groupWidth = math.min(42.0, stepX * 0.6);
    const double gap = 4.0;
    final double barWidth = math.max(5.0, (groupWidth - gap) / 2);

    final Paint salesPaint = Paint()..color = AppColors.primary;
    final Paint salesHoverPaint = Paint()..color = AppColors.primaryDark;
    final Paint purchasePaint = Paint()..color = AppColors.navyMuted;
    final Paint purchaseHoverPaint = Paint()..color = AppColors.secondary;

    for (int i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      final bool isHover = hoveredIndex == i;
      final double cx = plotLeft + (i + 0.5) * stepX;

      final double salesH =
          (math.max(0.0, b.plotSalesTotal) / niceMax) * plotHeight;
      final double purchaseH =
          (math.max(0.0, b.netPurchasesTotal) / niceMax) * plotHeight;

      if (salesH > 0.5) {
        final rect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            cx - barWidth - (gap / 2),
            plotBottom - salesH,
            barWidth,
            salesH,
          ),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        );
        final Paint effectiveSalesPaint = !b.isSalesComplete
            ? (Paint()..color = AppColors.warning)
            : (isHover ? salesHoverPaint : salesPaint);
        canvas.drawRRect(rect, effectiveSalesPaint);
      }

      if (purchaseH > 0.5) {
        final rect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            cx + (gap / 2),
            plotBottom - purchaseH,
            barWidth,
            purchaseH,
          ),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        );
        canvas.drawRRect(rect, isHover ? purchaseHoverPaint : purchasePaint);
      }
    }
  }

  void _paintLines(
    Canvas canvas,
    double plotLeft,
    double plotBottom,
    double plotHeight,
    double stepX,
    double niceMax,
  ) {
    final List<Offset> salesPoints = [];
    final List<Offset> purchasePoints = [];

    for (int i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      final double cx = plotLeft + (i + 0.5) * stepX;
      final double sY =
          plotBottom - (math.max(0.0, b.plotSalesTotal) / niceMax) * plotHeight;
      final double pY = plotBottom -
          (math.max(0.0, b.netPurchasesTotal) / niceMax) * plotHeight;
      salesPoints.add(Offset(cx, sY));
      purchasePoints.add(Offset(cx, pY));
    }

    _drawSeriesLine(
      canvas: canvas,
      points: purchasePoints,
      plotBottom: plotBottom,
      color: AppColors.navyMuted,
      fillAlpha: 0.05,
    );
    _drawSeriesLine(
      canvas: canvas,
      points: salesPoints,
      plotBottom: plotBottom,
      color: AppColors.primary,
      fillAlpha: 0.08,
    );

    for (int i = 0; i < buckets.length; i++) {
      final bool isHover = hoveredIndex == i || buckets.length == 1;
      if (isHover) {
        _drawPoint(canvas, purchasePoints[i], AppColors.navyMuted);
        _drawPoint(canvas, salesPoints[i], AppColors.primary);
      }
    }
  }

  void _drawSeriesLine({
    required Canvas canvas,
    required List<Offset> points,
    required double plotBottom,
    required Color color,
    required double fillAlpha,
  }) {
    if (points.length < 2) return;

    final Path linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      linePath.lineTo(points[i].dx, points[i].dy);
    }

    final Path areaPath = Path.from(linePath)
      ..lineTo(points.last.dx, plotBottom)
      ..lineTo(points.first.dx, plotBottom)
      ..close();

    final Paint areaPaint = Paint()
      ..color = color.withValues(alpha: fillAlpha)
      ..style = PaintingStyle.fill;
    canvas.drawPath(areaPath, areaPaint);

    final Paint strokePaint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);
  }

  void _drawPoint(Canvas canvas, Offset center, Color color) {
    canvas.drawCircle(center, 5.0, Paint()..color = Colors.white);
    canvas.drawCircle(center, 3.5, Paint()..color = color);
  }

  double _niceCeiling(double value) {
    final double exponent =
        math.pow(10, (math.log(value) / math.ln10).floor()).toDouble();
    final double fraction = value / exponent;
    double niceFraction;
    if (fraction <= 1) {
      niceFraction = 1;
    } else if (fraction <= 2) {
      niceFraction = 2;
    } else if (fraction <= 5) {
      niceFraction = 5;
    } else {
      niceFraction = 10;
    }
    return niceFraction * exponent;
  }

  @override
  bool shouldRepaint(covariant _SalesPurchaseChartPainter oldDelegate) {
    return oldDelegate.buckets != buckets ||
        oldDelegate.mode != mode ||
        oldDelegate.hoveredIndex != hoveredIndex;
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _ModeToggle extends StatelessWidget {
  final _ChartDisplayMode mode;
  final ValueChanged<_ChartDisplayMode> onChanged;

  const _ModeToggle({required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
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
          _toggleItem(
            icon: Icons.bar_chart_rounded,
            tooltip: 'Bar Chart',
            active: mode == _ChartDisplayMode.bars,
            onTap: () => onChanged(_ChartDisplayMode.bars),
          ),
          _toggleItem(
            icon: Icons.show_chart_rounded,
            tooltip: 'Line Chart',
            active: mode == _ChartDisplayMode.line,
            onTap: () => onChanged(_ChartDisplayMode.line),
          ),
        ],
      ),
    );
  }

  Widget _toggleItem({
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
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: active ? AppColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
            border: active
                ? Border.all(color: AppColors.cardBorder, width: 0.8)
                : null,
          ),
          child: Icon(
            icon,
            size: 15,
            color: active ? AppColors.primary : AppColors.textMuted,
          ),
        ),
      ),
    );
  }
}

class _MiniSummaryItem extends StatelessWidget {
  final String label;
  final String value;
  final String? subtitle;
  final bool showWarningIcon;
  final Color color;

  const _MiniSummaryItem({
    required this.label,
    required this.value,
    this.subtitle,
    this.showWarningIcon = false,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showWarningIcon) ...[
              const Icon(
                Icons.warning_amber_rounded,
                size: 14,
                color: AppColors.warning,
              ),
              const SizedBox(width: 4),
            ],
            Text(
              value,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 1),
          Text(
            subtitle!,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: AppColors.warning,
            ),
          ),
        ],
      ],
    );
  }
}

class _TooltipRow extends StatelessWidget {
  final Color dotColor;
  final String label;
  final String value;

  const _TooltipRow({
    required this.dotColor,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: AppColors.sidebarText,
              fontSize: 10.5,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
