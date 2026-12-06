import 'package:sqflite/sqflite.dart';
import '../models/supplier_model.dart';
import '../utils/inventory_exceptions.dart';
import 'database_helper.dart';

class SupplierRepository {
  final DatabaseHelper dbHelper = DatabaseHelper();

  // Add supplier
  Future<int> addSupplier(Supplier supplier) async {
    Database db = await dbHelper.database;
    return await db.insert('suppliers', supplier.toMap());
  }

  // Get all suppliers
  Future<List<Supplier>> getAllSuppliers() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'suppliers',
      orderBy: 'name ASC',
    );
    return maps.map((m) => Supplier.fromMap(m)).toList();
  }

  // Get supplier by ID
  Future<Supplier?> getSupplierById(int id) async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'suppliers',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (maps.isNotEmpty) {
      return Supplier.fromMap(maps.first);
    }
    return null;
  }

  // Update supplier
  Future<int> updateSupplier(Supplier supplier) async {
    Database db = await dbHelper.database;
    return await db.update(
      'suppliers',
      supplier.toMap(),
      where: 'id = ?',
      whereArgs: [supplier.id],
    );
  }

  // Delete supplier directly (preserves SQLite FK constraint behavior)
  Future<int> deleteSupplier(int id) async {
    Database db = await dbHelper.database;
    return await db.delete('suppliers', where: 'id = ?', whereArgs: [id]);
  }

  /// Checks purchases, purchase returns, and outstanding balance that prevent
  /// safe deletion of supplier [supplierId].
  Future<Map<String, int>> getSupplierDeletionBlockers(
    int supplierId, {
    DatabaseExecutor? executor,
  }) async {
    final DatabaseExecutor exec = executor ?? await dbHelper.database;
    final blockers = <String, int>{};

    final purchaseCount = Sqflite.firstIntValue(
          await exec.rawQuery(
            'SELECT COUNT(*) FROM purchases WHERE supplier_id = ?',
            [supplierId],
          ),
        ) ??
        0;
    if (purchaseCount > 0) blockers['purchase order(s)'] = purchaseCount;

    final returnCount = Sqflite.firstIntValue(
          await exec.rawQuery(
            'SELECT COUNT(*) FROM purchase_returns WHERE supplier_id = ?',
            [supplierId],
          ),
        ) ??
        0;
    if (returnCount > 0) blockers['purchase return(s)'] = returnCount;

    return blockers;
  }

  /// Safely deletes supplier [id] only when no purchase orders, purchase
  /// returns, or unpaid payable balance remain. Throws [RecordInUseException]
  /// with a clear, user-friendly explanation when deletion is blocked.
  Future<int> deleteSupplierSafely(int id) async {
    final Database db = await dbHelper.database;
    try {
      return await db.transaction((txn) async {
        final rows = await txn.query(
          'suppliers',
          columns: ['id', 'name', 'balance'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) return 0;
        final name = (rows.first['name'] ?? 'Supplier #$id').toString();
        final balance = (rows.first['balance'] as num?)?.toDouble() ?? 0.0;

        final blockers = await getSupplierDeletionBlockers(id, executor: txn);
        if (blockers.isNotEmpty) {
          throw RecordInUseException(
            entityType: 'Supplier',
            entityName: name,
            referenceCounts: blockers,
          );
        }
        if (balance > 0.009) {
          throw RecordInUseException(
            entityType: 'Supplier',
            entityName: name,
            customReason:
                'Supplier "$name" cannot be deleted while an outstanding payable balance of ${balance.toStringAsFixed(2)} remains.',
          );
        }

        return await txn.delete('suppliers', where: 'id = ?', whereArgs: [id]);
      });
    } on DatabaseException catch (_) {
      throw RecordInUseException(
        entityType: 'Supplier',
        entityName: 'Supplier #$id',
        customReason:
            'This supplier cannot be deleted because historical purchase records still reference it.',
      );
    }
  }

  // Adjust supplier balance (e.g. increase on unpaid purchase, decrease on payment/return)
  Future<void> adjustSupplierBalance(
    int supplierId,
    double delta, {
    DatabaseExecutor? executor,
  }) async {
    final DatabaseExecutor db = executor ?? await dbHelper.database;
    await db.rawUpdate('''
      UPDATE suppliers 
      SET balance = MAX(0, balance + ?)
      WHERE id = ?
    ''', [delta, supplierId]);
  }

  // Get total payable balance to all suppliers
  Future<double> getTotalSupplierBalance() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> res = await db.rawQuery(
      'SELECT SUM(balance) as total FROM suppliers WHERE balance > 0',
    );
    return (res.first['total'] as num?)?.toDouble() ?? 0.0;
  }
}
