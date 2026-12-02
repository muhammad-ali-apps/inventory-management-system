import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/dashboard_models.dart';
import '../../services/shop_profile_service.dart';
import '../../utils/constants.dart';
import '../app_shell.dart';

/// Minimal desktop application header for the Dashboard:
/// Left: Drawer toggle (narrow screens) + Page title & date.
/// Right: Clean Store Profile avatar opening the existing account & quick menu.
class DashboardHeader extends StatelessWidget {
  final String title;
  final bool isLoading;
  final List<DashboardNotificationItem> notifications;
  final List<GlobalSearchResult> Function(String query)? onSearch;
  final ValueChanged<GlobalSearchResult>? onSearchResultSelected;
  final ValueChanged<DashboardNotificationItem>? onNotificationSelected;
  final VoidCallback onRefresh;
  final VoidCallback? onResetData;
  final VoidCallback onOpenStoreSettings;
  final ValueChanged<String> onNavigate;

  const DashboardHeader({
    super.key,
    required this.title,
    this.isLoading = false,
    this.notifications = const [],
    this.onSearch,
    this.onSearchResultSelected,
    this.onNotificationSelected,
    required this.onRefresh,
    this.onResetData,
    required this.onOpenStoreSettings,
    required this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final bool isWide = screenWidth >= 900;
    final profile = ShopProfileService();
    final todayLabel = DateFormat('EEE, dd MMM yyyy').format(DateTime.now());

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        return Container(
          height: 68,
          padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 14),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(
              bottom: BorderSide(color: AppColors.cardBorder, width: 1),
            ),
          ),
          child: Row(
            children: [
              // Narrow-screen Drawer Trigger
              if (!isWide) ...[
                IconButton(
                  icon: const Icon(
                    Icons.menu_rounded,
                    color: AppColors.textPrimary,
                  ),
                  tooltip: 'Open Navigation',
                  onPressed: () {
                    final shell = AppShellScope.readOf(context);
                    if (shell != null) {
                      shell.openDrawer();
                    } else {
                      Scaffold.maybeOf(context)?.openDrawer();
                    }
                  },
                ),
                const SizedBox(width: 4),
              ],

              // Page Title + Date
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                  Text(
                    todayLabel,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),

              const Spacer(),

              // Clean Profile Avatar Only (opens existing quick menu on click)
              PopupMenuButton<String>(
                tooltip: 'Business Profile',
                offset: const Offset(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.cardBorder),
                ),
                color: AppColors.surface,
                onSelected: (value) {
                  switch (value) {
                    case 'settings':
                      onOpenStoreSettings();
                      break;
                    case 'setup_profile':
                      onNavigate('/setup_profile');
                      break;
                    case 'pos':
                      onNavigate('/add_sale');
                      break;
                    case 'reports':
                      onNavigate('/reports');
                      break;
                    case 'reset_data':
                      (onResetData ?? onRefresh)();
                      break;
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem<String>(
                    enabled: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.shopName,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          profile.shopPhone.isNotEmpty
                              ? profile.shopPhone
                              : 'Store Account',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem<String>(
                    value: 'settings',
                    child: Row(
                      children: [
                        Icon(
                          Icons.storefront_outlined,
                          size: 17,
                          color: AppColors.primary,
                        ),
                        SizedBox(width: 10),
                        Text('Store & Logo Settings'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<String>(
                    value: 'setup_profile',
                    child: Row(
                      children: [
                        Icon(
                          Icons.badge_outlined,
                          size: 17,
                          color: AppColors.textSecondary,
                        ),
                        SizedBox(width: 10),
                        Text('Business Profile Form'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<String>(
                    value: 'pos',
                    child: Row(
                      children: [
                        Icon(
                          Icons.point_of_sale_rounded,
                          size: 17,
                          color: AppColors.textSecondary,
                        ),
                        SizedBox(width: 10),
                        Text('Open POS Counter'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<String>(
                    value: 'reports',
                    child: Row(
                      children: [
                        Icon(
                          Icons.analytics_outlined,
                          size: 17,
                          color: AppColors.textSecondary,
                        ),
                        SizedBox(width: 10),
                        Text('Reports & Analytics'),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem<String>(
                    value: 'reset_data',
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_sweep_outlined,
                          size: 17,
                          color: AppColors.danger,
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Reset Data',
                          style: TextStyle(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: profile.buildLogoWidget(size: 34, borderRadius: 8),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
