import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/dashboard_models.dart';
import '../../services/shop_profile_service.dart';
import '../../utils/constants.dart';
import '../app_shell.dart';

/// Minimal desktop application header for the Dashboard:
/// Left: Drawer toggle (narrow screens) + Page title & date.
/// Right: Compact three-dot application menu.
class DashboardHeader extends StatelessWidget {
  static const String _appProductName = 'LZ Product';
  static const String _appVersion = 'v1.0.0';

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
  final VoidCallback? onBackupRestore;
  final VoidCallback? onImportData;
  final VoidCallback? onAboutApplication;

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
    this.onBackupRestore,
    this.onImportData,
    this.onAboutApplication,
  });

  PopupMenuItem<String> _buildMenuItem({
    required String value,
    required IconData icon,
    required String label,
    Color? iconColor,
    Color? textColor,
    FontWeight fontWeight = FontWeight.w500,
  }) {
    return PopupMenuItem<String>(
      value: value,
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Icon(
            icon,
            size: 17,
            color: iconColor ?? AppColors.textSecondary,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: fontWeight,
                color: textColor ?? AppColors.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showUnavailableFeatureDialog(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String message,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
          contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          title: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.accent.withValues(alpha: 0.45),
                  ),
                ),
                child: Icon(icon, size: 18, color: AppColors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showAboutDialog(BuildContext context) async {
    final profile = ShopProfileService();
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          title: Row(
            children: [
              profile.buildLogoWidget(size: 40, borderRadius: 10),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _appProductName,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      AppStrings.appSubtitle,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildAboutRow('Business', profile.shopName),
                  const Divider(height: 16, color: AppColors.cardBorder),
                  _buildAboutRow('Version', _appVersion),
                  const Divider(height: 16, color: AppColors.cardBorder),
                  _buildAboutRow('Platform', 'Windows Desktop'),
                  const Divider(height: 16, color: AppColors.cardBorder),
                  _buildAboutRow('Database', 'SQLite (${AppStrings.dbName})'),
                ],
              ),
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAboutRow(String label, String value) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  void _handleMenuSelection(BuildContext context, String value) {
    switch (value) {
      case 'business_profile':
        onNavigate('/setup_profile');
        break;
      case 'backup_restore':
        if (onBackupRestore != null) {
          onBackupRestore!();
        } else {
          _showUnavailableFeatureDialog(
            context,
            icon: Icons.backup_outlined,
            title: 'Backup & Restore',
            message:
                'Database backup and restore is not yet implemented in this version. Your records are stored locally in ${AppStrings.dbName}.',
          );
        }
        break;
      case 'import_data':
        if (onImportData != null) {
          onImportData!();
        } else {
          _showUnavailableFeatureDialog(
            context,
            icon: Icons.download_outlined,
            title: 'Import Data',
            message:
                'Data import is not yet implemented in this version.',
          );
        }
        break;
      case 'about_application':
        if (onAboutApplication != null) {
          onAboutApplication!();
        } else {
          _showAboutDialog(context);
        }
        break;
      case 'reset_data':
        onResetData?.call();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final bool isWide = screenWidth >= 900;
    final todayLabel = DateFormat('EEE, dd MMM yyyy').format(DateTime.now());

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
          Expanded(
            child: Column(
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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  todayLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),

          // Compact Application Overflow Menu (Three Dots)
          PopupMenuButton<String>(
            tooltip: 'More Options',
            icon: const Icon(
              Icons.more_vert_rounded,
              size: 20,
              color: AppColors.textPrimary,
            ),
            splashRadius: 20,
            padding: EdgeInsets.zero,
            position: PopupMenuPosition.under,
            offset: const Offset(0, 6),
            elevation: 6,
            shadowColor: AppColors.secondary.withValues(alpha: 0.12),
            surfaceTintColor: Colors.transparent,
            color: AppColors.surface,
            menuPadding: const EdgeInsets.symmetric(vertical: 6),
            constraints: const BoxConstraints(minWidth: 215, maxWidth: 245),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: AppColors.cardBorder),
            ),
            onSelected: (value) => _handleMenuSelection(context, value),
            itemBuilder: (ctx) => [
              _buildMenuItem(
                value: 'business_profile',
                icon: Icons.business_outlined,
                label: 'Business Profile',
                iconColor: AppColors.primary,
              ),
              _buildMenuItem(
                value: 'backup_restore',
                icon: Icons.backup_outlined,
                label: 'Backup & Restore',
              ),
              _buildMenuItem(
                value: 'import_data',
                icon: Icons.download_outlined,
                label: 'Import Data',
              ),
              _buildMenuItem(
                value: 'about_application',
                icon: Icons.info_outline_rounded,
                label: 'About Application',
              ),
              const PopupMenuDivider(height: 10),
              _buildMenuItem(
                value: 'reset_data',
                icon: Icons.delete_outline_rounded,
                label: 'Reset Data',
                iconColor: AppColors.danger,
                textColor: AppColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
