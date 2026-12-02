import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../screens/add_investment_screen.dart';
import '../screens/add_product_screen.dart';
import '../screens/add_sale_screen.dart';
import '../screens/business_profile_screen.dart';
import '../screens/customers_screen.dart';
import '../screens/dashboard_screen.dart';
import '../screens/in_stocks_screen.dart';
import '../screens/investment_screen.dart';
import '../screens/low_stocks_screen.dart';
import '../screens/pos_screen.dart';
import '../screens/products_screen.dart';
import '../screens/purchases_screen.dart';
import '../screens/reports_screen.dart';
import '../screens/sales_screen.dart';
import '../utils/constants.dart';
import 'app_sidebar.dart';

/// Shared scope exposed by [AppShell] so the persistent sidebar,
/// [ResponsiveScaffold], headers, and kept-alive screens stay synchronized.
class AppShellScope extends InheritedWidget {
  final String currentRoute;
  final bool isSidebarCollapsed;
  final ValueChanged<String> selectRoute;
  final VoidCallback openDrawer;
  final VoidCallback toggleSidebar;
  final ValueListenable<int> Function(String route) refreshListenableFor;

  const AppShellScope({
    super.key,
    required this.currentRoute,
    required this.isSidebarCollapsed,
    required this.selectRoute,
    required this.openDrawer,
    required this.toggleSidebar,
    required this.refreshListenableFor,
    required super.child,
  });

  static AppShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppShellScope>();
  }

  /// Non-subscribing lookup for callbacks (e.g. button taps) that don't need
  /// widget rebuilds when shell state changes.
  static AppShellScope? readOf(BuildContext context) {
    final element =
        context.getElementForInheritedWidgetOfExactType<AppShellScope>();
    return element?.widget as AppShellScope?;
  }

  @override
  bool updateShouldNotify(AppShellScope oldWidget) {
    return currentRoute != oldWidget.currentRoute ||
        isSidebarCollapsed != oldWidget.isSidebarCollapsed;
  }
}

/// Mixin for primary sidebar screens kept alive inside [AppShell].
/// When the user switches back to an already-visited tab, [onShellTabRefreshed]
/// fires silently after the frame renders so SQLite data stays up to date
/// without blocking navigation or flashing a loading spinner.
mixin AppShellTabRefreshMixin<T extends StatefulWidget> on State<T> {
  String get shellTabRoute;
  void onShellTabRefreshed();

  ValueListenable<int>? _shellRefreshListenable;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = AppShellScope.readOf(
      context,
    )?.refreshListenableFor(shellTabRoute);
    if (!identical(next, _shellRefreshListenable)) {
      _shellRefreshListenable?.removeListener(_handleShellRefresh);
      _shellRefreshListenable = next;
      _shellRefreshListenable?.addListener(_handleShellRefresh);
    }
  }

  void _handleShellRefresh() {
    if (mounted) {
      onShellTabRefreshed();
    }
  }

  @override
  void dispose() {
    _shellRefreshListenable?.removeListener(_handleShellRefresh);
    super.dispose();
  }
}

/// Persistent desktop/responsive application shell that keeps [AppSidebar]
/// mounted across route switches and caches visited sidebar tabs for instant,
/// smooth navigation without flickering or full-tree teardowns.
class AppShell extends StatefulWidget {
  final String initialRoute;

  const AppShell({super.key, this.initialRoute = '/'});

  static const List<String> tabRoutes = <String>[
    '/',
    '/add_sale',
    '/products',
    '/sales',
    '/purchases',
    '/customers',
    '/investments',
    '/reports',
    '/low_stocks',
    '/in_stocks',
  ];

  static String normalizeRoute(String route) {
    if (route == '/pos') return '/add_sale';
    return route;
  }

  static bool isTabRoute(String route) {
    return tabRoutes.contains(normalizeRoute(route));
  }

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<NavigatorState> _contentNavigatorKey =
      GlobalKey<NavigatorState>();

  late String _selectedTabRoute;
  String? _pushedRouteName;
  bool? _userCollapsedOverride;
  bool _hasMountedTabHost = false;

  final Set<String> _visitedTabs = <String>{};
  final Map<String, Widget> _cachedTabs = <String, Widget>{};
  final Map<String, ValueNotifier<int>> _refreshNotifiers =
      <String, ValueNotifier<int>>{};

  late final AnimationController _tabFadeController;
  late final Animation<double> _tabFadeAnimation;
  late final _ShellRouteObserver _routeObserver;

  @override
  void initState() {
    super.initState();
    final normalizedInitial = AppShell.normalizeRoute(widget.initialRoute);
    _selectedTabRoute = AppShell.isTabRoute(normalizedInitial)
        ? normalizedInitial
        : '/';
    _visitedTabs.add(_selectedTabRoute);
    _cachedTabs[_selectedTabRoute] = _createTabWidget(_selectedTabRoute);

    for (final route in AppShell.tabRoutes) {
      _refreshNotifiers[route] = ValueNotifier<int>(0);
    }

    _tabFadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      value: 1.0,
    );
    _tabFadeAnimation = Tween<double>(begin: 0.90, end: 1.0).animate(
      CurvedAnimation(parent: _tabFadeController, curve: Curves.easeOutCubic),
    );

    _routeObserver = _ShellRouteObserver(
      onPushedRouteChanged: _handlePushedRouteChanged,
    );
  }

  @override
  void dispose() {
    _tabFadeController.dispose();
    for (final notifier in _refreshNotifiers.values) {
      notifier.dispose();
    }
    super.dispose();
  }

  String get _effectiveRoute => _pushedRouteName ?? _selectedTabRoute;

  ValueListenable<int> _refreshListenableFor(String route) {
    final normalized = AppShell.normalizeRoute(route);
    return _refreshNotifiers.putIfAbsent(normalized, () => ValueNotifier<int>(0));
  }

  void _triggerSilentRefresh(String route) {
    final normalized = AppShell.normalizeRoute(route);
    final notifier = _refreshNotifiers[normalized];
    if (notifier != null) {
      notifier.value = notifier.value + 1;
    }
  }

  void _handlePushedRouteChanged(String? topRouteName, bool isAtRoot) {
    if (!mounted) return;
    final nextPushed = isAtRoot ? null : topRouteName;
    if (nextPushed == _pushedRouteName) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (nextPushed != _pushedRouteName) {
        setState(() {
          _pushedRouteName = nextPushed;
        });
      }
    });
  }

  void _openDrawer() {
    _scaffoldKey.currentState?.openDrawer();
  }

  void _closeDrawerIfOpen() {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
  }

  void _toggleSidebarCollapsed(bool currentEffectiveCollapsed) {
    setState(() {
      _userCollapsedOverride = !currentEffectiveCollapsed;
    });
  }

  void _selectRoute(String rawRoute) {
    _closeDrawerIfOpen();
    final normalized = AppShell.normalizeRoute(rawRoute);

    // Secondary routes (e.g. /setup_profile, /add_product, /add_investment)
    if (!AppShell.isTabRoute(normalized)) {
      _contentNavigatorKey.currentState?.pushNamed(rawRoute);
      return;
    }

    final hasOverlay = _pushedRouteName != null;
    if (!hasOverlay && normalized == _selectedTabRoute) {
      return;
    }

    // Prevent offstage inputs / POS barcode scanner focus from leaking across tabs.
    FocusManager.instance.primaryFocus?.unfocus();

    // Pop any pushed sub-routes cleanly back to the persistent tab host.
    final nav = _contentNavigatorKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.popUntil((route) => route.isFirst);
    }

    final bool wasAlreadyVisited = _visitedTabs.contains(normalized);
    if (!wasAlreadyVisited) {
      _visitedTabs.add(normalized);
      _cachedTabs[normalized] = _createTabWidget(normalized);
    }

    setState(() {
      _selectedTabRoute = normalized;
      _pushedRouteName = null;
    });

    // Subtle, non-blocking opacity ease for crisp desktop tab transitions.
    _tabFadeController.forward(from: 0.0);

    // Refresh already-visited tabs silently in the background right after paint
    // so the tab opens at 0ms while staying synced with SQLite changes.
    if (wasAlreadyVisited) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedTabRoute == normalized) {
          _triggerSilentRefresh(normalized);
        }
      });
    }
  }

  Widget _createTabWidget(String route) {
    switch (route) {
      case '/':
        return const DashboardScreen();
      case '/add_sale':
      case '/pos':
        return const AddSaleScreen();
      case '/products':
        return const ProductsScreen();
      case '/sales':
        return const SalesScreen();
      case '/purchases':
        return const PurchasesScreen();
      case '/customers':
        return const CustomersScreen();
      case '/investments':
        return const InvestmentsScreen();
      case '/reports':
        return const ReportsScreen();
      case '/low_stocks':
        return const LowStocksScreen();
      case '/in_stocks':
        return const InStocksScreen();
      default:
        return const DashboardScreen();
    }
  }

  Widget _buildTabStackHost() {
    final activeIndex = AppShell.tabRoutes.indexOf(_selectedTabRoute);
    final safeIndex = activeIndex >= 0 ? activeIndex : 0;

    return FadeTransition(
      opacity: _tabFadeAnimation,
      child: IndexedStack(
        index: safeIndex,
        children: AppShell.tabRoutes.map((route) {
          final isActive = route == _selectedTabRoute && _pushedRouteName == null;
          final child = _cachedTabs[route];
          if (child == null) {
            return const SizedBox.shrink();
          }
          return TickerMode(
            enabled: isActive,
            child: ExcludeFocus(
              excluding: !isActive,
              child: RepaintBoundary(child: child),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }

  Route<dynamic> _onGenerateContentRoute(RouteSettings settings) {
    final routeName = settings.name ?? '/';

    // Initial root route inside the nested content navigator hosts the tab stack.
    if (routeName == '/' && !_hasMountedTabHost) {
      _hasMountedTabHost = true;
      return PageRouteBuilder<dynamic>(
        settings: const RouteSettings(name: '/'),
        pageBuilder: (context, animation, secondaryAnimation) =>
            _ShellTabHostSlot(builder: _buildTabStackHost),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      );
    }

    Widget page;
    switch (routeName) {
      case '/':
        page = const DashboardScreen();
        break;
      case '/setup_profile':
        page = const BusinessProfileScreen();
        break;
      case '/products':
        page = const ProductsScreen();
        break;
      case '/add_product':
        page = AddProductScreen();
        break;
      case '/investments':
        page = const InvestmentsScreen();
        break;
      case '/add_investment':
        page = AddInvestmentScreen();
        break;
      case '/reports':
        page = const ReportsScreen();
        break;
      case '/sales':
        page = const SalesScreen();
        break;
      case '/add_sale':
        page = const AddSaleScreen();
        break;
      case '/pos':
        page = PosScreen();
        break;
      case '/purchases':
        page = const PurchasesScreen();
        break;
      case '/customers':
        page = const CustomersScreen();
        break;
      case '/low_stocks':
        page = const LowStocksScreen();
        break;
      case '/in_stocks':
        page = const InStocksScreen();
        break;
      default:
        page = const DashboardScreen();
        break;
    }

    return PageRouteBuilder<dynamic>(
      settings: settings,
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionDuration: const Duration(milliseconds: 130),
      reverseTransitionDuration: const Duration(milliseconds: 110),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ),
          child: child,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final bool isWide = screenWidth >= 900;
    final bool hideSidebar = _pushedRouteName == '/setup_profile';

    // Responsive sidebar collapse behavior:
    // - >= 1120px: expanded by default
    // - 900..1119px: compact icon rail by default (more workspace room)
    // - User toggle overrides until reset
    final bool autoCollapsed = screenWidth < 1120;
    final bool isCollapsed = isWide
        ? (_userCollapsedOverride ?? autoCollapsed)
        : false;
    final double drawerWidth = (screenWidth * 0.80).clamp(228.0, 272.0);

    final contentNavigator = Navigator(
      key: _contentNavigatorKey,
      initialRoute: '/',
      observers: [_routeObserver],
      onGenerateRoute: _onGenerateContentRoute,
    );

    return AppShellScope(
      currentRoute: _effectiveRoute,
      isSidebarCollapsed: isCollapsed,
      selectRoute: _selectRoute,
      openDrawer: _openDrawer,
      toggleSidebar: () => _toggleSidebarCollapsed(isCollapsed),
      refreshListenableFor: _refreshListenableFor,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
            _scaffoldKey.currentState?.closeDrawer();
            return;
          }
          final nav = _contentNavigatorKey.currentState;
          if (nav != null && nav.canPop()) {
            nav.pop();
          }
        },
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: AppColors.background,
          drawer: (!isWide && !hideSidebar)
              ? Drawer(
                  width: drawerWidth,
                  elevation: 0,
                  backgroundColor: AppColors.sidebarBg,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.zero,
                  ),
                  child: AppSidebar(
                    currentRoute: _effectiveRoute,
                    isPermanent: false,
                    isCollapsed: false,
                  ),
                )
              : null,
          body: (isWide && !hideSidebar)
              ? Row(
                  children: [
                    RepaintBoundary(
                      child: AppSidebar(
                        currentRoute: _effectiveRoute,
                        isPermanent: true,
                        isCollapsed: isCollapsed,
                        onToggleCollapse: () =>
                            _toggleSidebarCollapsed(isCollapsed),
                      ),
                    ),
                    Expanded(child: contentNavigator),
                  ],
                )
              : contentNavigator,
        ),
      ),
    );
  }
}

/// Ensures the root tab stack inside the nested [Navigator] rebuilds whenever
/// [AppShellScope] changes active tab.
class _ShellTabHostSlot extends StatelessWidget {
  final Widget Function() builder;

  const _ShellTabHostSlot({required this.builder});

  @override
  Widget build(BuildContext context) {
    // Subscribe to AppShellScope so tab switches repaint the IndexedStack.
    AppShellScope.maybeOf(context);
    return builder();
  }
}

class _ShellRouteObserver extends NavigatorObserver {
  final void Function(String? topRouteName, bool isAtRoot) onPushedRouteChanged;

  _ShellRouteObserver({required this.onPushedRouteChanged});

  void _notify(Route<dynamic>? route) {
    if (route == null) return;
    onPushedRouteChanged(route.settings.name, route.isFirst);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _notify(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _notify(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _notify(newRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _notify(previousRoute);
  }
}
