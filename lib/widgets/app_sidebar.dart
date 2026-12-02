import 'package:flutter/material.dart';
import '../database/settings_repository.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';
import 'shop_settings_dialog.dart';

class AppSidebar extends StatefulWidget {
  final String currentRoute;
  final bool isPermanent;

  const AppSidebar({
    super.key,
    required this.currentRoute,
    this.isPermanent = false,
  });

  @override
  State<AppSidebar> createState() => _AppSidebarState();
}

class _AppSidebarState extends State<AppSidebar> {
  static const String _keyBusinessType = 'business_type';
  static const String _appVersion = 'v1.0';
  static String? _cachedBusinessType;
  static double _savedScrollOffset = 0.0;

  final SettingsRepository _settingsRepo = SettingsRepository();
  late final ScrollController _scrollController;
  String? _configuredBusinessType = _cachedBusinessType;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController(
      initialScrollOffset: _savedScrollOffset,
    );
    _scrollController.addListener(_onScrollChanged);
    _loadBusinessType();
    ShopProfileService().addListener(_onProfileChanged);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    ShopProfileService().removeListener(_onProfileChanged);
    super.dispose();
  }

  void _onScrollChanged() {
    if (_scrollController.hasClients) {
      _savedScrollOffset = _scrollController.offset;
    }
  }

  void _onProfileChanged() {
    _loadBusinessType();
  }

  Future<void> _loadBusinessType() async {
    try {
      final value = await _settingsRepo.getSetting(_keyBusinessType);
      if (!mounted) return;
      final normalized = value?.trim();
      final resolved = (normalized != null && normalized.isNotEmpty)
          ? normalized
          : null;
      _cachedBusinessType = resolved;
      if (resolved != _configuredBusinessType) {
        setState(() => _configuredBusinessType = resolved);
      }
    } catch (_) {
      // Keep fallback edition label if settings are unavailable
    }
  }

  String _resolveEditionLabel(ShopProfileService profile) {
    final raw =
        (_configuredBusinessType != null && _configuredBusinessType!.isNotEmpty)
        ? _configuredBusinessType!
        : profile.shopTagline.trim();
    final lower = raw.toLowerCase();

    if (lower.isEmpty ||
        lower == 'other' ||
        lower == 'pos & inventory management system' ||
        lower == 'inventory & pos management system' ||
        lower == 'pos & inventory') {
      return 'Business Edition';
    }
    if (lower.contains('accessor') ||
        lower.contains('mobile') ||
        lower.contains('laptop') ||
        lower.contains('electronic')) {
      return 'Accessories Edition';
    }
    if (lower.contains('cloth') ||
        lower.contains('apparel') ||
        lower.contains('garment') ||
        lower.contains('fashion')) {
      return 'Clothing Edition';
    }
    if (lower.contains('showroom') || lower.contains('dealership')) {
      return 'Showroom Edition';
    }
    if (lower.contains('merchandise') ||
        lower.contains('retail') ||
        lower.contains('general store') ||
        lower.contains('supermarket') ||
        lower.contains('mart')) {
      return 'Merchandise Edition';
    }

    // Derive concise edition name from any other configured business type
    final primarySegment = raw.split('/').first.split('&').first.trim();
    if (primarySegment.isNotEmpty && primarySegment.length <= 20) {
      return primarySegment.toLowerCase().endsWith('edition')
          ? primarySegment
          : '$primarySegment Edition';
    }
    return 'Business Edition';
  }

  void _navigateTo(BuildContext context, String routeName) {
    final navigator = Navigator.of(context);
    final activeRoute =
        ModalRoute.of(context)?.settings.name ?? widget.currentRoute;
    if (!widget.isPermanent) {
      navigator.pop(); // Close drawer first
    }
    if (activeRoute == routeName) return;
    navigator.pushNamedAndRemoveUntil(routeName, (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final double sidebarWidth = widget.isPermanent
        ? (screenWidth >= 1200 ? 248.0 : 228.0)
        : 256.0;
    final profile = ShopProfileService();

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        final editionLabel = _resolveEditionLabel(profile);

        return Container(
          width: sidebarWidth,
          height: double.infinity,
          decoration: BoxDecoration(
            color: AppColors.sidebarBg,
            border: widget.isPermanent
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
                // 1. Compact Store Header (Logo + Name + Settings Shortcut)
                _buildStoreHeader(context, profile),

                const Divider(color: AppColors.sidebarDivider, height: 1),

                // 2. Independently Scrollable Navigation List
                Expanded(
                  child: ListView(
                    controller: _scrollController,
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                    children: [
                      _buildSectionHeader('OVERVIEW'),
                      _buildNavItem(
                        context: context,
                        icon: Icons.dashboard_outlined,
                        label: 'Dashboard',
                        route: '/',
                      ),

                      const SizedBox(height: 14),
                      _buildSectionHeader('OPERATIONS'),
                      _buildNavItem(
                        context: context,
                        icon: Icons.point_of_sale_outlined,
                        label: 'POS',
                        route: '/add_sale',
                        matchRoutes: const ['/add_sale', '/pos'],
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.inventory_2_outlined,
                        label: 'Products',
                        route: '/products',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.receipt_long_outlined,
                        label: 'Sales',
                        route: '/sales',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.shopping_bag_outlined,
                        label: 'Purchases',
                        route: '/purchases',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.people_outline_rounded,
                        label: 'Customer Balances',
                        route: '/customers',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.account_balance_wallet_outlined,
                        label: 'Expenses',
                        route: '/investments',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.bar_chart_rounded,
                        label: 'Reports',
                        route: '/reports',
                      ),

                      const SizedBox(height: 14),
                      _buildSectionHeader('INVENTORY'),
                      _buildNavItem(
                        context: context,
                        icon: Icons.warning_amber_rounded,
                        label: 'Low Stock',
                        route: '/low_stocks',
                      ),
                      _buildNavItem(
                        context: context,
                        icon: Icons.fact_check_outlined,
                        label: 'In-Stock',
                        route: '/in_stocks',
                      ),
                    ],
                  ),
                ),

                const Divider(color: AppColors.sidebarDivider, height: 1),

                // 3. Minimal Fixed Footer (Dynamic Edition + Version)
                _buildFooter(editionLabel),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStoreHeader(BuildContext context, ShopProfileService profile) {
    final subtitle = profile.shopTagline.trim();

    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(
        children: [
          profile.buildLogoWidget(size: 36, borderRadius: 9),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  profile.shopName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    letterSpacing: -0.1,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.sidebarTextMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w400,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.edit_outlined,
              color: AppColors.sidebarTextMuted,
              size: 17,
            ),
            tooltip: 'Edit Store Profile',
            visualDensity: VisualDensity.compact,
            splashRadius: 18,
            onPressed: () {
              if (!widget.isPermanent) Navigator.pop(context);
              ShopSettingsDialog.show(context);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
      child: Text(
        title,
        style: TextStyle(
          color: AppColors.sidebarTextMuted.withValues(alpha: 0.72),
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.15,
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required BuildContext context,
    required IconData icon,
    required String label,
    required String route,
    List<String>? matchRoutes,
  }) {
    final bool isActive = matchRoutes != null
        ? matchRoutes.contains(widget.currentRoute)
        : widget.currentRoute == route;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _navigateTo(context, route),
          borderRadius: BorderRadius.circular(8),
          hoverColor: AppColors.sidebarHover,
          splashColor: AppColors.accent.withValues(alpha: 0.14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: isActive
                  ? AppColors.accent.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isActive
                    ? AppColors.accent.withValues(alpha: 0.35)
                    : Colors.transparent,
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: isActive ? 18 : 0,
                  margin: EdgeInsets.only(right: isActive ? 8 : 0),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: isActive
                        ? AppColors.accent.withValues(alpha: 0.18)
                        : AppColors.sidebarHover,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    icon,
                    size: 17,
                    color: isActive
                        ? AppColors.accent
                        : AppColors.sidebarText.withValues(alpha: 0.78),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: isActive ? Colors.white : AppColors.sidebarText,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(String editionLabel) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      color: AppColors.sidebarFooterBg,
      child: Row(
        children: [
          Expanded(
            child: Text(
              editionLabel,
              style: const TextStyle(
                color: AppColors.sidebarTextMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _appVersion,
            style: TextStyle(
              color: AppColors.sidebarTextMuted.withValues(alpha: 0.8),
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
