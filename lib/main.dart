import 'package:flutter/material.dart';
import 'package:inventory/screens/in_stocks_screen.dart';
import 'package:inventory/screens/investment_screen.dart';
import 'package:inventory/screens/low_stocks_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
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
import 'utils/constants.dart';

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

  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final profile = ShopProfileService();

    return AnimatedBuilder(
      animation: profile,
      builder: (context, _) {
        return MaterialApp(
          title: '${profile.shopName} Inventory',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          primary: AppColors.primary,
          secondary: AppColors.secondary,
          surface: Colors.white,
          background: AppColors.background,
        ),
        scaffoldBackgroundColor: AppColors.background,
        fontFamily: 'Segoe UI',
        appBarTheme: AppBarTheme(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
          iconTheme: IconThemeData(color: Colors.white),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: AppColors.cardBorder, width: 1),
          ),
          margin: EdgeInsets.zero,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: AppColors.cardBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: AppColors.cardBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: AppColors.primary, width: 2),
          ),
          hintStyle: TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            textStyle: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        dividerTheme: DividerThemeData(
          color: AppColors.cardBorder,
          thickness: 1,
          space: 1,
        ),
      ),
      initialRoute: '/',
      routes: {
        '/': (context) => DashboardScreen(),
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
