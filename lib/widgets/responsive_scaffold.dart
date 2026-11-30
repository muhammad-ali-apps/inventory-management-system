import 'package:flutter/material.dart';
import '../utils/constants.dart';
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

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final bool isWideScreen = screenWidth >= 900;

    if (isWideScreen) {
      // Desktop / Large Screen Layout with Permanent Expanded Sidebar
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Row(
          children: [
            // Permanent Left Sidebar
            AppSidebar(currentRoute: currentRoute, isPermanent: true),

            // Main Content Area
            Expanded(
              child: Column(
                children: [
                  // Standard Desktop Header Bar (used by existing screens)
                  if (showAppBar)
                    Container(
                      height: 66,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        border: Border(
                          bottom: BorderSide(
                            color: AppColors.cardBorder,
                            width: 1,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const Spacer(),
                          if (actions != null) ...actions!,
                        ],
                      ),
                    ),

                  if (customHeader != null) customHeader!,

                  // Content Body
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: floatingActionButton,
        floatingActionButtonLocation: floatingActionButtonLocation,
      );
    }

    // Narrow Desktop / Tablet Layout with Drawer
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
        elevation: 0,
        backgroundColor: AppColors.sidebarBg,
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
