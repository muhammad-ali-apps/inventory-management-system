import 'package:sqflite/sqflite.dart';
import '../models/purchase_model.dart';
import 'database_helper.dart';
import 'supplier_repository.dart';

class PurchaseRepository {
  final DatabaseHelper dbHelper = DatabaseHelper();
  final SupplierRepository _supplierRepo = SupplierRepository();

  // Add purchase order and auto-update stock + supplier balance atomically
  Future<int> addPurchase(Purchase purchase) async {
    final Database db = await dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();

    return await db.transaction((txn) async {
      final id = await txn.insert('purchases', purchase.toMap());

      // 1. Update stock and buying price for each purchased item
      for (final item in purchase.items) {
        await txn.rawUpdate(
          '''
          UPDATE products
          SET current_quantity = current_quantity + ?,
              buying_price = ?,
              updated_at = ?
          WHERE id = ?
        ''',
          [item.quantity, item.costPrice, nowIso, item.productId],
        );
      }

      // 2. If purchase has due amount and supplier exists, update supplier balance
      if (purchase.supplierId != null && purchase.dueAmount > 0) {
        await _supplierRepo.adjustSupplierBalance(
          purchase.supplierId!,
          purchase.dueAmount,
          executor: txn,
        );
      }

      return id;
    });
  }

  // Get all purchases
  Future<List<Purchase>> getAllPurchases() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'purchases',
      orderBy: 'purchase_date DESC',
    );
    return maps.map((m) => Purchase.fromMap(m)).toList();
  }

  // Record purchase return atomically
  Future<int> addPurchaseReturn(
    PurchaseReturn ret,
    List<PurchaseItem> returnedItems,
  ) async {
    final Database db = await dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();

    return await db.transaction((txn) async {
      final id = await txn.insert('purchase_returns', ret.toMap());

      // 1. Deduct stock for returned items
      for (final item in returnedItems) {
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

      // 2. Deduct from supplier balance if supplier exists
      if (ret.supplierId != null) {
        await _supplierRepo.adjustSupplierBalance(
          ret.supplierId!,
          -ret.totalAmount,
          executor: txn,
        );
      }

      return id;
    });
  }

  // Get all purchase returns
  Future<List<PurchaseReturn>> getAllPurchaseReturns() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'purchase_returns',
      orderBy: 'return_date DESC',
    );
    return maps.map((m) => PurchaseReturn.fromMap(m)).toList();
  }

  // Get total purchases amount
  Future<double> getTotalPurchasesAmount() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> res = await db.rawQuery(
      'SELECT SUM(total_amount) as total FROM purchases',
    );
    return (res.first['total'] as num?)?.toDouble() ?? 0.0;
  }
}
