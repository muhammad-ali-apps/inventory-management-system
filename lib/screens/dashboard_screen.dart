import 'package:flutter/material.dart';
import '../database/product_repository.dart';
import '../database/investment_repository.dart';
import '../database/sale_repository.dart';
import '../database/customer_repository.dart';
import '../database/supplier_repository.dart';
import '../models/sale_model.dart';
import '../models/product_model.dart';
import '../services/invoice_service.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';
import '../widgets/shop_settings_dialog.dart';
import '../widgets/product_form_dialog.dart';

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
  final CustomerRepository _customerRepo = CustomerRepository();
  final SupplierRepository _supplierRepo = SupplierRepository();
  final InvoiceService _invoiceService = InvoiceService();

  // Statistics
  int _totalProducts = 0;
  int _lowStockCount = 0;
  int _outOfStockCount = 0;
  double _todaySalesAmount = 0;
  int _todayOrdersCount = 0;
  double _inventoryCostValue = 0;
  double _inventoryRetailValue = 0;
  double _totalUdhaarBalance = 0;
  double _totalSupplierPayable = 0;

  double _totalInvestment = 0;
  double _totalSales = 0;
  double _monthlySales = 0;
  double _monthlyProfit = 0;
  double _totalProfit = 0;
  List<Sale> _recentSales = [];
  List<Product> _lowStockProducts = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    setState(() => _isLoading = true);
    try {
      final products = await _productRepo.getAllProducts();
      final lowStock = await _productRepo.getLowStockProducts();
      final outOfStock = products.where((p) => p.currentQuantity <= 0).toList();
      final totalInv = await _investmentRepo.getTotalInvestment();
      final totalProfitFromSales = await _saleRepo.getTotalProfit();
      final totalSalesRevenue = await _saleRepo.getTotalSales();
      final inventoryCost = await _productRepo.getTotalStockValue();
      final inventoryRetail = await _productRepo.getTotalRetailValue();
      final todayStats = await _saleRepo.getTodaySalesStats();
      final udhaar = await _customerRepo.getTotalUdhaarBalance();
      final supplierPayable = await _supplierRepo.getTotalSupplierBalance();

      final now = DateTime.now();
      final monthlySales = await _saleRepo.getMonthlyTotalSales(now.year, now.month);
      final monthlySalesList = await _saleRepo.getMonthlySales(now.year, now.month);
      double monthlyProfitFromSales = 0;
      for (var sale in monthlySalesList) {
        monthlyProfitFromSales += sale.profit;
      }

      final allSales = await _saleRepo.getAllSales();
      final recentSales = allSales.take(6).toList();

      if (mounted) {
        setState(() {
          _totalProducts = products.length;
          _lowStockCount = lowStock.length;
          _outOfStockCount = outOfStock.length;
          _lowStockProducts = lowStock.take(5).toList();
          _todaySalesAmount = (todayStats['total'] as num?)?.toDouble() ?? 0.0;
          _todayOrdersCount = (todayStats['count'] as num?)?.toInt() ?? 0;
          _inventoryCostValue = inventoryCost;
          _inventoryRetailValue = inventoryRetail;
          _totalUdhaarBalance = udhaar;
          _totalSupplierPayable = supplierPayable;
          _totalInvestment = totalInv;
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

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      title: 'Executive POS & Inventory Dashboard',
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
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : RefreshIndicator(
              onRefresh: _loadDashboardData,
              color: AppColors.primary,
              child: SingleChildScrollView(
                physics: AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Hero Welcome Banner
                    _buildHeroWelcomeBanner(),

                    SizedBox(height: 14),

                    // Primary KPI Cards Grid (Today's Sales, Inventory Cost, Net Profit, Low Stock)
                    _buildKpiMetricsGrid(),

                    SizedBox(height: 16),

                    // Secondary Quick Row: Udhaar & Supplier Payables
                    _buildCreditPayableRow(),

                    SizedBox(height: 16),

                    // Responsive 2-Column Section: Recent Sales + Low Stock Restock Quick List
                    LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth >= 760) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 6, child: _buildRecentSalesCard()),
                              SizedBox(width: 16),
                              Expanded(flex: 4, child: _buildLowStockAlertsCard()),
                            ],
                          );
                        } else {
                          return Column(
                            children: [
                              _buildRecentSalesCard(),
                              SizedBox(height: 14),
                              _buildLowStockAlertsCard(),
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

  Widget _buildHeroWelcomeBanner() {
    final now = DateTime.now();
    final hour = now.hour;
    final greeting = hour < 12 ? "Good Morning" : (hour < 17 ? "Good Afternoon" : "Good Evening");
    final profile = ShopProfileService();

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        return Container(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(color: Color(0xFF0F172A).withOpacity(0.08), blurRadius: 10, offset: Offset(0, 3)),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 760;

              if (isWide) {
                return Row(
                  children: [
                    profile.buildLogoWidget(size: 44, borderRadius: 10),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text('$greeting, ', style: TextStyle(color: Colors.white70, fontSize: 14)),
                              Flexible(
                                child: Text(
                                  profile.shopName,
                                  style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            profile.shopTagline.isNotEmpty ? profile.shopTagline : 'Advanced POS & Inventory Management System',
                            style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    _buildQuickActionButtons(),
                  ],
                );
              } else {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        profile.buildLogoWidget(size: 38, borderRadius: 8),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(profile.shopName, style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
                              Text(profile.shopTagline, style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 12),
                    Divider(color: Colors.white12, height: 1),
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

  Widget _buildQuickActionButtons() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ElevatedButton.icon(
          onPressed: () => Navigator.pushNamed(context, '/add_sale').then((_) => _loadDashboardData()),
          icon: Icon(Icons.point_of_sale_rounded, size: 16),
          label: Text('POS Counter'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            textStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => ProductFormDialog.show(context, onSaved: _loadDashboardData),
          icon: Icon(Icons.add_box_rounded, size: 16, color: Colors.white),
          label: Text('Add Product', style: TextStyle(color: Colors.white, fontSize: 12)),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: Colors.white24),
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.pushNamed(context, '/purchases').then((_) => _loadDashboardData()),
          icon: Icon(Icons.shopping_cart_checkout_rounded, size: 16, color: Colors.white),
          label: Text('Purchases', style: TextStyle(color: Colors.white, fontSize: 12)),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: Colors.white24),
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.pushNamed(context, '/customers').then((_) => _loadDashboardData()),
          icon: Icon(Icons.people_rounded, size: 16, color: Colors.white),
          label: Text('Udhaar Khata', style: TextStyle(color: Colors.white, fontSize: 12)),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: Colors.white24),
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
      ],
    );
  }

  Widget _buildKpiMetricsGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        int crossAxisCount = constraints.maxWidth >= 760 ? 4 : 2;
        double aspectRatio = constraints.maxWidth >= 760 ? 2.1 : 2.0;

        return GridView.count(
          crossAxisCount: crossAxisCount,
          shrinkWrap: true,
          physics: NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: aspectRatio,
          children: [
            _buildKpiCard(
              title: "Today's Sales",
              value: 'Rs ${_todaySalesAmount.toStringAsFixed(0)}',
              subtitle: '$_todayOrdersCount order(s) placed today',
              icon: Icons.payments_rounded,
              color: AppColors.primary,
              onTap: () => Navigator.pushNamed(context, '/sales'),
            ),
            _buildKpiCard(
              title: 'Inventory Cost Value',
              value: 'Rs ${_inventoryCostValue.toStringAsFixed(0)}',
              subtitle: 'Retail: Rs ${_inventoryRetailValue.toStringAsFixed(0)}',
              icon: Icons.account_balance_wallet_rounded,
              color: Color(0xFF0284C7),
              onTap: () => Navigator.pushNamed(context, '/products'),
            ),
            _buildKpiCard(
              title: 'Net Estimated Profit',
              value: 'Rs ${_totalProfit.toStringAsFixed(0)}',
              subtitle: 'Month: Rs ${_monthlyProfit.toStringAsFixed(0)}',
              icon: Icons.trending_up_rounded,
              color: _totalProfit >= 0 ? AppColors.success : AppColors.danger,
              onTap: () => Navigator.pushNamed(context, '/reports'),
            ),
            _buildKpiCard(
              title: 'Low Stock Alerts',
              value: '$_lowStockCount',
              subtitle: _lowStockCount > 0 ? 'Requires stock reorder' : 'All stock healthy',
              icon: Icons.warning_amber_rounded,
              color: _lowStockCount > 0 ? AppColors.danger : AppColors.success,
              onTap: () => Navigator.pushNamed(context, '/low_stocks'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCreditPayableRow() {
    return Container(
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => Navigator.pushNamed(context, '/customers'),
              child: Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.dangerLight, borderRadius: BorderRadius.circular(8)),
                    child: Icon(Icons.people_alt_rounded, color: AppColors.danger, size: 20),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Customer Udhaar Balance (Receivable)', style: TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                        Text('Rs ${_totalUdhaarBalance.toStringAsFixed(2)}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.danger)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(width: 1, height: 36, color: AppColors.cardBorder),
          SizedBox(width: 14),
          Expanded(
            child: InkWell(
              onTap: () => Navigator.pushNamed(context, '/purchases'),
              child: Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(8)),
                    child: Icon(Icons.business_rounded, color: AppColors.warning, size: 20),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Supplier Balances (Payable)', style: TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                        Text('Rs ${_totalSupplierPayable.toStringAsFixed(2)}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFFB45309))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                Container(
                  padding: EdgeInsets.all(6),
                  decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(6)),
                  child: Icon(icon, color: color, size: 16),
                ),
              ],
            ),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(subtitle, style: TextStyle(fontSize: 10, color: AppColors.textMuted), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentSalesCard() {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('RECENT SALES & INVOICES', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppColors.textSecondary, letterSpacing: 0.8)),
              TextButton(
                onPressed: () => Navigator.pushNamed(context, '/sales'),
                child: Text('View All Sales', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          SizedBox(height: 8),
          _recentSales.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: Text('No sales recorded yet. Click POS Counter to make a sale.', style: TextStyle(color: AppColors.textMuted))),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: NeverScrollableScrollPhysics(),
                  itemCount: _recentSales.length,
                  separatorBuilder: (_, __) => Divider(height: 10, color: AppColors.cardBorder),
                  itemBuilder: (context, idx) {
                    final s = _recentSales[idx];
                    return Row(
                      children: [
                        Container(
                          padding: EdgeInsets.all(8),
                          decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(8)),
                          child: Icon(Icons.receipt_rounded, color: AppColors.primary, size: 18),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.productName, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text('${s.customerName ?? "Walk-in"} • Mode: ${s.paymentMethod}', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('Rs ${s.totalAmount.toStringAsFixed(0)}', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primary)),
                            Text('+Rs ${s.profit.toStringAsFixed(0)} profit', style: TextStyle(fontSize: 10, color: AppColors.success, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        SizedBox(width: 8),
                        IconButton(
                          icon: Icon(Icons.print_rounded, size: 18, color: AppColors.textMuted),
                          onPressed: () => _invoiceService.openInvoicePreview(context, s),
                        ),
                      ],
                    );
                  },
                ),
        ],
      ),
    );
  }

  Widget _buildLowStockAlertsCard() {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('LOW STOCK WARNINGS', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppColors.textSecondary, letterSpacing: 0.8)),
              TextButton(
                onPressed: () => Navigator.pushNamed(context, '/low_stocks'),
                child: Text('View Alerts', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          SizedBox(height: 8),
          _lowStockProducts.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(Icons.check_circle_rounded, color: AppColors.success, size: 36),
                        SizedBox(height: 6),
                        Text('All stock quantities are optimal!', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: NeverScrollableScrollPhysics(),
                  itemCount: _lowStockProducts.length,
                  separatorBuilder: (_, __) => Divider(height: 10, color: AppColors.cardBorder),
                  itemBuilder: (context, idx) {
                    final p = _lowStockProducts[idx];
                    final isOut = p.currentQuantity <= 0;
                    return Row(
                      children: [
                        Container(
                          padding: EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isOut ? AppColors.dangerLight : AppColors.warningLight,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            isOut ? Icons.error_outline_rounded : Icons.warning_amber_rounded,
                            color: isOut ? AppColors.danger : AppColors.warning,
                            size: 18,
                          ),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.name, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text('Stock: ${p.currentQuantity} / Min: ${p.minStockLevel}', style: TextStyle(fontSize: 11, color: isOut ? AppColors.danger : AppColors.warning, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                        ElevatedButton(
                          onPressed: () {
                            ProductFormDialog.show(context, product: p, onSaved: _loadDashboardData);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            textStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                          child: Text('Restock'),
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
