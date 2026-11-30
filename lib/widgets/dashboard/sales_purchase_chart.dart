import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/dashboard_models.dart';
import '../../utils/constants.dart';

enum _ChartDisplayMode { bars, area }

class SalesPurchaseChart extends StatefulWidget {
  final List<DashboardChartBucket> buckets;
  final String rangeDescription;
  final double totalSales;
  final double totalNetPurchases;
  final double totalSalesProfit;

  const SalesPurchaseChart({
    super.key,
    required this.buckets,
    required this.rangeDescription,
    required this.totalSales,
    required this.totalNetPurchases,
    required this.totalSalesProfit,
  });

  @override
  State<SalesPurchaseChart> createState() => _SalesPurchaseChartState();
}

class _SalesPurchaseChartState extends State<SalesPurchaseChart> {
  _ChartDisplayMode _mode = _ChartDisplayMode.bars;
  int? _hoveredIndex;

  static const double _leftAxisWidth = 54.0;
  static const double _rightPadding = 16.0;
  static const double _topPadding = 16.0;
  static const double _bottomAxisHeight = 30.0;

  @override
  Widget build(BuildContext context) {
    final bool hasAnyData = widget.buckets.any(
      (b) => b.salesTotal > 0 || b.netPurchasesTotal != 0 || b.grossPurchasesTotal > 0,
    );
    final double netCashFlow = widget.totalSales - widget.totalNetPurchases;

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
          // Header Row
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Sales & Purchase Performance',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Sales vs. Net Purchases • ${widget.rangeDescription}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _LegendDot(color: AppColors.primary, label: 'Sales'),
                  const SizedBox(width: 14),
                  _LegendDot(color: AppColors.navyMuted, label: 'Net Purchases'),
                  const SizedBox(width: 16),
                  _ModeToggle(
                    mode: _mode,
                    onChanged: (m) => setState(() => _mode = m),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Summary Strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                _MiniSummaryItem(
                  label: 'Period Sales',
                  value: DashboardFormatters.currency(widget.totalSales),
                  color: AppColors.primaryDark,
                ),
                _MiniSummaryItem(
                  label: 'Net Purchases',
                  value: DashboardFormatters.currency(widget.totalNetPurchases),
                  color: AppColors.secondary,
                ),
                _MiniSummaryItem(
                  label: 'Net Flow',
                  value: DashboardFormatters.currency(netCashFlow),
                  color: netCashFlow >= 0 ? AppColors.success : AppColors.danger,
                ),
                _MiniSummaryItem(
                  label: 'Sales Profit',
                  value: DashboardFormatters.currency(widget.totalSalesProfit),
                  color: widget.totalSalesProfit >= 0
                      ? AppColors.success
                      : AppColors.danger,
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Chart Area
          SizedBox(
            height: 250,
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
                          final localX = event.localPosition.dx - _leftAxisWidth;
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
    const double tooltipWidth = 212;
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
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: AppColors.secondary,
            borderRadius: BorderRadius.circular(10),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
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
                dotColor: AppColors.accent,
                label: 'Sales (${bucket.salesCount})',
                value: DashboardFormatters.currency(bucket.salesTotal),
              ),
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
                    'Net Flow',
                    style: TextStyle(
                      color: AppColors.sidebarTextMuted,
                      fontSize: 10.5,
                    ),
                  ),
                  Text(
                    DashboardFormatters.currency(bucket.netCashFlow),
                    style: TextStyle(
                      color: bucket.netCashFlow >= 0
                          ? const Color(0xFF5EEAD4)
                          : const Color(0xFFFDA4AF),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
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
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: const BoxDecoration(
                color: AppColors.primaryLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.bar_chart_rounded,
                size: 28,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'No sales or purchases recorded in this period',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Try switching the date range filter or record a transaction.',
              style: TextStyle(
                fontSize: 12,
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
    final double plotWidth = math.max(1.0, size.width - leftAxisWidth - rightPadding);
    final double plotHeight = math.max(1.0, size.height - topPadding - bottomAxisHeight);
    final double plotBottom = plotTop + plotHeight;

    double maxVal = 0.0;
    for (final b in buckets) {
      maxVal = math.max(maxVal, math.max(0.0, b.salesTotal));
      maxVal = math.max(maxVal, math.max(0.0, b.netPurchasesTotal));
    }
    if (maxVal <= 0) maxVal = 1000.0;

    // Nice rounded ceiling for clean Y-axis ticks
    final double niceMax = _niceCeiling(maxVal);

    // 1. Horizontal Gridlines + Y-axis Labels (4 intervals)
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

    // 2. Hover column backdrop
    if (hoveredIndex != null && hoveredIndex! < buckets.length) {
      final double hx = plotLeft + hoveredIndex! * stepX;
      final Paint hoverPaint = Paint()
        ..color = AppColors.primary.withValues(alpha: 0.05);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(hx + 2, plotTop, math.max(1, stepX - 4), plotHeight),
          const Radius.circular(6),
        ),
        hoverPaint,
      );
    }

    // 3. Draw Series
    if (mode == _ChartDisplayMode.bars) {
      _paintBars(canvas, plotLeft, plotBottom, plotHeight, stepX, niceMax);
    } else {
      _paintAreaLines(canvas, plotLeft, plotBottom, plotHeight, stepX, niceMax);
    }

    // 4. X-axis Labels (auto-skip if crowded)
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

      tp.paint(canvas, Offset(cx - tp.width / 2, plotBottom + 8));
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
    final double groupWidth = math.min(44.0, stepX * 0.64);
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

      final double salesVal = math.max(0.0, b.salesTotal);
      final double purchaseVal = math.max(0.0, b.netPurchasesTotal);

      final double salesH = (salesVal / niceMax) * plotHeight;
      final double purchaseH = (purchaseVal / niceMax) * plotHeight;

      if (salesH > 0.5) {
        final rect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            cx - barWidth - (gap / 2),
            plotBottom - salesH,
            barWidth,
            salesH,
          ),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        );
        canvas.drawRRect(rect, isHover ? salesHoverPaint : salesPaint);
      }

      if (purchaseH > 0.5) {
        final rect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            cx + (gap / 2),
            plotBottom - purchaseH,
            barWidth,
            purchaseH,
          ),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        );
        canvas.drawRRect(rect, isHover ? purchaseHoverPaint : purchasePaint);
      }
    }
  }

  void _paintAreaLines(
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
          plotBottom - (math.max(0.0, b.salesTotal) / niceMax) * plotHeight;
      final double pY = plotBottom -
          (math.max(0.0, b.netPurchasesTotal) / niceMax) * plotHeight;
      salesPoints.add(Offset(cx, sY));
      purchasePoints.add(Offset(cx, pY));
    }

    _drawSeriesAreaAndStroke(
      canvas: canvas,
      points: purchasePoints,
      plotBottom: plotBottom,
      color: AppColors.navyMuted,
      fillAlpha: 0.08,
    );
    _drawSeriesAreaAndStroke(
      canvas: canvas,
      points: salesPoints,
      plotBottom: plotBottom,
      color: AppColors.primary,
      fillAlpha: 0.14,
    );

    // Draw points on hover or if single bucket
    for (int i = 0; i < buckets.length; i++) {
      final bool isHover = hoveredIndex == i || buckets.length == 1;
      if (isHover) {
        _drawPoint(canvas, purchasePoints[i], AppColors.navyMuted);
        _drawPoint(canvas, salesPoints[i], AppColors.primary);
      }
    }
  }

  void _drawSeriesAreaAndStroke({
    required Canvas canvas,
    required List<Offset> points,
    required double plotBottom,
    required Color color,
    required double fillAlpha,
  }) {
    if (points.length < 2) return;

    final Path linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final double midX = (p0.dx + p1.dx) / 2;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final Path areaPath = Path.from(linePath)
      ..lineTo(points.last.dx, plotBottom)
      ..lineTo(points.first.dx, plotBottom)
      ..close();

    final Paint areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: fillAlpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(
        Rect.fromLTRB(
          points.first.dx,
          0,
          points.last.dx,
          plotBottom,
        ),
      );
    canvas.drawPath(areaPath, areaPaint);

    final Paint strokePaint = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);
  }

  void _drawPoint(Canvas canvas, Offset center, Color color) {
    canvas.drawCircle(center, 5.5, Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      4.0,
      Paint()..color = color,
    );
  }

  double _niceCeiling(double value) {
    final double exponent = math.pow(10, (math.log(value) / math.ln10).floor()).toDouble();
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
            borderRadius: BorderRadius.circular(3),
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
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _toggleItem(
            icon: Icons.bar_chart_rounded,
            tooltip: 'Grouped Bar Chart',
            active: mode == _ChartDisplayMode.bars,
            onTap: () => onChanged(_ChartDisplayMode.bars),
          ),
          _toggleItem(
            icon: Icons.show_chart_rounded,
            tooltip: 'Trend Area Chart',
            active: mode == _ChartDisplayMode.area,
            onTap: () => onChanged(_ChartDisplayMode.area),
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
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: active ? AppColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: AppColors.secondary.withValues(alpha: 0.06),
                      blurRadius: 4,
                    ),
                  ]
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
  final Color color;

  const _MiniSummaryItem({
    required this.label,
    required this.value,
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
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: 2),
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

