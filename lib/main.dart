import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'core/theme/app_theme.dart';
import 'screens/add_investment_screen.dart';
import 'screens/add_product_screen.dart';
import 'screens/business_profile_screen.dart';
import 'database/database_helper.dart';
import 'services/shop_profile_service.dart';
import 'widgets/app_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize FFI for Windows
  sqfliteFfiInit();

  // Initialize database
  try {
    await DatabaseHelper().database;
    print("✅ Database initialized successfully");
  } catch (e) {
    print("❌ Error initializing database: $e");
  }

  // Initialize Shop profile settings from SQLite
  try {
    await ShopProfileService().init();
    print("✅ Shop profile initialized successfully");
  } catch (e) {
    print("❌ Error initializing shop profile: $e");
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  Route<dynamic> _buildRoute(RouteSettings settings) {
    final name = settings.name ?? '/';
    Widget page;
    if (AppShell.isTabRoute(name)) {
      page = AppShell(initialRoute: name);
    } else {
      switch (name) {
        case '/setup_profile':
          page = const BusinessProfileScreen();
          break;
        case '/add_product':
          page = AddProductScreen();
          break;
        case '/add_investment':
          page = AddInvestmentScreen();
          break;
        default:
          page = const AppShell();
          break;
      }
    }

    return PageRouteBuilder<dynamic>(
      settings: settings,
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionDuration: const Duration(milliseconds: 120),
      reverseTransitionDuration: const Duration(milliseconds: 100),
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
    final profile = ShopProfileService();

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        return MaterialApp(
          title: '${profile.shopName} Inventory',
          theme: AppTheme.lightTheme,
          home: const AppShell(),
          onGenerateRoute: _buildRoute,
          debugShowCheckedModeBanner: false,
          onUnknownRoute: (settings) =>
              _buildRoute(const RouteSettings(name: '/')),
        );
      },
    );
  }
}
