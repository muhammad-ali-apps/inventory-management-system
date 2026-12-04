import 'package:sqflite/sqflite.dart';
import '../models/sale_model.dart';
import '../models/sale_return_model.dart';
import '../models/cart_item_model.dart';
import 'database_helper.dart';
import 'customer_repository.dart';

class SaleRepository {
  final DatabaseHelper dbHelper = DatabaseHelper();
  final CustomerRepository _customerRepo = CustomerRepository();

  // Add sale (single or POS multi-item) atomically
  Future<int> addSale(Sale sale) async {
    final Database db = await dbHelper.database;
    final items = sale.cartItems;
    final nowIso = DateTime.now().toIso8601String();

    return await db.transaction((txn) async {
      final id = await txn.insert('sales', sale.toMap());

      // If customer selected and there is due amount or sale made
      if (sale.customerId != null) {
        await _customerRepo.adjustCustomerBalance(
          sale.customerId!,
          sale.dueAmount,
          sale.totalAmount,
          executor: txn,
        );
      }

      // Deduct stock for all cart items (including exact variant stock when present)
      if (items.isNotEmpty) {
        for (final item in items) {
          if (item.variantId != null) {
            await txn.rawUpdate(
              '''
              UPDATE product_variants
              SET stock_quantity = MAX(0, stock_quantity - ?)
              WHERE id = ?
            ''',
              [item.quantity, item.variantId],
            );
          }
          await txn.rawUpdate(
            '''
            UPDATE products
            SET current_quantity = MAX(0, current_quantity - ?),
                updated_at = ?
            WHERE id = ?
          ''',
            [item.quantity, nowIso, item.productId],
          );
        }
      }

      return id;
    });
  }

  // Record Sale Return & Refund atomically
  Future<int> addSaleReturn(
    SaleReturn ret,
    List<CartItem> itemsToRestock, {
    double? customerBalanceDeduct,
  }) async {
    final Database db = await dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();

    return await db.transaction((txn) async {
      final id = await txn.insert('sale_returns', ret.toMap());

      // 1. Mark sale as returned / partial
      await txn.rawUpdate('UPDATE sales SET is_returned = 1 WHERE id = ?', [
        ret.saleId,
      ]);

      // 2. Restock products and exact variants back into inventory
      for (final item in itemsToRestock) {
        if (item.variantId != null) {
          await txn.rawUpdate(
            '''
            UPDATE product_variants
            SET stock_quantity = stock_quantity + ?
            WHERE id = ?
          ''',
            [item.quantity, item.variantId],
          );
        }
        await txn.rawUpdate(
          '''
          UPDATE products 
          SET current_quantity = current_quantity + ?,
              updated_at = ?
          WHERE id = ?
        ''',
          [item.quantity, nowIso, item.productId],
        );
      }

      // 3. If customer has balance adjustment
      if (customerBalanceDeduct != null && customerBalanceDeduct > 0) {
        final sales = await txn.query(
          'sales',
          where: 'id = ?',
          whereArgs: [ret.saleId],
          limit: 1,
        );
        if (sales.isNotEmpty && sales.first['customer_id'] != null) {
          final custId = (sales.first['customer_id'] as num).toInt();
          await _customerRepo.adjustCustomerBalance(
            custId,
            -customerBalanceDeduct,
            -ret.totalRefund,
            executor: txn,
          );
        }
      }

      return id;
    });
  }

  /// Records a payment against an existing unpaid or partially paid invoice,
  /// updating the sale's paid/due/status fields and (when linked to a customer)
  /// recording a matching customer payment and reducing their outstanding balance.
  Future<void> recordInvoicePayment({
    required Sale sale,
    required double amount,
    required String paymentMethod,
    String? notes,
  }) async {
    if (sale.id == null || sale.isReturned == 1 || amount <= 0) return;

    final Database db = await dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      final rows = await txn.query(
        'sales',
        where: 'id = ?',
        whereArgs: [sale.id],
        limit: 1,
      );
      if (rows.isEmpty) return;

      final current = Sale.fromMap(rows.first);
      if (current.isReturned == 1 || current.dueAmount <= 0) return;

      final double applied = amount > current.dueAmount
          ? current.dueAmount
          : amount;
      final double newPaid = current.paidAmount + applied;
      final double rawDue = current.dueAmount - applied;
      final double newDue = rawDue < 0.01 ? 0.0 : rawDue;
      final String newStatus = newDue <= 0 ? 'Paid' : 'Partial';

      await txn.update(
        'sales',
        {
          'paid_amount': newPaid,
          'due_amount': newDue,
          'payment_status': newStatus,
        },
        where: 'id = ?',
        whereArgs: [sale.id],
      );

      if (current.customerId != null) {
        final invoiceLabel =
            (current.invoiceNo != null && current.invoiceNo!.trim().isNotEmpty)
                ? current.invoiceNo!.trim()
                : 'INV-${current.id.toString().padLeft(5, '0')}';
        final trimmedNotes = notes?.trim() ?? '';
        final combinedNotes = trimmedNotes.isNotEmpty
            ? 'Invoice $invoiceLabel — $trimmedNotes'
            : 'Payment for Invoice $invoiceLabel';

        await txn.insert('customer_payments', {
          'customer_id': current.customerId,
          'amount': applied,
          'payment_method': paymentMethod,
          'payment_date': nowIso,
          'notes': combinedNotes,
          'created_at': nowIso,
        });

        await txn.rawUpdate(
          '''
          UPDATE customers
          SET outstanding_balance = MAX(0, outstanding_balance - ?)
          WHERE id = ?
        ''',
          [applied, current.customerId],
        );
      }
    });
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
