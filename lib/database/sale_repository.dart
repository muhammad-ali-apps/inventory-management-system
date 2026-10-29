import 'package:sqflite/sqflite.dart';
import '../models/sale_model.dart';
import '../models/sale_return_model.dart';
import '../models/cart_item_model.dart';
import 'database_helper.dart';
import 'customer_repository.dart';

class SaleRepository {
  final DatabaseHelper dbHelper = DatabaseHelper();
  final CustomerRepository _customerRepo = CustomerRepository();

  // Add sale (single or POS multi-item)
  Future<int> addSale(Sale sale) async {
    Database db = await dbHelper.database;
    final id = await db.insert('sales', sale.toMap());

    // If customer selected and there is due amount (Udhaar) or sale made
    if (sale.customerId != null) {
      await _customerRepo.adjustCustomerBalance(
        sale.customerId!,
        sale.dueAmount,
        sale.totalAmount,
      );
    }

    // Deduct stock for all cart items if itemsJson exists
    final items = sale.cartItems;
    if (items.isNotEmpty) {
      for (var item in items) {
        await db.rawUpdate('''
          UPDATE products 
          SET current_quantity = MAX(0, current_quantity - ?),
              updated_at = ?
          WHERE id = ?
        ''', [item.quantity, DateTime.now().toIso8601String(), item.productId]);
      }
    }

    return id;
  }

  // Record Sale Return & Refund
  Future<int> addSaleReturn(SaleReturn ret, List<CartItem> itemsToRestock, {double? customerBalanceDeduct}) async {
    Database db = await dbHelper.database;
    final id = await db.insert('sale_returns', ret.toMap());

    // 1. Mark sale as returned / partial
    await db.rawUpdate('UPDATE sales SET is_returned = 1 WHERE id = ?', [ret.saleId]);

    // 2. Restock products back into inventory
    for (var item in itemsToRestock) {
      await db.rawUpdate('''
        UPDATE products 
        SET current_quantity = current_quantity + ?,
            updated_at = ?
        WHERE id = ?
      ''', [item.quantity, DateTime.now().toIso8601String(), item.productId]);
    }

    // 3. If customer has balance adjustment
    if (customerBalanceDeduct != null && customerBalanceDeduct > 0) {
      // Find customer id from sale
      final sales = await db.query('sales', where: 'id = ?', whereArgs: [ret.saleId], limit: 1);
      if (sales.isNotEmpty && sales.first['customer_id'] != null) {
        final custId = sales.first['customer_id'] as int;
        await _customerRepo.adjustCustomerBalance(custId, -customerBalanceDeduct, -ret.totalRefund);
      }
    }

    return id;
  }

  // Get all sales
  Future<List<Sale>> getAllSales() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'sales',
      orderBy: 'sale_date DESC',
    );

    return List.generate(maps.length, (i) {
      return Sale.fromMap(maps[i]);
    });
  }

  // Get all sale returns
  Future<List<SaleReturn>> getAllSaleReturns() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'sale_returns',
      orderBy: 'return_date DESC',
    );
    return maps.map((m) => SaleReturn.fromMap(m)).toList();
  }

  // Get sales by product
  Future<List<Sale>> getSalesByProduct(int productId) async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'sales',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'sale_date DESC',
    );

    return List.generate(maps.length, (i) {
      return Sale.fromMap(maps[i]);
    });
  }

  // Get total profit
  Future<double> getTotalProfit() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery(
      'SELECT SUM(profit) as total FROM sales WHERE is_returned = 0',
    );

    double profit = (result.isNotEmpty && result.first['total'] != null)
        ? (result.first['total'] as num).toDouble()
        : 0.0;
    return profit;
  }

  // Get product-wise profit
  Future<Map<String, double>> getProductWiseProfit() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery('''
      SELECT 
        product_name,
        SUM(profit) as total_profit,
        SUM(quantity) as total_quantity,
        SUM(total_amount) as total_sales
      FROM sales 
      WHERE is_returned = 0
      GROUP BY product_name
      ORDER BY total_profit DESC
    ''');

    Map<String, double> productProfits = {};
    for (var row in result) {
      if (row['product_name'] != null) {
        productProfits[row['product_name'].toString()] =
            row['total_profit'] != null
                ? (row['total_profit'] as num).toDouble()
                : 0.0;
      }
    }

    return productProfits;
  }

  // Get customer-wise sales
  Future<List<Map<String, dynamic>>> getCustomerWiseSales() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery('''
      SELECT 
        customer_name,
        COUNT(*) as total_purchases,
        SUM(total_amount) as total_spent,
        SUM(profit) as total_profit
      FROM sales 
      WHERE customer_name IS NOT NULL AND customer_name != ''
      GROUP BY customer_name
      ORDER BY total_spent DESC
    ''');

    return result;
  }

  // Get monthly sales
  Future<List<Sale>> getMonthlySales(int year, int month) async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.rawQuery(
      '''
      SELECT * FROM sales 
      WHERE strftime('%Y', sale_date) = ? 
      AND strftime('%m', sale_date) = ?
      ORDER BY sale_date DESC
    ''',
      [year.toString(), month.toString().padLeft(2, '0')],
    );

    return List.generate(maps.length, (i) {
      return Sale.fromMap(maps[i]);
    });
  }

  // Get total sales amount
  Future<double> getTotalSales() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery(
      'SELECT SUM(total_amount) as total FROM sales WHERE is_returned = 0',
    );

    return (result.isNotEmpty && result.first['total'] != null)
        ? (result.first['total'] as num).toDouble()
        : 0.0;
  }

  // Get monthly total sales
  Future<double> getMonthlyTotalSales(int year, int month) async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery(
      '''
      SELECT SUM(total_amount) as total 
      FROM sales 
      WHERE strftime('%Y', sale_date) = ? 
      AND strftime('%m', sale_date) = ?
      AND is_returned = 0
    ''',
      [year.toString(), month.toString().padLeft(2, '0')],
    );

    return (result.isNotEmpty && result.first['total'] != null)
        ? (result.first['total'] as num).toDouble()
        : 0.0;
  }

  // Get today's sales
  Future<List<Sale>> getTodaySales() async {
    Database db = await dbHelper.database;
    final now = DateTime.now();
    final todayStr = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

    List<Map<String, dynamic>> maps = await db.rawQuery(
      '''
      SELECT * FROM sales 
      WHERE DATE(sale_date) = ?
      ORDER BY sale_date DESC
    ''',
      [todayStr],
    );

    return List.generate(maps.length, (i) {
      return Sale.fromMap(maps[i]);
    });
  }

  // Get today's total sales & order count
  Future<Map<String, dynamic>> getTodaySalesStats() async {
    final todayList = await getTodaySales();
    double total = 0;
    double profit = 0;
    for (var s in todayList) {
      total += s.totalAmount;
      profit += s.profit;
    }
    return {
      'count': todayList.length,
      'total': total,
      'profit': profit,
    };
  }

  // Delete sale
  Future<int> deleteSale(int id) async {
    Database db = await dbHelper.database;
    return await db.delete('sales', where: 'id = ?', whereArgs: [id]);
  }

  // Get sales summary
  Future<Map<String, dynamic>> getSalesSummary() async {
    Database db = await dbHelper.database;

    List<Map<String, dynamic>> result = await db.rawQuery('''
      SELECT 
        COUNT(*) as total_sales,
        SUM(quantity) as total_items,
        SUM(total_amount) as total_revenue,
        SUM(profit) as total_profit,
        AVG(profit) as avg_profit
      FROM sales
      WHERE is_returned = 0
    ''');

    return result.isNotEmpty ? result.first : {};
  }
}
