import 'package:flutter/material.dart';
import '../utils/constants.dart';
import '../services/shop_profile_service.dart';
import 'shop_settings_dialog.dart';

class AppSidebar extends StatelessWidget {
  final String currentRoute;
  final bool isPermanent;

  const AppSidebar({
    super.key,
    required this.currentRoute,
    this.isPermanent = false,
  });

  void _navigateTo(BuildContext context, String routeName) {
    if (isPermanent) {
      if (currentRoute == routeName) return;
      Navigator.pushReplacementNamed(context, routeName);
    } else {
      Navigator.pop(context); // Close drawer first
      if (currentRoute == routeName) return;
      if (routeName == '/') {
        Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
      } else {
        Navigator.pushNamed(context, routeName);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const double sidebarWidth = 272.0;
    final profile = ShopProfileService();

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        const String businessShortName = 'Accessories';
        return Container(
          width: sidebarWidth,
          height: double.infinity,
          decoration: BoxDecoration(
            color: AppColors.sidebarBg,
            boxShadow: isPermanent
                ? [
                    BoxShadow(
                      color: const Color(0xFF060E1A).withValues(alpha: 0.14),
                      blurRadius: 16,
                      offset: const Offset(2, 0),
                    ),
                  ]
                : null,
            border: isPermanent
                ? const Border(
                    right: BorderSide(
                      color: AppColors.sidebarDivider,
                      width: 1,
                    ),
                  )
                : null,
          ),
          child: SafeArea(
            child: Column(
              children: [
                // Brand Header with Live Store Name & Logo
                _buildBrandHeader(context, profile),

                const Divider(color: AppColors.sidebarDivider, height: 1),

                // Navigation Menu List
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 16,
                    ),
                    children: [
                      _buildSectionHeader('OVERVIEW'),
                      _buildNavItem(
                        context: context,
                        icon: Icons.grid_view_rounded,
                        title: 'Dashboard',
                        subtitle: 'Business Overview & KPIs',
                        route: '/',
                      ),

                      const SizedBox(height: 18),
                      _buildSectionHeader('OPERATIONS & SALES'),
                      _buildNavItem(
                        context: context,
                        icon: Icons.point_of_sale_rounded,
                        title: 'POS Counter',
                        subtitle: 'Fast Billing, Barcode & Cart',
                        route: '/add_sale',
                        isFeaturedAction: true,
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.inventory_2_outlined,
                        title: 'Products & Stock',
                        subtitle: 'Catalog, SKU & Barcodes',
                        route: '/products',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.receipt_long_outlined,
                        title: 'Sales & Invoices',
                        subtitle: 'Billing, Receipts & Returns',
                        route: '/sales',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.shopping_bag_outlined,
                        title: 'Purchases & Vendors',
                        subtitle: 'Stock Inward & Payables',
                        route: '/purchases',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.people_outline_rounded,
                        title: 'Customers & Udhaar',
                        subtitle: 'Khata, Vasooli & Balances',
                        route: '/customers',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.account_balance_wallet_outlined,
                        title: 'Investments & Expenses',
                        subtitle: 'Capital & Operating Costs',
                        route: '/investments',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.analytics_outlined,
                        title: 'Reports & Analytics',
                        subtitle: 'Profit, CSV & PDF Reports',
                        route: '/reports',
                      ),

                      const SizedBox(height: 18),
                      _buildSectionHeader('STOCK MONITORING'),
                      _buildNavItem(
                        context: context,
                        icon: Icons.warning_amber_rounded,
                        title: 'Low Stock Alerts',
                        subtitle: 'Reorder Attention List',
                        route: '/low_stocks',
                        badgeColor: AppColors.danger,
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.verified_outlined,
                        title: 'In-Stock Catalog',
                        subtitle: 'Healthy Inventory Items',
                        route: '/in_stocks',
                        badgeColor: AppColors.accent,
                      ),

                      const SizedBox(height: 18),
                      _buildSectionHeader('STORE SETTINGS'),
                      _buildActionItem(
                        context: context,
                        icon: Icons.storefront_outlined,
                        title: 'Store & Logo Settings',
                        subtitle: 'Name, Logo & Receipt Info',
                        onTap: () => ShopSettingsDialog.show(context),
                      ),
                    ],
                  ),
                ),

                const Divider(color: AppColors.sidebarDivider, height: 1),

                // Footer Status Info
                _buildFooter(context, businessShortName),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBrandHeader(BuildContext context, ShopProfileService profile) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 12, 18),
      child: Row(
        children: [
          profile.buildLogoWidget(
            size: 42,
            borderRadius: 11,
            shadow: BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  profile.shopName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    letterSpacing: 0.1,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: AppColors.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        profile.shopTagline.isNotEmpty
                            ? profile.shopTagline
                            : 'POS & Inventory',
                        style: const TextStyle(
                          color: AppColors.sidebarTextMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.tune_rounded,
              color: AppColors.sidebarTextMuted,
              size: 18,
            ),
            tooltip: 'Store & Logo Settings',
            splashRadius: 18,
            onPressed: () => ShopSettingsDialog.show(context),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 10, bottom: 8, top: 2),
      child: Text(
        title,
        style: TextStyle(
          color: AppColors.sidebarTextMuted.withValues(alpha: 0.7),
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.25,
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required String route,
    Color? badgeColor,
    bool isFeaturedAction = false,
  }) {
    final bool isActive = currentRoute == route;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _navigateTo(context, route),
          borderRadius: BorderRadius.circular(10),
          hoverColor: AppColors.sidebarHover,
          splashColor: AppColors.accent.withValues(alpha: 0.16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: isActive
                  ? AppColors.accent.withValues(alpha: 0.14)
                  : (isFeaturedAction
                      ? AppColors.primary.withValues(alpha: 0.12)
                      : Colors.transparent),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isActive
                    ? AppColors.accent.withValues(alpha: 0.45)
                    : (isFeaturedAction
                        ? AppColors.accent.withValues(alpha: 0.28)
                        : Colors.transparent),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 3,
                  height: isActive ? 22 : 0,
                  margin: EdgeInsets.only(right: isActive ? 8 : 0),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: isActive
                        ? AppColors.primary
                        : (isFeaturedAction
                            ? AppColors.primary.withValues(alpha: 0.22)
                            : AppColors.sidebarHover),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    icon,
                    size: 17,
                    color: isActive
                        ? Colors.white
                        : (isFeaturedAction
                            ? AppColors.accent
                            : AppColors.sidebarText.withValues(alpha: 0.85)),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: isActive
                              ? Colors.white
                              : (isFeaturedAction
                                  ? const Color(0xFF5EEAD4)
                                  : AppColors.sidebarText),
                          fontWeight:
                              isActive ? FontWeight.w700 : FontWeight.w500,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: isActive
                              ? AppColors.sidebarText.withValues(alpha: 0.72)
                              : AppColors.sidebarTextMuted,
                          fontSize: 10.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (badgeColor != null && !isActive)
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: badgeColor,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionItem({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (!isPermanent) Navigator.pop(context);
            onTap();
          },
          borderRadius: BorderRadius.circular(10),
          hoverColor: AppColors.sidebarHover,
          splashColor: AppColors.accent.withValues(alpha: 0.16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: AppColors.sidebarHover.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.sidebarDivider, width: 1),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 17, color: AppColors.accent),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: AppColors.sidebarText,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: AppColors.sidebarTextMuted,
                          fontSize: 10.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: AppColors.sidebarTextMuted.withValues(alpha: 0.7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context, String businessShortName) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: AppColors.sidebarFooterBg,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(5),
            ),
            child: const Icon(
              Icons.verified_user_outlined,
              size: 13.5,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              '$businessShortName • SQLite Offline',
              style: const TextStyle(
                color: AppColors.sidebarTextMuted,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.sidebarHover,
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'v1.0',
              style: TextStyle(
                color: AppColors.sidebarTextMuted,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
