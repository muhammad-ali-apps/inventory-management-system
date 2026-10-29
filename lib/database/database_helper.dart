import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();

  factory DatabaseHelper() => _instance;

  static Database? _database;

  DatabaseHelper._internal() {
    // Initialize database factory for Windows
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await databaseFactory.getDatabasesPath();
    final path = join(dbPath, 'inventory.db');

    final db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 5, // Increment version for advanced POS, customers, suppliers & purchases
        onCreate: _createTables,
        onUpgrade: _upgradeDatabase,
      ),
    );

    // Ensure all tables and columns exist dynamically
    await _ensureAllTablesAndColumns(db);

    return db;
  }

  Future<void> _createTables(Database db, int version) async {
    // Products Table with SKU, barcode, brand, unit, image, variants
    await db.execute('''
      CREATE TABLE IF NOT EXISTS products(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        sku TEXT,
        barcode TEXT,
        category TEXT,
        brand TEXT,
        unit TEXT DEFAULT 'Pcs',
        current_quantity INTEGER DEFAULT 0,
        min_stock_level INTEGER DEFAULT 5,
        max_stock_level INTEGER DEFAULT 100,
        buying_price REAL NOT NULL,
        selling_price REAL NOT NULL,
        image_path TEXT,
        variants_json TEXT,
        description TEXT,
        created_at TEXT,
        updated_at TEXT
      )
    ''');

    // Sales Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sales(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_no TEXT,
        customer_id INTEGER,
        product_id INTEGER,
        product_name TEXT,
        quantity INTEGER,
        unit_price REAL,
        buying_price REAL DEFAULT 0,
        subtotal REAL DEFAULT 0,
        discount REAL DEFAULT 0,
        tax REAL DEFAULT 0,
        total_amount REAL,
        paid_amount REAL DEFAULT 0,
        due_amount REAL DEFAULT 0,
        profit REAL DEFAULT 0,
        payment_method TEXT DEFAULT 'Cash',
        payment_status TEXT DEFAULT 'Paid',
        sale_date TEXT,
        customer_name TEXT,
        customer_phone TEXT,
        customer_address TEXT,
        items_json TEXT,
        is_returned INTEGER DEFAULT 0,
        FOREIGN KEY (product_id) REFERENCES products(id)
      )
    ''');

    // Investments Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS investments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        description TEXT NOT NULL,
        amount REAL NOT NULL,
        type TEXT NOT NULL,
        product_id INTEGER,
        date TEXT NOT NULL,
        notes TEXT,
        FOREIGN KEY (product_id) REFERENCES products(id)
      )
    ''');

    // Customers Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS customers(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT,
        email TEXT,
        address TEXT,
        outstanding_balance REAL DEFAULT 0,
        total_spent REAL DEFAULT 0,
        created_at TEXT
      )
    ''');

    // Customer Payments (Udhaar / Khata) Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS customer_payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id INTEGER NOT NULL,
        amount REAL NOT NULL,
        payment_method TEXT DEFAULT 'Cash',
        payment_date TEXT NOT NULL,
        notes TEXT,
        created_at TEXT,
        FOREIGN KEY (customer_id) REFERENCES customers(id)
      )
    ''');

    // Suppliers Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS suppliers(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        company TEXT,
        phone TEXT,
        email TEXT,
        address TEXT,
        balance REAL DEFAULT 0,
        created_at TEXT
      )
    ''');

    // Purchases Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchases(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        supplier_id INTEGER,
        supplier_name TEXT,
        invoice_no TEXT,
        total_amount REAL NOT NULL,
        paid_amount REAL NOT NULL,
        due_amount REAL NOT NULL,
        payment_status TEXT,
        payment_method TEXT,
        purchase_date TEXT NOT NULL,
        notes TEXT,
        items_json TEXT,
        FOREIGN KEY (supplier_id) REFERENCES suppliers(id)
      )
    ''');

    // Purchase Returns Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchase_returns(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchase_id INTEGER,
        supplier_id INTEGER,
        supplier_name TEXT,
        total_amount REAL NOT NULL,
        return_date TEXT NOT NULL,
        reason TEXT,
        items_json TEXT
      )
    ''');

    // Sale Returns Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sale_returns(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL,
        invoice_no TEXT,
        customer_name TEXT,
        total_refund REAL NOT NULL,
        return_date TEXT NOT NULL,
        reason TEXT,
        items_json TEXT
      )
    ''');

    // App Settings Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings(
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');

    print("✅ All tables created successfully for Version: $version");
  }

  Future<void> _upgradeDatabase(Database db, int oldVersion, int newVersion) async {
    print("🔄 Upgrading database from version $oldVersion to $newVersion");
    await _ensureAllTablesAndColumns(db);
  }

  Future<void> _ensureAllTablesAndColumns(Database db) async {
    // 1. Ensure all tables exist
    await _createTables(db, 5);

    // 2. Dynamically add missing columns to products table safely
    final productColumns = [
      'ALTER TABLE products ADD COLUMN sku TEXT',
      'ALTER TABLE products ADD COLUMN brand TEXT',
      'ALTER TABLE products ADD COLUMN unit TEXT DEFAULT "Pcs"',
      'ALTER TABLE products ADD COLUMN image_path TEXT',
      'ALTER TABLE products ADD COLUMN variants_json TEXT',
    ];
    for (var sql in productColumns) {
      try {
        await db.execute(sql);
      } catch (_) {}
    }

    // 3. Dynamically add missing columns to sales table safely
    final salesColumns = [
      'ALTER TABLE sales ADD COLUMN invoice_no TEXT',
      'ALTER TABLE sales ADD COLUMN customer_id INTEGER',
      'ALTER TABLE sales ADD COLUMN subtotal REAL DEFAULT 0',
      'ALTER TABLE sales ADD COLUMN discount REAL DEFAULT 0',
      'ALTER TABLE sales ADD COLUMN tax REAL DEFAULT 0',
      'ALTER TABLE sales ADD COLUMN paid_amount REAL DEFAULT 0',
      'ALTER TABLE sales ADD COLUMN due_amount REAL DEFAULT 0',
      'ALTER TABLE sales ADD COLUMN payment_method TEXT DEFAULT "Cash"',
      'ALTER TABLE sales ADD COLUMN payment_status TEXT DEFAULT "Paid"',
      'ALTER TABLE sales ADD COLUMN items_json TEXT',
      'ALTER TABLE sales ADD COLUMN is_returned INTEGER DEFAULT 0',
    ];
    for (var sql in salesColumns) {
      try {
        await db.execute(sql);
      } catch (_) {}
    }
  }
}
