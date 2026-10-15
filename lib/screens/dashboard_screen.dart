import 'package:flutter/material.dart';
import '../database/product_repository.dart';
import '../database/investment_repository.dart';
import '../database/sale_repository.dart';
import '../models/sale_model.dart';
import '../services/invoice_service.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';
import '../widgets/shop_settings_dialog.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({Key? key}) : super(key: key);

  @override
  _DashboardScreenState createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // Repositories
  final ProductRepository _productRepo = ProductRepository();
  final InvestmentRepository _investmentRepo = InvestmentRepository();
  final SaleRepository _saleRepo = SaleRepository();
  final InvoiceService _invoiceService = InvoiceService();

  // Statistics
  int _totalProducts = 0;
  int _lowStockCount = 0;
  int _outOfStockCount = 0;
  double _totalInvestment = 0;
  double _productInvestment = 0;
  double _otherInvestment = 0;
  double _totalSales = 0;
  double _monthlySales = 0;
  double _monthlyProfit = 0;
  double _totalProfit = 0;
  List<Sale> _recentSales = [];
  bool _isLoading = true;

  final List<String> _businessTips = [
    "Keep popular mobile models and essential accessories consistently stocked.",
    "Issue printed invoices for every sale to build trust and warranty tracking.",
    "Monitor low stock alerts regularly to prevent losing sales opportunities.",
    "Analyze monthly profit margins to identify your most profitable categories.",
    "Track repair and service investments separately from device purchases.",
    "Prompt customer phone numbers on invoices for easy warranty reference.",
  ];

  String _currentTip = "";

  @override
  void initState() {
    super.initState();
    _currentTip = _businessTips[DateTime.now().second % _businessTips.length];
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    setState(() => _isLoading = true);
    try {
      final products = await _productRepo.getAllProducts();
      final lowStock = await _productRepo.getLowStockProducts();
      final outOfStock = products.where((p) => p.currentQuantity <= 0).toList();
      final totalInv = await _investmentRepo.getTotalInvestment();
      final productInv = await _investmentRepo.getProductInvestmentTotal();
      final otherInv = await _investmentRepo.getOtherInvestmentTotal();
      final totalProfitFromSales = await _saleRepo.getTotalProfit();
      final totalSalesRevenue = await _saleRepo.getTotalSales();

      final now = DateTime.now();
      final monthlySales = await _saleRepo.getMonthlyTotalSales(now.year, now.month);
      final monthlySalesList = await _saleRepo.getMonthlySales(now.year, now.month);
      double monthlyProfitFromSales = 0;
      for (var sale in monthlySalesList) {
        monthlyProfitFromSales += sale.profit;
      }

      final allSales = await _saleRepo.getAllSales();
      final recentSales = allSales.take(5).toList();

      if (mounted) {
        setState(() {
          _totalProducts = products.length;
          _lowStockCount = lowStock.length;
          _outOfStockCount = outOfStock.length;
          _totalInvestment = totalInv;
          _productInvestment = productInv;
          _otherInvestment = otherInv;
          _totalSales = totalSalesRevenue;
          _monthlySales = monthlySales;
          _monthlyProfit = monthlyProfitFromSales;
          _totalProfit = totalProfitFromSales;
          _recentSales = recentSales;
          _isLoading = false;
        });
      }
    } catch (e) {
      print("❌ Error loading dashboard data: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _refreshTip() {
    setState(() {
      _currentTip = _businessTips[(DateTime.now().millisecond) % _businessTips.length];
    });
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      title: 'Executive Dashboard',
      currentRoute: '/',
      actions: [
        IconButton(
          icon: Icon(Icons.storefront_rounded),
          tooltip: 'Store & Logo Settings',
          onPressed: () => ShopSettingsDialog.show(context),
        ),
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh Data',
          onPressed: _loadDashboardData,
        ),
        SizedBox(width: 8),
      ],
      body: _isLoading
          ? Center(
              child: CircularProgressIndicator(
                color: AppColors.primary,
              ),
            )
          : RefreshIndicator(
              onRefresh: _loadDashboardData,
              color: AppColors.primary,
              child: SingleChildScrollView(
                physics: AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Modern Welcome & Quick Action Header (Compact & Aligned)
                    _buildHeroWelcomeBanner(),

                    SizedBox(height: 14),

                    // Primary KPI Cards Grid (Compact & Aligned)
                    _buildKpiMetricsGrid(),

                    SizedBox(height: 16),

                    // Responsive Grid/Row for Breakdowns & Recent Sales (breakpoint >= 720)
                    LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth >= 720) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Left: Recent Sales & Invoices
                              Expanded(
                                flex: 6,
                                child: _buildRecentSalesCard(),
                              ),
                              SizedBox(width: 16),
                              // Right: Financial & Stock Breakdown
                              Expanded(
                                flex: 4,
                                child: Column(
                                  children: [
                                    _buildFinancialBreakdownCard(),
                                    SizedBox(height: 14),
                                    _buildStockHealthCard(),
                                    SizedBox(height: 14),
                                    _buildBusinessInsightCard(),
                                  ],
                                ),
                              ),
                            ],
                          );
                        } else {
                          return Column(
                            children: [
                              _buildRecentSalesCard(),
                              SizedBox(height: 14),
                              _buildFinancialBreakdownCard(),
                              SizedBox(height: 14),
                              _buildStockHealthCard(),
                              SizedBox(height: 14),
                              _buildBusinessInsightCard(),
                            ],
                          );
                        }
                      },
                    ),

                    SizedBox(height: 24),
                  ],
                ),
              ),
            ),
    );
  }

  /// Modern Hero Banner with fast action buttons (Compact, Elegant, Aligned)
  Widget _buildHeroWelcomeBanner() {
    final now = DateTime.now();
    final hour = now.hour;
    final greeting = hour < 12
        ? "Good Morning"
        : (hour < 17 ? "Good Afternoon" : "Good Evening");
    final profile = ShopProfileService();

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        return Container(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xFF0F172A),
                Color(0xFF1E293B),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Color(0xFF0F172A).withOpacity(0.08),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 760;

              if (isWide) {
                // Wide Desktop Layout: Brand Info and Actions aligned on a single row
                return Row(
                  children: [
                    // Dynamic Store Logo
                    profile.buildLogoWidget(
                      size: 40,
                      borderRadius: 10,
                      shadow: BoxShadow(
                        color: AppColors.primary.withOpacity(0.35),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ),
                    SizedBox(width: 12),
                    // Store Name & Greeting
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(
                                '$greeting, ',
                                style: TextStyle(color: Colors.white70, fontSize: 13),
                              ),
                              Flexible(
                                child: Text(
                                  profile.shopName,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              SizedBox(width: 8),
                              InkWell(
                                onTap: () => ShopSettingsDialog.show(context),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.edit_note_rounded, size: 14, color: Colors.white70),
                                      SizedBox(width: 3),
                                      Text(
                                        'Edit Brand',
                                        style: TextStyle(color: Colors.white70, fontSize: 10),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 2),
                          Text(
                            profile.shopTagline.isNotEmpty
                                ? profile.shopTagline
                                : 'Inventory & Point of Sale Operations',
                            style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 12),
                    // Quick Action Buttons in line
                    _buildQuickActionButtons(),
                  ],
                );
              } else {
                // Compact Two-Row Layout for narrow screens
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        profile.buildLogoWidget(size: 36, borderRadius: 8),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '$greeting, ',
                                    style: TextStyle(color: Colors.white70, fontSize: 13),
                                  ),
                                  Flexible(
                                    child: Text(
                                      profile.shopName,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                profile.shopTagline,
                                style: TextStyle(color: AppColors.textMuted, fontSize: 10.5),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.tune_rounded, color: Colors.white70, size: 18),
                          tooltip: 'Edit Store Name & Logo',
                          onPressed: () => ShopSettingsDialog.show(context),
                        ),
                      ],
                    ),
                    SizedBox(height: 10),
                    Divider(color: Colors.white.withOpacity(0.08), height: 1),
                    SizedBox(height: 10),
                    _buildQuickActionButtons(),
                  ],
                );
              }
            },
          ),
        );
      },
    );
  }

  /// Compact Quick Action Buttons
  Widget _buildQuickActionButtons() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ElevatedButton.icon(
          onPressed: () => Navigator.pushNamed(context, '/add_sale').then((_) => _loadDashboardData()),
          icon: Icon(Icons.bolt_rounded, size: 15),
          label: Text('New Sale (POS)'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            textStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            visualDensity: VisualDensity.compact,
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.pushNamed(context, '/add_product').then((_) => _loadDashboardData()),
          icon: Icon(Icons.add_box_rounded, size: 15, color: Colors.white),
          label: Text('Add Product', style: TextStyle(color: Colors.white, fontSize: 12)),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: Colors.white24),
            padding: EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            visualDensity: VisualDensity.compact,
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.pushNamed(context, '/add_investment').then((_) => _loadDashboardData()),
          icon: Icon(Icons.post_add_rounded, size: 15, color: Colors.white),
          label: Text('Add Expense', style: TextStyle(color: Colors.white, fontSize: 12)),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: Colors.white24),
            padding: EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            visualDensity: VisualDensity.compact,
          ),
        ),
      ],
    );
  }

  /// Executive KPI Cards Grid (Compact, High-Density, Aligned)
  Widget _buildKpiMetricsGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        int crossAxisCount = constraints.maxWidth >= 760 ? 4 : 2;
        double aspectRatio = constraints.maxWidth >= 760 ? 2.15 : 2.25;

        return GridView.count(
          crossAxisCount: crossAxisCount,
          shrinkWrap: true,
          physics: NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: aspectRatio,
          children: [
            _buildKpiCard(
              title: 'Total Products',
              value: '$_totalProducts',
              subtitle: 'Active inventory units',
              icon: Icons.inventory_2_rounded,
              color: AppColors.primary,
              onTap: () => Navigator.pushNamed(context, '/products'),
            ),
            _buildKpiCard(
              title: 'Low Stock Alerts',
              value: '$_lowStockCount',
              subtitle: _lowStockCount > 0 ? 'Requires reorder' : 'Inventory healthy',
              icon: Icons.warning_amber_rounded,
              color: _lowStockCount > 0 ? AppColors.danger : AppColors.success,
              badge: _lowStockCount > 0 ? 'Action Needed' : 'Healthy',
              badgeColor: _lowStockCount > 0 ? AppColors.dangerLight : AppColors.successLight,
              badgeTextColor: _lowStockCount > 0 ? AppColors.danger : AppColors.success,
              onTap: () => Navigator.pushNamed(context, '/low_stocks'),
            ),
            _buildKpiCard(
              title: 'Total Investment',
              value: 'Rs ${_totalInvestment.toStringAsFixed(0)}',
              subtitle: 'Products & expenses',
              icon: Icons.account_balance_wallet_rounded,
              color: Color(0xFF0284C7),
              onTap: () => Navigator.pushNamed(context, '/investments'),
            ),
            _buildKpiCard(
              title: 'Net Profit',
              value: 'Rs ${_totalProfit.toStringAsFixed(0)}',
              subtitle: 'Month: Rs ${_monthlyProfit.toStringAsFixed(0)}',
              icon: Icons.trending_up_rounded,
              color: _totalProfit >= 0 ? AppColors.success : AppColors.danger,
              badge: 'Profit',
              badgeColor: AppColors.successLight,
              badgeTextColor: AppColors.success,
              onTap: () => Navigator.pushNamed(context, '/reports'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    String? badge,
    Color? badgeColor,
    Color? badgeTextColor,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.cardBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.02),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(icon, color: color, size: 16),
                ),
                if (badge != null)
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: badgeColor ?? color.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badge,
                      style: TextStyle(
                        color: badgeTextColor ?? color,
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 9.5,
                          color: AppColors.textMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Recent Sales Card with Instant Invoice Printing (Compact & Clean)
  Widget _buildRecentSalesCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.receipt_long_rounded, color: AppColors.primary, size: 16),
                ),
                SizedBox(width: 8),
                Text(
                  'Recent Sales & Invoices',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                Spacer(),
                TextButton.icon(
                  onPressed: () => Navigator.pushNamed(context, '/sales'),
                  icon: Icon(Icons.arrow_forward_rounded, size: 13),
                  label: Text('All Sales', style: TextStyle(fontSize: 11)),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                ),
              ],
            ),
          ),
          Divider(color: AppColors.cardBorder, height: 1),
          if (_recentSales.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 30, horizontal: 16),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.shopping_bag_outlined, size: 32, color: AppColors.textMuted),
                    SizedBox(height: 6),
                    Text(
                      'No sales recorded yet',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Create your first sale using New Sale (POS) button',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: NeverScrollableScrollPhysics(),
              itemCount: _recentSales.length,
              separatorBuilder: (context, index) => Divider(color: AppColors.cardBorder, height: 1),
              itemBuilder: (context, index) {
                final sale = _recentSales[index];
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Center(
                          child: Icon(
                            Icons.devices_other_rounded,
                            color: AppColors.primary,
                            size: 16,
                          ),
                        ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sale.productName,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            SizedBox(height: 1),
                            Text(
                              'Qty: ${sale.quantity} • ${sale.customerName ?? "Walk-in"} • ${_formatSaleDate(sale.saleDate)}',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: AppColors.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.primary,
                            ),
                          ),
                          Text(
                            '+Rs ${sale.profit.toStringAsFixed(2)} profit',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.success,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(width: 8),
                      // Compact Print / Preview Invoice Button
                      IconButton(
                        icon: Icon(Icons.print_rounded, size: 17, color: AppColors.primary),
                        tooltip: 'Print / View Invoice',
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.primaryLight,
                          padding: EdgeInsets.all(6),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () {
                          _invoiceService.openInvoicePreview(context, sale);
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  /// Financial Breakdown Card (Compact)
  Widget _buildFinancialBreakdownCard() {
    return Container(
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.pie_chart_outline_rounded, size: 16, color: AppColors.primary),
              SizedBox(width: 6),
              Text(
                'Financial & Revenue Summary',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          SizedBox(height: 10),
          _buildBreakdownRow('Product Purchases', 'Rs ${_productInvestment.toStringAsFixed(0)}', Icons.inventory_2_rounded, Colors.purple),
          SizedBox(height: 8),
          _buildBreakdownRow('Shop & Other Expenses', 'Rs ${_otherInvestment.toStringAsFixed(0)}', Icons.receipt_rounded, Colors.orange),
          SizedBox(height: 8),
          _buildBreakdownRow('Total Capital Invested', 'Rs ${_totalInvestment.toStringAsFixed(0)}', Icons.account_balance_wallet_rounded, Color(0xFF0284C7)),
          SizedBox(height: 8),
          Divider(color: AppColors.cardBorder, height: 1),
          SizedBox(height: 8),
          _buildBreakdownRow('Monthly Revenue', 'Rs ${_monthlySales.toStringAsFixed(0)}', Icons.calendar_today_rounded, AppColors.primary),
          SizedBox(height: 8),
          _buildBreakdownRow('Total Sales Revenue', 'Rs ${_totalSales.toStringAsFixed(0)}', Icons.payments_rounded, AppColors.success, isTotal: true),
        ],
      ),
    );
  }

  Widget _buildBreakdownRow(String label, String value, IconData icon, Color color, {bool isTotal = false}) {
    return Row(
      children: [
        Container(
          padding: EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(icon, color: color, size: 14),
        ),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.w500,
              color: isTotal ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }

  /// Stock Health Card (Compact)
  Widget _buildStockHealthCard() {
    return Container(
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.health_and_safety_rounded, size: 16, color: AppColors.success),
              SizedBox(width: 6),
              Text(
                'Stock Health Overview',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildStockIndicator('In Stock', '$_totalProducts', AppColors.success),
              _buildStockIndicator('Low Stock', '$_lowStockCount', AppColors.warning),
              _buildStockIndicator('Out of Stock', '$_outOfStockCount', AppColors.danger),
            ],
          ),
          SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pushNamed(context, '/low_stocks'),
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    side: BorderSide(color: AppColors.cardBorder),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text('Low Stock ($_lowStockCount)', style: TextStyle(fontSize: 11, color: AppColors.danger)),
                ),
              ),
              SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pushNamed(context, '/in_stocks'),
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    side: BorderSide(color: AppColors.cardBorder),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text('All In-Stock', style: TextStyle(fontSize: 11, color: AppColors.success)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStockIndicator(String title, String count, Color color) {
    return Column(
      children: [
        Text(
          count,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        SizedBox(height: 1),
        Text(
          title,
          style: TextStyle(
            fontSize: 10.5,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  /// Modern Business Tip Card (Compact with dynamic shop name)
  Widget _buildBusinessInsightCard() {
    final profile = ShopProfileService();

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        return Container(
          padding: EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.primary.withOpacity(0.2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.lightbulb_rounded, size: 16, color: AppColors.primary),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${profile.shopName} Tip',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryDark,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  InkWell(
                    onTap: _refreshTip,
                    child: Icon(Icons.refresh_rounded, size: 15, color: AppColors.primary),
                  ),
                ],
              ),
              SizedBox(height: 6),
              Text(
                _currentTip,
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.primaryDark,
                  height: 1.35,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatSaleDate(DateTime date) {
    return "${date.day}/${date.month} ${date.hour}:${date.minute.toString().padLeft(2, '0')}";
  }
}
