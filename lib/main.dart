import 'package:flutter/material.dart';
import 'package:inventory/screens/in_stocks_screen.dart';
import 'package:inventory/screens/investment_screen.dart';
import 'package:inventory/screens/low_stocks_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'core/theme/app_theme.dart';
import 'screens/business_profile_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/products_screen.dart';
import 'screens/add_product_screen.dart';
// import 'screens/investments_screen.dart';
import 'screens/add_investment_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/sales_screen.dart';
import 'screens/add_sale_screen.dart';
import 'screens/purchases_screen.dart';
import 'screens/customers_screen.dart';
import 'screens/pos_screen.dart';
import 'database/database_helper.dart';
import 'services/shop_profile_service.dart';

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

  @override
  Widget build(BuildContext context) {
    final profile = ShopProfileService();

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        return MaterialApp(
          title: '${profile.shopName} Inventory',
          theme: AppTheme.lightTheme,
          initialRoute: '/',
          routes: {
            '/': (context) => DashboardScreen(),
            '/setup_profile': (context) => const BusinessProfileScreen(),
            '/products': (context) => ProductsScreen(),
            '/add_product': (context) => AddProductScreen(),
            '/investments': (context) => InvestmentsScreen(),
            '/add_investment': (context) => AddInvestmentScreen(),
            '/reports': (context) => ReportsScreen(),
            '/sales': (context) => SalesScreen(),
            '/add_sale': (context) => AddSaleScreen(),
            '/pos': (context) => PosScreen(),
            '/purchases': (context) => PurchasesScreen(),
            '/customers': (context) => CustomersScreen(),
            '/low_stocks': (context) => LowStocksScreen(),
            '/in_stocks': (context) => InStocksScreen(),
          },
          debugShowCheckedModeBanner: false,
          onUnknownRoute: (settings) {
            return MaterialPageRoute(builder: (context) => DashboardScreen());
          },
        );
      },
    );
  }
}
