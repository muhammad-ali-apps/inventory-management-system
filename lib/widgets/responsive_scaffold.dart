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
      // Desktop / Large Screen Layout with Permanent Sidebar
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Row(
          children: [
            // Permanent Left Sidebar
            AppSidebar(
              currentRoute: currentRoute,
              isPermanent: true,
            ),

            // Main Content Area
            Expanded(
              child: Column(
                children: [
                  // Desktop Header Bar
                  if (showAppBar)
                    Container(
                      height: 64,
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      decoration: BoxDecoration(
                        color: Colors.white,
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
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Spacer(),
                          if (actions != null) ...actions!,
                        ],
                      ),
                    ),

                  if (customHeader != null) customHeader!,

                  // Content Body
                  Expanded(
                    child: body,
                  ),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: floatingActionButton,
        floatingActionButtonLocation: floatingActionButtonLocation,
      );
    }

    // Mobile / Tablet Narrow Screen Layout with Drawer
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: showAppBar
          ? AppBar(
              title: Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              actions: actions,
            )
          : null,
      drawer: Drawer(
        elevation: 0,
        child: AppSidebar(
          currentRoute: currentRoute,
          isPermanent: false,
        ),
      ),
      body: body,
      floatingActionButton: floatingActionButton,
      floatingActionButtonLocation: floatingActionButtonLocation,
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}
