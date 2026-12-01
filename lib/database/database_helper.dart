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
        version: 6, // v6: Accessories categories, device compatibility & sellable variants
        onCreate: _createTables,
        onUpgrade: _upgradeDatabase,
      ),
    );

    // Ensure all tables, columns, and reference master lists exist safely
    await _ensureAllTablesAndColumns(db);

    return db;
  }

  Future<void> _createTables(Database db, int version) async {
    // Products Table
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
        device_type TEXT DEFAULT 'universal',
        specifications_json TEXT,
        created_at TEXT,
        updated_at TEXT
      )
    ''');

    // Managed Accessory Categories Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS accessory_categories(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        group_type TEXT NOT NULL DEFAULT 'mobile',
        is_default INTEGER DEFAULT 0,
        created_at TEXT
      )
    ''');

    // Compatibility Device Brands Master List
    await db.execute('''
      CREATE TABLE IF NOT EXISTS device_brands(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        device_type TEXT NOT NULL DEFAULT 'both',
        created_at TEXT
      )
    ''');

    // Compatibility Device Models Master List (reference models only, not inventory)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS device_models(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        brand_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        device_type TEXT NOT NULL DEFAULT 'mobile',
        created_at TEXT,
        UNIQUE(brand_id, name, device_type),
        FOREIGN KEY (brand_id) REFERENCES device_brands(id) ON DELETE CASCADE
      )
    ''');

    // Product-to-Compatible-Model Many-to-Many Mapping
    await db.execute('''
      CREATE TABLE IF NOT EXISTS product_compatibility(
        product_id INTEGER NOT NULL,
        device_model_id INTEGER NOT NULL,
        PRIMARY KEY (product_id, device_model_id),
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE,
        FOREIGN KEY (device_model_id) REFERENCES device_models(id) ON DELETE CASCADE
      )
    ''');

    // Sellable Product Variants Table (optional per-variant SKU, barcode & stock)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS product_variants(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        variant_label TEXT NOT NULL,
        color TEXT,
        connector_type TEXT,
        cable_length TEXT,
        wattage TEXT,
        other_option TEXT,
        sku TEXT,
        barcode TEXT,
        stock_quantity INTEGER DEFAULT 0,
        price_adjustment REAL DEFAULT 0,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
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
    await _createTables(db, 6);

    // 2. Safely add missing columns to products table
    final productColumns = [
      'ALTER TABLE products ADD COLUMN sku TEXT',
      'ALTER TABLE products ADD COLUMN brand TEXT',
      'ALTER TABLE products ADD COLUMN unit TEXT DEFAULT "Pcs"',
      'ALTER TABLE products ADD COLUMN image_path TEXT',
      'ALTER TABLE products ADD COLUMN variants_json TEXT',
      'ALTER TABLE products ADD COLUMN device_type TEXT DEFAULT "universal"',
      'ALTER TABLE products ADD COLUMN specifications_json TEXT',
    ];
    for (var sql in productColumns) {
      try {
        await db.execute(sql);
      } catch (_) {}
    }

    // 3. Safely add missing columns to sales table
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

    // 4. Seed default accessory categories & compatibility reference lists once if empty
    await _seedDefaultReferenceData(db);
  }

  Future<void> _seedDefaultReferenceData(Database db) async {
    final nowIso = DateTime.now().toIso8601String();

    // Seed accessory categories only if table is empty
    final catCountRes = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM accessory_categories',
    );
    final catCount = (catCountRes.first['cnt'] as num?)?.toInt() ?? 0;
    if (catCount == 0) {
      final defaultCategories = <Map<String, dynamic>>[
        // Mobile Accessories
        {'name': 'Mobile Covers', 'group_type': 'mobile'},
        {'name': 'Screen Protectors', 'group_type': 'mobile'},
        {'name': 'Chargers & Adapters', 'group_type': 'mobile'},
        {'name': 'USB Cables', 'group_type': 'mobile'},
        {'name': 'Earphones & Headphones', 'group_type': 'mobile'},
        {'name': 'Power Banks', 'group_type': 'mobile'},
        {'name': 'Speakers', 'group_type': 'mobile'},
        {'name': 'Mobile Stands', 'group_type': 'mobile'},
        // Laptop Accessories
        {'name': 'Laptop Chargers', 'group_type': 'laptop'},
        {'name': 'Laptop Bags', 'group_type': 'laptop'},
        {'name': 'Keyboards & Mice', 'group_type': 'laptop'},
        {'name': 'Laptop Cooling Pads', 'group_type': 'laptop'},
        {'name': 'Laptop Batteries', 'group_type': 'laptop'},
        {'name': 'RAM & SSD Accessories', 'group_type': 'laptop'},
        {'name': 'USB Hubs & Adapters', 'group_type': 'laptop'},
        {'name': 'Laptop Stands', 'group_type': 'laptop'},
      ];

      final batch = db.batch();
      for (final c in defaultCategories) {
        batch.insert(
          'accessory_categories',
          {
            'name': c['name'],
            'group_type': c['group_type'],
            'is_default': 1,
            'created_at': nowIso,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      await batch.commit(noResult: true);
    }

    // Seed compatibility device brands & reference models only if table is empty
    final brandCountRes = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM device_brands',
    );
    final brandCount = (brandCountRes.first['cnt'] as num?)?.toInt() ?? 0;
    if (brandCount == 0) {
      final Map<String, Map<String, dynamic>> defaultBrands = {
        'Apple': {
          'device_type': 'both',
          'mobile': [
            'iPhone 13',
            'iPhone 14',
            'iPhone 15',
            'iPhone 15 Pro',
            'iPhone 15 Pro Max',
            'iPhone 16',
            'iPhone 16 Pro Max',
          ],
          'laptop': [
            'MacBook Air M1 (13")',
            'MacBook Air M2 / M3 (13")',
            'MacBook Pro 14"',
            'MacBook Pro 16"',
          ],
        },
        'Samsung': {
          'device_type': 'both',
          'mobile': [
            'Galaxy S23',
            'Galaxy S24',
            'Galaxy S24 Ultra',
            'Galaxy A15',
            'Galaxy A35',
            'Galaxy A55',
          ],
          'laptop': ['Galaxy Book 3', 'Galaxy Book 4'],
        },
        'Xiaomi': {
          'device_type': 'mobile',
          'mobile': ['Redmi Note 12', 'Redmi Note 13', 'Redmi 13C', 'Xiaomi 14'],
        },
        'Infinix': {
          'device_type': 'mobile',
          'mobile': ['Hot 40', 'Note 30', 'Note 40', 'Zero 30'],
        },
        'Tecno': {
          'device_type': 'mobile',
          'mobile': ['Spark 20', 'Camon 20', 'Camon 30'],
        },
        'Vivo': {
          'device_type': 'mobile',
          'mobile': ['Vivo Y27', 'Vivo Y36', 'Vivo V29', 'Vivo V30'],
        },
        'Oppo': {
          'device_type': 'mobile',
          'mobile': ['Oppo A58', 'Oppo A78', 'Reno 11'],
        },
        'Realme': {
          'device_type': 'mobile',
          'mobile': ['Realme C55', 'Realme C67', 'Realme 12'],
        },
        'OnePlus': {
          'device_type': 'mobile',
          'mobile': ['OnePlus 11', 'OnePlus 12', 'Nord CE 3'],
        },
        'Google': {
          'device_type': 'mobile',
          'mobile': ['Pixel 7', 'Pixel 8', 'Pixel 8 Pro'],
        },
        'Dell': {
          'device_type': 'laptop',
          'laptop': [
            'Latitude 5420 / 5430',
            'Inspiron 15 3520',
            'XPS 13',
            'XPS 15',
          ],
        },
        'HP': {
          'device_type': 'laptop',
          'laptop': [
            'EliteBook 840 G7/G8',
            'ProBook 450 G8/G9',
            'Pavilion 15',
            'Victus 15',
          ],
        },
        'Lenovo': {
          'device_type': 'laptop',
          'laptop': [
            'ThinkPad X1 Carbon',
            'ThinkPad T14',
            'IdeaPad 3 / 5',
            'Legion 5',
          ],
        },
        'Asus': {
          'device_type': 'laptop',
          'laptop': ['VivoBook 15', 'ZenBook 14', 'TUF Gaming F15'],
        },
        'Acer': {
          'device_type': 'laptop',
          'laptop': ['Aspire 5', 'Nitro 5', 'Swift 3'],
        },
      };

      for (final entry in defaultBrands.entries) {
        final brandId = await db.insert(
          'device_brands',
          {
            'name': entry.key,
            'device_type': entry.value['device_type'],
            'created_at': nowIso,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (brandId > 0) {
          final mobileModels =
              (entry.value['mobile'] as List<String>?) ?? const [];
          final laptopModels =
              (entry.value['laptop'] as List<String>?) ?? const [];
          final batch = db.batch();
          for (final model in mobileModels) {
            batch.insert(
              'device_models',
              {
                'brand_id': brandId,
                'name': model,
                'device_type': 'mobile',
                'created_at': nowIso,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
          for (final model in laptopModels) {
            batch.insert(
              'device_models',
              {
                'brand_id': brandId,
                'name': model,
                'device_type': 'laptop',
                'created_at': nowIso,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
          await batch.commit(noResult: true);
        }
      }
    }
  }

  /// Clears all user and transactional data across every table in SQLite,
  /// resets auto-increment counters, and re-seeds default reference categories
  /// and compatibility lists so the app remains immediately usable.
  Future<void> resetAllData() async {
    final db = await database;
    const tablesToClear = [
      'product_compatibility',
      'product_variants',
      'sale_returns',
      'purchase_returns',
      'customer_payments',
      'sales',
      'purchases',
      'investments',
      'products',
      'customers',
      'suppliers',
      'accessory_categories',
      'device_models',
      'device_brands',
      'app_settings',
    ];

    await db.transaction((txn) async {
      for (final table in tablesToClear) {
        await txn.delete(table);
      }
      try {
        await txn.delete('sqlite_sequence');
      } catch (_) {}
    });

    await _seedDefaultReferenceData(db);
  }
}
