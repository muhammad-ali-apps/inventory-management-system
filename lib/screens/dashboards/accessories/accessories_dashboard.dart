import 'package:flutter/material.dart';
import '../../../models/dashboard_models.dart';
import '../../../models/product_model.dart';
import '../../../models/sale_model.dart';
import '../../../utils/accounting_display_utils.dart';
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
/// Layout Order:
/// 1. Dashboard Header, Quick Actions & Date Range Selector
/// 2. Four KPI Cards in One Row
/// 3. Sales & Purchase Performance (Full-width)
/// 4. Low Stock Alerts (Full-width)
/// 5. Top-Selling Products + Brand Performance (Balanced two-column row)
/// 6. Category-wise Stock (Full-width)
/// 7. Recent Transactions (Full-width)
/// 8. Customer Outstanding Balances (Full-width)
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
  final VoidCallback? onAssignBrand;
  final VoidCallback? onAssignCategory;
  final ValueChanged<String>? onOpenCategory;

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
    this.onAssignBrand,
    this.onAssignCategory,
    this.onOpenCategory,
  });

  @override
  Widget build(BuildContext context) {
    final int alertTotal = data.lowStockCount + data.outOfStockCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Dashboard Header, Quick Actions & Date Range Selector
        DashboardToolbar(
          title: 'Accessories Dashboard',
          subtitle:
              'Monitor sales, inventory, brand performance and customer balances.',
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
              label: 'Add Product',
              icon: Icons.add_box_outlined,
              onPressed: onAddProduct,
            ),
            DashboardQuickAction(
              label: 'New Purchase',
              icon: Icons.shopping_bag_outlined,
              onPressed: onAddPurchase,
            ),
            DashboardQuickAction(
              label: 'Customer Balances',
              icon: Icons.people_outline_rounded,
              onPressed: onOpenCustomers,
            ),
          ],
        ),

        const SizedBox(height: 16),

        if (data.hasSalesAccountingWarnings) ...[
          _buildAccountingWarningBanner(),
          const SizedBox(height: 14),
        ],

        // 2. Four Compact KPI Cards in One Desktop Row
        _buildKpiRow(alertTotal),

        const SizedBox(height: 16),

        // 3. Sales & Purchase Performance (Full-width)
        SalesPurchaseChart(
          buckets: data.chartBuckets,
          rangeDescription: data.rangeDescription,
          totalSales: data.periodSales,
          totalSalesVerifiedBasis: data.periodSalesVerifiedBasis,
          incompleteSalesCount: data.periodIncompleteRevenueCount,
          totalNetPurchases: data.periodNetPurchases,
          totalSalesProfit: data.periodSalesProfit,
          totalSalesProfitVerifiedBasis: data.periodSalesProfitVerifiedBasis,
          incompleteProfitCount: data.periodIncompleteProfitCount,
        ),

        const SizedBox(height: 16),

        // 4. Low Stock Alerts
        StockAlertsCard(
          allAlertProducts: data.allAlertProducts,
          outOfStockProducts: data.outOfStockProducts,
          lowStockOnlyProducts: data.lowStockOnlyProducts,
          onRestock: onRestockProduct,
          onViewAll: () => onNavigate('/low_stocks'),
        ),

        const SizedBox(height: 16),

        // 5. Top-Selling Products + Brand Performance (Balanced equal-height row)
        LayoutBuilder(
          builder: (context, constraints) {
            final bool sideBySide = constraints.maxWidth >= 760;

            final topProducts = TopSellingProductsCard(
              title: 'Top-Selling Products',
              products: data.topSellingProducts,
              rangeDescription: data.rangeDescription,
              onViewProducts: () => onNavigate('/products'),
              expandBody: sideBySide,
            );
            final brandPerformance = AccessoriesBrandPerformanceCard(
              brands: data.brandPerformance,
              rangeDescription: data.rangeDescription,
              onViewBrands: () => onNavigate('/products'),
              onAssignBrands: onAssignBrand ?? () => onNavigate('/products'),
              expandBody: sideBySide,
            );

            if (sideBySide) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: topProducts),
                    const SizedBox(width: 16),
                    Expanded(child: brandPerformance),
                  ],
                ),
              );
            }
            return Column(
              children: [
                topProducts,
                const SizedBox(height: 16),
                brandPerformance,
              ],
            );
          },
        ),

        const SizedBox(height: 16),

        // 6. Category-wise Stock (Full-width below Top-Selling & Brand Performance)
        AccessoriesCategoryStockCard(
          categories: data.categoryStock,
          onOpenCatalog: () => onNavigate('/products'),
          onCategoryTap: (categoryName) {
            if (onOpenCategory != null) {
              onOpenCategory!(categoryName);
            } else {
              onNavigate('/products');
            }
          },
          onAssignCategory: onAssignCategory ?? () => onNavigate('/products'),
        ),

        const SizedBox(height: 16),

        // 7. Recent Transactions (Full-width)
        RecentTransactionsCard(
          transactions: data.recentTransactions,
          onPrintInvoice: onPrintInvoice,
          onViewAllSales: () => onNavigate('/sales'),
          onViewAllPurchases: () => onNavigate('/purchases'),
        ),

        const SizedBox(height: 16),

        // 8. Customer Outstanding Balances (Full-width)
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

  Widget _buildAccountingWarningBanner() {
    final periodSummary = AccountingDisplayUtils.buildPeriodWarningSummary(
      data.periodSalesAccounting.hasWarnings ||
              !data.periodSalesAccounting.isRevenueComplete ||
              !data.periodSalesAccounting.isProfitComplete
          ? data.periodSalesAccounting
          : data.todaySalesAccounting,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 18,
            color: AppColors.warning,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              periodSummary,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiRow(int alertTotal) {
    final bool todaySalesIncomplete = data.todaySales == null;
    final bool todayProfitIncomplete = data.todaySalesProfit == null;

    final String todayValue = todaySalesIncomplete
        ? AccountingDisplayUtils.incompleteLabel
        : DashboardFormatters.currency(data.todaySales!);

    final String todaySubtitle;
    if (todaySalesIncomplete) {
      todaySubtitle = AccountingDisplayUtils.verifiedBasisCurrencyNote(
        data.todaySalesVerifiedBasis,
        data.todayIncompleteRevenueCount,
      );
    } else if (todayProfitIncomplete) {
      todaySubtitle =
          '${data.todaySalesCount} sale${data.todaySalesCount == 1 ? '' : 's'} today • Gross Profit: Incomplete (${data.todayIncompleteProfitCount})';
    } else {
      todaySubtitle =
          '${data.todaySalesCount} sale${data.todaySalesCount == 1 ? '' : 's'} today • Gross Profit: ${DashboardFormatters.currency(data.todaySalesProfit!)}';
    }

    final cards = [
      DashboardKpiCard(
        title: "Today's Net Sales",
        value: todayValue,
        subtitle: todaySubtitle,
        icon: Icons.payments_outlined,
        accentColor: todaySalesIncomplete
            ? AppColors.warning
            : AppColors.primary,
        iconBgColor: todaySalesIncomplete
            ? AppColors.warningLight
            : AppColors.primaryLight,
        valueColor: todaySalesIncomplete ? AppColors.warning : null,
        showWarningIcon: todaySalesIncomplete,
        badgeText: (!todaySalesIncomplete && todayProfitIncomplete)
            ? 'Profit Incomplete'
            : null,
        onTap: () => onNavigate('/sales'),
      ),
      DashboardKpiCard(
        title: 'Total Products',
        value: '${data.totalProducts}',
        subtitle:
            '${data.inStockCount} healthy • ${data.totalStockUnits} unit${data.totalStockUnits == 1 ? '' : 's'} available',
        icon: Icons.devices_other_outlined,
        accentColor: AppColors.secondary,
        iconBgColor: AppColors.surfaceSubtle,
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
        onTap: () => onNavigate('/low_stocks'),
      ),
      DashboardKpiCard(
        title: 'Inventory Value',
        value: DashboardFormatters.currency(data.inventoryCostValue),
        subtitle: 'Estimated purchase cost of available inventory',
        icon: Icons.account_balance_wallet_outlined,
        accentColor: AppColors.success,
        iconBgColor: AppColors.successLight,
        onTap: () => onNavigate('/products'),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 760) {
          return Row(
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                Expanded(child: cards[i]),
                if (i < cards.length - 1) const SizedBox(width: 14),
              ],
            ],
          );
        }
        if (constraints.maxWidth >= 500) {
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
