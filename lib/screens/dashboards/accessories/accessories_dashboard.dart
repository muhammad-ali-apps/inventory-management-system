import 'package:flutter/material.dart';
import '../../../models/dashboard_models.dart';
import '../../../models/product_model.dart';
import '../../../models/sale_model.dart';
import '../../../utils/constants.dart';
import '../../../widgets/dashboard/accessories/accessories_widgets.dart';
import '../../../widgets/dashboard/common/dashboard_toolbar.dart';
import '../../../widgets/dashboard/dashboard_kpi_card.dart';
import '../../../widgets/dashboard/outstanding_balances_card.dart';
import '../../../widgets/dashboard/recent_transactions_card.dart';
import '../../../widgets/dashboard/sales_purchase_chart.dart';
import '../../../widgets/dashboard/stock_alerts_card.dart';
import '../../../widgets/dashboard/top_selling_products_card.dart';

/// Mobile & Laptop Accessories Shop Dashboard.
///
/// KPI Cards (1 row on desktop):
/// 1. Today's Sales
/// 2. Total Products
/// 3. Low Stock
/// 4. Inventory Value (purchase-cost valuation of current stock)
///
/// Widgets (in exact required order):
/// 1. Sales & Purchase Performance
/// 2. Low Stock Alerts
/// 3. Top-Selling Accessories
/// 4. Brand Performance
/// 5. Category-wise Stock
/// 6. Recent Transactions
/// 7. Customer Outstanding Balances
class AccessoriesDashboard extends StatelessWidget {
  final DashboardViewData data;
  final DashboardDatePreset selectedPreset;
  final ValueChanged<DashboardDatePreset> onPresetSelected;
  final VoidCallback onPickCustomRange;
  final VoidCallback onNewSale;
  final VoidCallback onAddProduct;
  final VoidCallback onAddPurchase;
  final VoidCallback onOpenCustomers;
  final ValueChanged<Product> onRestockProduct;
  final ValueChanged<Sale> onPrintInvoice;
  final ValueChanged<String> onNavigate;

  const AccessoriesDashboard({
    super.key,
    required this.data,
    required this.selectedPreset,
    required this.onPresetSelected,
    required this.onPickCustomRange,
    required this.onNewSale,
    required this.onAddProduct,
    required this.onAddPurchase,
    required this.onOpenCustomers,
    required this.onRestockProduct,
    required this.onPrintInvoice,
    required this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final int alertTotal = data.lowStockCount + data.outOfStockCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Compact ERP Toolbar with Date Range & Quick Actions
        DashboardToolbar(
          title: 'Mobile & Laptop Accessories Dashboard',
          subtitle:
              'Daily sales, stock alerts, brand & category performance, and customer balances',
          selectedPreset: selectedPreset,
          rangeDescription: data.rangeDescription,
          onPresetSelected: onPresetSelected,
          onPickCustomRange: onPickCustomRange,
          quickActions: [
            DashboardQuickAction(
              label: 'New Sale',
              icon: Icons.point_of_sale_rounded,
              onPressed: onNewSale,
              isPrimary: true,
            ),
            DashboardQuickAction(
              label: 'Add Accessory',
              icon: Icons.add_box_outlined,
              onPressed: onAddProduct,
            ),
            DashboardQuickAction(
              label: 'Purchases',
              icon: Icons.shopping_bag_outlined,
              onPressed: onAddPurchase,
            ),
            DashboardQuickAction(
              label: 'Udhaar Khata',
              icon: Icons.people_outline_rounded,
              onPressed: onOpenCustomers,
            ),
          ],
        ),

        const SizedBox(height: 16),

        // Four Compact KPI Cards in One Desktop Row
        _buildKpiRow(alertTotal),

        const SizedBox(height: 16),

        // Widgets 1 & 2: Sales & Purchase Performance + Low Stock Alerts
        LayoutBuilder(
          builder: (context, constraints) {
            final salesPurchaseChart = SalesPurchaseChart(
              buckets: data.chartBuckets,
              rangeDescription: data.rangeDescription,
              totalSales: data.periodSales,
              totalNetPurchases: data.periodNetPurchases,
              totalSalesProfit: data.periodSalesProfit,
            );
            final lowStockAlerts = StockAlertsCard(
              allAlertProducts: data.allAlertProducts,
              outOfStockProducts: data.outOfStockProducts,
              lowStockOnlyProducts: data.lowStockOnlyProducts,
              onRestock: onRestockProduct,
              onViewAll: () => onNavigate('/low_stocks'),
            );

            if (constraints.maxWidth >= 1060) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 7, child: salesPurchaseChart),
                  const SizedBox(width: 16),
                  Expanded(flex: 4, child: lowStockAlerts),
                ],
              );
            }
            return Column(
              children: [
                salesPurchaseChart,
                const SizedBox(height: 16),
                lowStockAlerts,
              ],
            );
          },
        ),

        const SizedBox(height: 16),

        // Widgets 3 & 4: Top-Selling Accessories + Brand Performance
        LayoutBuilder(
          builder: (context, constraints) {
            final topAccessories = TopSellingProductsCard(
              title: 'Top-Selling Accessories',
              products: data.topSellingProducts,
              rangeDescription: data.rangeDescription,
              onViewProducts: () => onNavigate('/products'),
            );
            final brandPerformance = AccessoriesBrandPerformanceCard(
              brands: data.brandPerformance,
              rangeDescription: data.rangeDescription,
              onViewProducts: () => onNavigate('/products'),
            );

            if (constraints.maxWidth >= 960) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: topAccessories),
                  const SizedBox(width: 16),
                  Expanded(child: brandPerformance),
                ],
              );
            }
            return Column(
              children: [
                topAccessories,
                const SizedBox(height: 16),
                brandPerformance,
              ],
            );
          },
        ),

        const SizedBox(height: 16),

        // Widget 5: Category-wise Stock
        AccessoriesCategoryStockCard(
          categories: data.categoryStock,
          onOpenCatalog: () => onNavigate('/products'),
        ),

        const SizedBox(height: 16),

        // Widget 6: Recent Transactions
        RecentTransactionsCard(
          transactions: data.recentTransactions,
          onPrintInvoice: onPrintInvoice,
          onViewAllSales: () => onNavigate('/sales'),
          onViewAllPurchases: () => onNavigate('/purchases'),
        ),

        const SizedBox(height: 16),

        // Widget 7: Customer Outstanding Balances
        OutstandingBalancesCard(
          totalReceivables: data.totalReceivables,
          totalPayables: data.totalPayables,
          receivableCustomers: data.receivableCustomers,
          payableSuppliers: data.payableSuppliers,
          onOpenCustomers: () => onNavigate('/customers'),
          onOpenPurchases: () => onNavigate('/purchases'),
        ),
      ],
    );
  }

  Widget _buildKpiRow(int alertTotal) {
    final cards = [
      DashboardKpiCard(
        title: "Today's Sales",
        value: DashboardFormatters.currency(data.todaySales),
        subtitle:
            '${data.todaySalesCount} order${data.todaySalesCount == 1 ? '' : 's'} today • Profit: ${DashboardFormatters.currency(data.todaySalesProfit)}',
        icon: Icons.payments_outlined,
        accentColor: AppColors.primary,
        iconBgColor: AppColors.primaryLight,
        badgeText: 'Today',
        onTap: () => onNavigate('/sales'),
      ),
      DashboardKpiCard(
        title: 'Total Products',
        value: '${data.totalProducts}',
        subtitle:
            '${data.inStockCount} healthy • ${data.totalStockUnits} units in stock',
        icon: Icons.devices_other_outlined,
        accentColor: AppColors.secondary,
        iconBgColor: AppColors.surfaceSubtle,
        badgeText: 'Current Stock',
        onTap: () => onNavigate('/products'),
      ),
      DashboardKpiCard(
        title: 'Low Stock',
        value: '$alertTotal',
        subtitle:
            '${data.outOfStockCount} out of stock • ${data.lowStockCount} below minimum',
        icon: Icons.warning_amber_rounded,
        accentColor: alertTotal > 0 ? AppColors.danger : AppColors.success,
        iconBgColor:
            alertTotal > 0 ? AppColors.dangerLight : AppColors.successLight,
        badgeText: alertTotal > 0 ? 'Reorder Needed' : 'Healthy',
        onTap: () => onNavigate('/low_stocks'),
      ),
      DashboardKpiCard(
        title: 'Inventory Value',
        value: DashboardFormatters.currency(data.inventoryCostValue),
        subtitle:
            'Purchase-cost stock value • ${data.categoryStock.length} categories',
        icon: Icons.account_balance_wallet_outlined,
        accentColor: AppColors.success,
        iconBgColor: AppColors.successLight,
        badgeText: 'Cost Valuation',
        onTap: () => onNavigate('/products'),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1040) {
          return Row(
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                Expanded(child: cards[i]),
                if (i < cards.length - 1) const SizedBox(width: 14),
              ],
            ],
          );
        }
        if (constraints.maxWidth >= 600) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: cards[0]),
                  const SizedBox(width: 14),
                  Expanded(child: cards[1]),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: cards[2]),
                  const SizedBox(width: 14),
                  Expanded(child: cards[3]),
                ],
              ),
            ],
          );
        }
        return Column(
          children: [
            for (int i = 0; i < cards.length; i++) ...[
              cards[i],
              if (i < cards.length - 1) const SizedBox(height: 12),
            ],
          ],
        );
      },
    );
  }
}
