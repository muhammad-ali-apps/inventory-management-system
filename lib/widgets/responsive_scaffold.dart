import 'package:flutter/material.dart';
import '../utils/constants.dart';
import 'app_shell.dart';
import 'app_sidebar.dart';

class ResponsiveScaffold extends StatelessWidget {
  final String title;
  final Widget body;
  final String currentRoute;
  final List<Widget>? actions;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final Widget? bottomNavigationBar;
  final bool showAppBar;
  final Widget? customHeader;

  const ResponsiveScaffold({
    super.key,
    required this.title,
    required this.body,
    required this.currentRoute,
    this.actions,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.bottomNavigationBar,
    this.showAppBar = true,
    this.customHeader,
  });

  Widget _buildDesktopHeaderBar() {
    return Container(
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          bottom: BorderSide(color: AppColors.cardBorder, width: 1),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
                letterSpacing: -0.2,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (actions != null) ...actions!,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final bool isWideScreen = screenWidth >= 900;
    final AppShellScope? shell = AppShellScope.maybeOf(context);

    // When hosted inside the persistent AppShell, the sidebar and drawer live
    // at the shell level so switching tabs never rebuilds or flickers them.
    if (shell != null) {
      if (isWideScreen) {
        return Scaffold(
          backgroundColor: AppColors.background,
          body: Column(
            children: [
              if (showAppBar) _buildDesktopHeaderBar(),
              if (customHeader != null) customHeader!,
              Expanded(child: body),
            ],
          ),
          floatingActionButton: floatingActionButton,
          floatingActionButtonLocation: floatingActionButtonLocation,
          bottomNavigationBar: bottomNavigationBar,
        );
      }

      final bool canPop = Navigator.of(context).canPop();
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: showAppBar
            ? AppBar(
                leading: canPop
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.menu_rounded),
                        tooltip: 'Open Navigation',
                        onPressed: shell.openDrawer,
                      ),
                title: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                backgroundColor: AppColors.secondary,
                foregroundColor: Colors.white,
                elevation: 0,
                actions: actions,
              )
            : null,
        body: customHeader != null
            ? Column(
                children: [
                  customHeader!,
                  Expanded(child: body),
                ],
              )
            : body,
        floatingActionButton: floatingActionButton,
        floatingActionButtonLocation: floatingActionButtonLocation,
        bottomNavigationBar: bottomNavigationBar,
      );
    }

    // Standalone fallback if a screen is ever mounted outside AppShell.
    if (isWideScreen) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Row(
          children: [
            AppSidebar(currentRoute: currentRoute, isPermanent: true),
            Expanded(
              child: Column(
                children: [
                  if (showAppBar) _buildDesktopHeaderBar(),
                  if (customHeader != null) customHeader!,
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: floatingActionButton,
        floatingActionButtonLocation: floatingActionButtonLocation,
        bottomNavigationBar: bottomNavigationBar,
      );
    }

    final double drawerWidth = (screenWidth * 0.80).clamp(228.0, 272.0);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: showAppBar
          ? AppBar(
              title: Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              backgroundColor: AppColors.secondary,
              foregroundColor: Colors.white,
              elevation: 0,
              actions: actions,
            )
          : null,
      drawer: Drawer(
        width: drawerWidth,
        elevation: 0,
        backgroundColor: AppColors.sidebarBg,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        child: AppSidebar(currentRoute: currentRoute, isPermanent: false),
      ),
      body: customHeader != null
          ? Column(
              children: [
                customHeader!,
                Expanded(child: body),
              ],
            )
          : body,
      floatingActionButton: floatingActionButton,
      floatingActionButtonLocation: floatingActionButtonLocation,
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}
