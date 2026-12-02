import 'package:flutter/material.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';
import 'app_shell.dart';
import 'shop_settings_dialog.dart';

class AppSidebar extends StatefulWidget {
  final String currentRoute;
  final bool isPermanent;
  final bool isCollapsed;
  final VoidCallback? onToggleCollapse;

  const AppSidebar({
    super.key,
    required this.currentRoute,
    this.isPermanent = false,
    this.isCollapsed = false,
    this.onToggleCollapse,
  });

  @override
  State<AppSidebar> createState() => _AppSidebarState();
}

class _AppSidebarState extends State<AppSidebar> {
  static const String _footerLabel = 'LZ Product';
  static const String _appVersion = 'v1.0';
  static double _savedScrollOffset = 0.0;

  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController(
      initialScrollOffset: _savedScrollOffset,
    );
    _scrollController.addListener(_onScrollChanged);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScrollChanged() {
    if (_scrollController.hasClients) {
      _savedScrollOffset = _scrollController.offset;
    }
  }

  void _navigateTo(BuildContext context, String routeName) {
    final shell = AppShellScope.readOf(context);
    if (shell != null) {
      shell.selectRoute(routeName);
      return;
    }

    final navigator = Navigator.of(context);
    final activeRoute =
        ModalRoute.of(context)?.settings.name ?? widget.currentRoute;
    if (!widget.isPermanent) {
      navigator.pop();
    }
    if (activeRoute == routeName) return;
    navigator.pushNamedAndRemoveUntil(routeName, (route) => false);
  }

  double _resolveTargetWidth(double screenWidth) {
    if (!widget.isPermanent) {
      return (screenWidth * 0.80).clamp(228.0, 272.0);
    }
    if (widget.isCollapsed) {
      return 74.0;
    }
    if (screenWidth >= 1440) return 256.0;
    if (screenWidth >= 1200) return 244.0;
    if (screenWidth >= 1040) return 228.0;
    return 216.0;
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final double targetWidth = _resolveTargetWidth(screenWidth);
    final profile = ShopProfileService();

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: widget.isPermanent ? targetWidth : double.infinity,
          height: double.infinity,
          clipBehavior: Clip.hardEdge,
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
            child: LayoutBuilder(
              builder: (context, constraints) {
                final double maxW = constraints.maxWidth;
                final double maxH = constraints.maxHeight;
                final bool isRail = widget.isPermanent && maxW < 150;
                final bool isTightWidth = !isRail && maxW < 224;
                final bool isShortHeight = maxH < 640;
                final bool isVeryShortHeight = maxH < 520;

                final double sectionGap = isVeryShortHeight
                    ? 8
                    : (isShortHeight ? 10 : 14);
                final EdgeInsets listPadding = isRail
                    ? EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: isShortHeight ? 8 : 12,
                      )
                    : EdgeInsets.symmetric(
                        horizontal: isTightWidth ? 8 : 12,
                        vertical: isShortHeight ? 10 : 14,
                      );

                return Column(
                  children: [
                    // 1. Responsive Store Header (Logo + Name/Subtitle + Edit)
                    _buildStoreHeader(
                      context,
                      profile,
                      isRail: isRail,
                      isTightWidth: isTightWidth,
                      isShortHeight: isShortHeight,
                    ),

                    const Divider(color: AppColors.sidebarDivider, height: 1),

                    // 2. Independently Scrollable Responsive Navigation List
                    Expanded(
                      child: ListView(
                        controller: _scrollController,
                        physics: const ClampingScrollPhysics(),
                        padding: listPadding,
                        children: [
                          _buildSectionHeader(
                            'OVERVIEW',
                            isRail: isRail,
                            isFirst: true,
                          ),
                          _buildNavItem(
                            context: context,
                            icon: Icons.dashboard_outlined,
                            label: 'Dashboard',
                            route: '/',
                            isRail: isRail,
                            isTightWidth: isTightWidth,
                            isShortHeight: isShortHeight,
                          ),

                          SizedBox(height: sectionGap),
                          _buildSectionHeader('OPERATIONS', isRail: isRail),
                          _buildNavItem(
                            context: context,
                            icon: Icons.point_of_sale_outlined,
                            label: 'POS',
                            route: '/add_sale',
                            matchRoutes: const ['/add_sale', '/pos'],
                            isRail: isRail,
                            isTightWidth: isTightWidth,
                            isShortHeight: isShortHeight,
                          ),
                          _buildNavItem(
                            context: context,
                            icon: Icons.inventory_2_outlined,
                            label: 'Products',
                            route: '/products',
                            isRail: isRail,
                            isTightWidth: isTightWidth,
                            isShortHeight: isShortHeight,
                          ),
                          _buildNavItem(
                            context: context,
                            icon: Icons.receipt_long_outlined,
                            label: 'Sales',
                            route: '/sales',
                            isRail: isRail,
                            isTightWidth: isTightWidth,
                            isShortHeight: isShortHeight,
                          ),
                          _buildNavItem(
                            context: context,
                            icon: Icons.shopping_bag_outlined,
                            label: 'Purchases',
                            route: '/purchases',
                            isRail: isRail,
                            isTightWidth: isTightWidth,
                            isShortHeight: isShortHeight,
                          ),
                          _buildNavItem(
                            context: context,
                            icon: Icons.people_outline_rounded,
                            label: 'Customer Balances',
                            route: '/customers',
                            isRail: isRail,
                            isTightWidth: isTightWidth,
                            isShortHeight: isShortHeight,
                          ),
                          _buildNavItem(
                            context: context,
                            icon: Icons.account_balance_wallet_outlined,
                            label: 'Expenses',
                            route: '/investments',
                            isRail: isRail,
                            isTightWidth: isTightWidth,
                            isShortHeight: isShortHeight,
                          ),
                          _buildNavItem(
                            context: context,
                            icon: Icons.bar_chart_rounded,
                            label: 'Reports',
                            route: '/reports',
                            isRail: isRail,
                            isTightWidth: isTightWidth,
                            isShortHeight: isShortHeight,
                          ),

                          SizedBox(height: sectionGap),
                          _buildSectionHeader('INVENTORY', isRail: isRail),
                          _buildNavItem(
                            context: context,
                            icon: Icons.warning_amber_rounded,
                            label: 'Low Stock',
                            route: '/low_stocks',
                            isRail: isRail,
                            isTightWidth: isTightWidth,
                            isShortHeight: isShortHeight,
                          ),
                          _buildNavItem(
                            context: context,
                            icon: Icons.fact_check_outlined,
                            label: 'In-Stock',
                            route: '/in_stocks',
                            isRail: isRail,
                            isTightWidth: isTightWidth,
                            isShortHeight: isShortHeight,
                          ),
                        ],
                      ),
                    ),

                    const Divider(color: AppColors.sidebarDivider, height: 1),

                    // 3. Minimal Fixed Responsive Footer
                    _buildFooter(
                      isRail: isRail,
                      isTightWidth: isTightWidth,
                      isShortHeight: isShortHeight,
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  void _openStoreSettings(BuildContext context) {
    if (!widget.isPermanent) {
      Navigator.maybePop(context);
    }
    ShopSettingsDialog.show(context);
  }

  Widget _buildStoreHeader(
    BuildContext context,
    ShopProfileService profile, {
    required bool isRail,
    required bool isTightWidth,
    required bool isShortHeight,
  }) {
    final subtitle = profile.shopTagline.trim();
    final double logoSize = isShortHeight ? 32 : 36;

    if (isRail) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: 8,
          vertical: isShortHeight ? 8 : 10,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: subtitle.isNotEmpty
                  ? '${profile.shopName}\n$subtitle'
                  : profile.shopName,
              child: profile.buildLogoWidget(size: logoSize, borderRadius: 9),
            ),
            const SizedBox(height: 4),
            IconButton(
              icon: const Icon(
                Icons.edit_outlined,
                color: AppColors.sidebarTextMuted,
                size: 15,
              ),
              tooltip: 'Edit',
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              splashRadius: 15,
              onPressed: () => _openStoreSettings(context),
            ),
          ],
        ),
      );
    }

    return Container(
      constraints: BoxConstraints(minHeight: isShortHeight ? 54 : 64),
      padding: EdgeInsets.fromLTRB(
        isTightWidth ? 10 : 14,
        isShortHeight ? 8 : 10,
        isTightWidth ? 4 : 8,
        isShortHeight ? 8 : 10,
      ),
      child: Row(
        children: [
          profile.buildLogoWidget(size: logoSize, borderRadius: 9),
          SizedBox(width: isTightWidth ? 8 : 11),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  profile.shopName,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: isTightWidth ? 13.5 : 14.5,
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
            tooltip: 'Edit',
            visualDensity: VisualDensity.compact,
            splashRadius: 18,
            onPressed: () => _openStoreSettings(context),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    String title, {
    required bool isRail,
    bool isFirst = false,
  }) {
    if (isRail) {
      if (isFirst) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Container(
          height: 1,
          color: AppColors.sidebarDivider.withValues(alpha: 0.9),
        ),
      );
    }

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
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildNavItem({
    required BuildContext context,
    required IconData icon,
    required String label,
    required String route,
    List<String>? matchRoutes,
    required bool isRail,
    required bool isTightWidth,
    required bool isShortHeight,
  }) {
    final bool isActive = matchRoutes != null
        ? matchRoutes.contains(widget.currentRoute)
        : widget.currentRoute == route;

    final double iconBoxSize = isRail
        ? 34
        : (isShortHeight || isTightWidth ? 28 : 30);
    final double iconSize = isRail ? 18 : (isShortHeight ? 16 : 17);
    final double itemVerticalPad = isShortHeight ? 5 : 7;

    if (isRail) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Tooltip(
          message: label,
          waitDuration: const Duration(milliseconds: 180),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _navigateTo(context, route),
              borderRadius: BorderRadius.circular(9),
              hoverColor: AppColors.sidebarHover,
              splashColor: AppColors.primary.withValues(alpha: 0.16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                decoration: BoxDecoration(
                  color: isActive
                      ? AppColors.primary.withValues(alpha: 0.22)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: isActive
                        ? AppColors.primary.withValues(alpha: 0.55)
                        : Colors.transparent,
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      curve: Curves.easeOutCubic,
                      width: isActive ? 3 : 0,
                      height: isActive ? 18 : 0,
                      margin: EdgeInsets.only(right: isActive ? 5 : 0),
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      curve: Curves.easeOutCubic,
                      width: iconBoxSize,
                      height: iconBoxSize,
                      decoration: BoxDecoration(
                        color: isActive
                            ? AppColors.primary
                            : AppColors.sidebarHover,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        icon,
                        size: iconSize,
                        color: isActive
                            ? Colors.white
                            : AppColors.accent.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _navigateTo(context, route),
          borderRadius: BorderRadius.circular(8),
          hoverColor: AppColors.sidebarHover,
          splashColor: AppColors.primary.withValues(alpha: 0.16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(
              horizontal: isTightWidth ? 8 : 10,
              vertical: itemVerticalPad,
            ),
            decoration: BoxDecoration(
              color: isActive
                  ? AppColors.primary.withValues(alpha: 0.22)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isActive
                    ? AppColors.primary.withValues(alpha: 0.55)
                    : Colors.transparent,
                width: 1,
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  width: isActive ? 3 : 0,
                  height: isActive ? 18 : 0,
                  margin: EdgeInsets.only(right: isActive ? 8 : 0),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  width: iconBoxSize,
                  height: iconBoxSize,
                  decoration: BoxDecoration(
                    color: isActive
                        ? AppColors.primary
                        : AppColors.sidebarHover,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    icon,
                    size: iconSize,
                    color: isActive
                        ? Colors.white
                        : AppColors.accent.withValues(alpha: 0.85),
                  ),
                ),
                SizedBox(width: isTightWidth ? 8 : 10),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: isActive ? Colors.white : AppColors.sidebarText,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                      fontSize: isTightWidth ? 12.5 : 13,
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

  Widget _buildFooter({
    required bool isRail,
    required bool isTightWidth,
    required bool isShortHeight,
  }) {
    if (isRail) {
      return Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: 8,
          vertical: isShortHeight ? 6 : 8,
        ),
        color: AppColors.sidebarFooterBg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onToggleCollapse != null)
              IconButton(
                icon: const Icon(
                  Icons.keyboard_double_arrow_right_rounded,
                  color: AppColors.sidebarTextMuted,
                  size: 17,
                ),
                tooltip: 'Expand Sidebar',
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(minWidth: 30, minHeight: 28),
                splashRadius: 16,
                onPressed: widget.onToggleCollapse,
              ),
            const Tooltip(
              message: '$_footerLabel • $_appVersion',
              child: Text(
                'LZ',
                style: TextStyle(
                  color: AppColors.sidebarTextMuted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isTightWidth ? 12 : 16,
        vertical: isShortHeight ? 8 : 10,
      ),
      color: AppColors.sidebarFooterBg,
      child: Row(
        children: [
          const Expanded(
            child: Text(
              _footerLabel,
              style: TextStyle(
                color: AppColors.sidebarTextMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            _appVersion,
            style: TextStyle(
              color: AppColors.sidebarTextMuted.withValues(alpha: 0.8),
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (widget.isPermanent && widget.onToggleCollapse != null) ...[
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(
                Icons.keyboard_double_arrow_left_rounded,
                color: AppColors.sidebarTextMuted,
                size: 16,
              ),
              tooltip: 'Collapse Sidebar',
              padding: const EdgeInsets.all(2),
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              splashRadius: 14,
              onPressed: widget.onToggleCollapse,
            ),
          ],
        ],
      ),
    );
  }
}
