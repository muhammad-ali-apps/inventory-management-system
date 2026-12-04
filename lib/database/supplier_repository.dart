import 'package:sqflite/sqflite.dart';
import '../models/supplier_model.dart';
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

  // Delete supplier
  Future<int> deleteSupplier(int id) async {
    Database db = await dbHelper.database;
    return await db.delete('suppliers', where: 'id = ?', whereArgs: [id]);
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
