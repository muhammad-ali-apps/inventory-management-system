import 'package:sqflite/sqflite.dart';
import '../models/customer_model.dart';
import 'database_helper.dart';

class CustomerRepository {
  final DatabaseHelper dbHelper = DatabaseHelper();

  // Add customer
  Future<int> addCustomer(Customer customer) async {
    Database db = await dbHelper.database;
    return await db.insert('customers', customer.toMap());
  }

  // Get all customers
  Future<List<Customer>> getAllCustomers() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'customers',
      orderBy: 'name ASC',
    );
    return maps.map((m) => Customer.fromMap(m)).toList();
  }

  // Get customer by ID
  Future<Customer?> getCustomerById(int id) async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'customers',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (maps.isNotEmpty) {
      return Customer.fromMap(maps.first);
    }
    return null;
  }

  // Get customers with Udhaar (outstanding balance > 0)
  Future<List<Customer>> getUdhaarCustomers() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'customers',
      where: 'outstanding_balance > 0',
      orderBy: 'outstanding_balance DESC',
    );
    return maps.map((m) => Customer.fromMap(m)).toList();
  }

  // Update customer
  Future<int> updateCustomer(Customer customer) async {
    Database db = await dbHelper.database;
    return await db.update(
      'customers',
      customer.toMap(),
      where: 'id = ?',
      whereArgs: [customer.id],
    );
  }

  // Delete customer
  Future<int> deleteCustomer(int id) async {
    Database db = await dbHelper.database;
    return await db.delete('customers', where: 'id = ?', whereArgs: [id]);
  }

  // Adjust customer balance and total spent
  Future<void> adjustCustomerBalance(
    int customerId,
    double balanceDelta,
    double spentDelta, {
    DatabaseExecutor? executor,
  }) async {
    final DatabaseExecutor db = executor ?? await dbHelper.database;
    await db.rawUpdate('''
      UPDATE customers 
      SET outstanding_balance = MAX(0, outstanding_balance + ?),
          total_spent = MAX(0, total_spent + ?)
      WHERE id = ?
    ''', [balanceDelta, spentDelta, customerId]);
  }

  // Record customer payment (Khata Vasooli) atomically
  Future<int> recordPayment(CustomerPayment payment) async {
    final Database db = await dbHelper.database;
    return await db.transaction((txn) async {
      // 1. Insert payment record
      final id = await txn.insert('customer_payments', payment.toMap());

      // 2. Reduce customer's outstanding balance
      await txn.rawUpdate('''
        UPDATE customers
        SET outstanding_balance = MAX(0, outstanding_balance - ?)
        WHERE id = ?
      ''', [payment.amount, payment.customerId]);

      return id;
    });
  }

  // Get payment history for customer
  Future<List<CustomerPayment>> getCustomerPayments(int customerId) async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'customer_payments',
      where: 'customer_id = ?',
      whereArgs: [customerId],
      orderBy: 'payment_date DESC',
    );
    return maps.map((m) => CustomerPayment.fromMap(m)).toList();
  }

  // Get total outstanding Udhaar balance across all customers
  Future<double> getTotalUdhaarBalance() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> res = await db.rawQuery(
      'SELECT SUM(outstanding_balance) as total FROM customers WHERE outstanding_balance > 0',
    );
    return (res.first['total'] as num?)?.toDouble() ?? 0.0;
  }
}
