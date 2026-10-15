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
    final sidebarWidth = 280.0;
    final profile = ShopProfileService();

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        return Container(
          width: sidebarWidth,
          height: double.infinity,
          decoration: BoxDecoration(
            color: AppColors.sidebarBg,
            boxShadow: isPermanent
                ? [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.08),
                      blurRadius: 10,
                      offset: Offset(2, 0),
                    ),
                  ]
                : null,
            border: isPermanent
                ? Border(
                    right: BorderSide(color: Color(0xFF1E293B), width: 1),
                  )
                : null,
          ),
          child: SafeArea(
            child: Column(
              children: [
                // Brand Header with Live Store Name & Logo
                _buildBrandHeader(context, profile),

            Divider(color: Color(0xFF1E293B), height: 1),

            // Navigation Menu List
            Expanded(
              child: ListView(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                children: [
                  _buildSectionHeader('CORE DASHBOARD'),
                  _buildNavItem(
                    context: context,
                    icon: Icons.dashboard_rounded,
                    title: 'Dashboard',
                    subtitle: 'Business Overview & KPIs',
                    route: '/',
                  ),

                  SizedBox(height: 16),
                  _buildSectionHeader('INVENTORY & SALES'),
                  _buildNavItem(
                    context: context,
                    icon: Icons.inventory_2_rounded,
                    title: 'Products',
                    subtitle: 'Catalog & Stock Counts',
                    route: '/products',
                  ),
                  _buildNavItem(
                    context: context,
                    icon: Icons.point_of_sale_rounded,
                    title: 'Sales & Invoices',
                    subtitle: 'Billing, Receipts & Print',
                    route: '/sales',
                  ),
                  _buildNavItem(
                    context: context,
                    icon: Icons.account_balance_wallet_rounded,
                    title: 'Investments',
                    subtitle: 'Capital & Operating Expenses',
                    route: '/investments',
                  ),
                  _buildNavItem(
                    context: context,
                    icon: Icons.insert_chart_rounded,
                    title: 'Reports & Analytics',
                    subtitle: 'Profit/Loss, Monthly Stats',
                    route: '/reports',
                  ),

                  SizedBox(height: 16),
                  _buildSectionHeader('STOCK MONITORING'),
                  _buildNavItem(
                    context: context,
                    icon: Icons.warning_amber_rounded,
                    title: 'Low Stock Alerts',
                    subtitle: 'Reorder Reminders',
                    route: '/low_stocks',
                    badgeColor: AppColors.danger,
                  ),
                  _buildNavItem(
                    context: context,
                    icon: Icons.check_circle_outline_rounded,
                    title: 'In-Stock Catalog',
                    subtitle: 'Active Stock Health',
                    route: '/in_stocks',
                    badgeColor: AppColors.success,
                  ),

                  SizedBox(height: 16),
                  _buildSectionHeader('QUICK OPERATIONS'),
                  _buildNavItem(
                    context: context,
                    icon: Icons.add_shopping_cart_rounded,
                    title: 'New Sale (POS)',
                    subtitle: 'Fast Sale Checkout',
                    route: '/add_sale',
                    highlightColor: AppColors.success,
                  ),
                  _buildNavItem(
                    context: context,
                    icon: Icons.add_box_rounded,
                    title: 'Add New Product',
                    subtitle: 'Register In Inventory',
                    route: '/add_product',
                  ),
                  _buildNavItem(
                    context: context,
                    icon: Icons.post_add_rounded,
                    title: 'Add Investment',
                    subtitle: 'Log Capital/Expense',
                    route: '/add_investment',
                  ),

                  SizedBox(height: 16),
                  _buildSectionHeader('STORE & SETTINGS'),
                  _buildActionItem(
                    context: context,
                    icon: Icons.storefront_rounded,
                    title: 'Store & Logo Settings',
                    subtitle: 'Change Name, Logo & Receipt',
                    onTap: () => ShopSettingsDialog.show(context),
                    highlightColor: Color(0xFF818CF8),
                  ),
                ],
              ),
            ),

            Divider(color: Color(0xFF1E293B), height: 1),

            // Footer User / System Info
            _buildFooter(context),
          ],
        ),
      ),
    );
  },
);
  }

  Widget _buildBrandHeader(BuildContext context, ShopProfileService profile) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: Row(
        children: [
          // Dynamic Logo / Initials Badge
          profile.buildLogoWidget(
            size: 44,
            borderRadius: 12,
            shadow: BoxShadow(
              color: AppColors.primary.withOpacity(0.35),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  profile.shopName,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    letterSpacing: 0.4,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: AppColors.success,
                        shape: BoxShape.circle,
                      ),
                    ),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        profile.shopTagline.isNotEmpty
                            ? profile.shopTagline
                            : 'POS & Inventory',
                        style: TextStyle(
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
          // Quick Store Profile Edit Button
          IconButton(
            icon: Icon(Icons.edit_note_rounded, color: AppColors.sidebarTextMuted, size: 20),
            tooltip: 'Change Name & Logo',
            splashRadius: 18,
            onPressed: () => ShopSettingsDialog.show(context),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: EdgeInsets.only(left: 10, bottom: 8, top: 4),
      child: Text(
        title,
        style: TextStyle(
          color: Color(0xFF64748B),
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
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
    Color? highlightColor,
  }) {
    final bool isActive = currentRoute == route;

    return Container(
      margin: EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _navigateTo(context, route),
          borderRadius: BorderRadius.circular(10),
          hoverColor: AppColors.sidebarHover,
          splashColor: AppColors.primary.withOpacity(0.2),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isActive
                  ? AppColors.primary.withOpacity(0.18)
                  : (highlightColor != null
                      ? highlightColor.withOpacity(0.08)
                      : Colors.transparent),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isActive
                    ? AppColors.primary
                    : (highlightColor != null
                        ? highlightColor.withOpacity(0.3)
                        : Colors.transparent),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: isActive
                        ? AppColors.primary
                        : (highlightColor != null
                            ? highlightColor.withOpacity(0.2)
                            : Color(0xFF1E293B)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    icon,
                    size: 18,
                    color: isActive
                        ? Colors.white
                        : (highlightColor ?? AppColors.sidebarText),
                  ),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: isActive
                              ? Colors.white
                              : (highlightColor ?? AppColors.sidebarText),
                          fontWeight:
                              isActive ? FontWeight.bold : FontWeight.w500,
                          fontSize: 13,
                        ),
                      ),
                      SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: AppColors.sidebarTextMuted,
                          fontSize: 10,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (isActive)
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                  )
                else if (badgeColor != null)
                  Container(
                    width: 8,
                    height: 8,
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
    Color? highlightColor,
  }) {
    return Container(
      margin: EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (!isPermanent) Navigator.pop(context);
            onTap();
          },
          borderRadius: BorderRadius.circular(10),
          hoverColor: AppColors.sidebarHover,
          splashColor: AppColors.primary.withOpacity(0.2),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: highlightColor != null
                  ? highlightColor.withOpacity(0.08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: highlightColor != null
                    ? highlightColor.withOpacity(0.3)
                    : Colors.transparent,
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: highlightColor != null
                        ? highlightColor.withOpacity(0.2)
                        : Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    icon,
                    size: 18,
                    color: highlightColor ?? AppColors.sidebarText,
                  ),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: highlightColor ?? AppColors.sidebarText,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: AppColors.sidebarTextMuted,
                          fontSize: 10,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 12,
                  color: AppColors.sidebarTextMuted.withOpacity(0.6),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      color: Color(0xFF0B1120),
      child: Row(
        children: [
          Icon(Icons.shield_outlined, size: 16, color: AppColors.success),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'SQLite Offline • High Security',
              style: TextStyle(
                color: AppColors.sidebarTextMuted,
                fontSize: 11,
              ),
            ),
          ),
          Text(
            'v1.0',
            style: TextStyle(
              color: Color(0xFF64748B),
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
