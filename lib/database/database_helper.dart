import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();

  factory DatabaseHelper() => _instance;

  /// Current SQLite schema version:
  /// - v6: Accessories categories, device compatibility & sellable variants
  /// - v7: Foreign keys enabled per connection, safe PRAGMA-checked migrations,
  ///       missing FK declarations for new installs, and performance indexes
  /// - v8: Per-variant buying_price for Weighted Average Cost (WAC) and
  ///       purchase_returns payable/pending-refund split columns
  /// - v9: Nullable balance_deducted and returned_cogs on sale_returns for
  ///       cumulative partial-return accounting without fabricating legacy values
  static const int schemaVersion = 9;

  static Database? _database;
  static Future<Database>? _initializingFuture;
  static String? _databasePathOverride;

  DatabaseHelper._internal() {
    // Initialize FFI factory for Windows desktop SQLite
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  /// Configures an isolated database path (e.g., [inMemoryDatabasePath] or a
  /// temporary file) for automated tests without touching the user database.
  @visibleForTesting
  static Future<void> configureForTesting({String? databasePath}) async {
    await closeAndResetForTesting();
    _databasePathOverride = databasePath;
  }

  /// Closes the active database connection and clears cached singleton state.
  @visibleForTesting
  static Future<void> closeAndResetForTesting() async {
    final inFlight = _initializingFuture;
    if (inFlight != null) {
      try {
        final db = await inFlight;
        if (db.isOpen) {
          await db.close();
        }
      } catch (_) {}
    }
    final existing = _database;
    if (existing != null && existing.isOpen) {
      await existing.close();
    }
    _database = null;
    _initializingFuture = null;
    _databasePathOverride = null;
  }

  Future<Database> get database async {
    final existing = _database;
    if (existing != null && existing.isOpen) {
      return existing;
    }

    final inFlight = _initializingFuture;
    if (inFlight != null) {
      return inFlight;
    }

    final future = _initDatabase();
    _initializingFuture = future;
    try {
      final db = await future;
      _database = db;
      return db;
    } finally {
      if (identical(_initializingFuture, future)) {
        _initializingFuture = null;
      }
    }
  }

  Future<Database> _initDatabase() async {
    final String path;
    final bool isInMemory = _databasePathOverride == inMemoryDatabasePath;
    if (_databasePathOverride != null) {
      path = _databasePathOverride!;
    } else {
      final dbPath = await databaseFactory.getDatabasesPath();
      path = join(dbPath, 'inventory.db');
    }

    final db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: !isInMemory,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _onCreate,
        onUpgrade: _upgradeDatabase,
      ),
    );

    return db;
  }

  Future<void> _onCreate(Database db, int version) async {
    await _createTables(db, version);
    await _createIndexes(db);
    await _seedDefaultReferenceData(db);
  }

  /// Returns whether SQLite foreign key enforcement is active on the current
  /// database connection.
  Future<bool> isForeignKeysEnabled() async {
    final db = await database;
    final rows = await db.rawQuery('PRAGMA foreign_keys');
    if (rows.isEmpty) return false;
    final val = rows.first.values.first;
    return (val as num?)?.toInt() == 1;
  }

  /// Runs a read-only `PRAGMA foreign_key_check` and returns any violations.
  Future<List<Map<String, Object?>>> runForeignKeyCheck() async {
    final db = await database;
    return await db.rawQuery('PRAGMA foreign_key_check');
  }

  Future<void> _createTables(DatabaseExecutor db, int version) async {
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
        buying_price REAL NOT NULL DEFAULT 0,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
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
        FOREIGN KEY (product_id) REFERENCES products(id),
        FOREIGN KEY (customer_id) REFERENCES customers(id)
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
        payable_reduced REAL NOT NULL DEFAULT 0,
        pending_refund_amount REAL NOT NULL DEFAULT 0,
        return_date TEXT NOT NULL,
        reason TEXT,
        items_json TEXT,
        FOREIGN KEY (purchase_id) REFERENCES purchases(id),
        FOREIGN KEY (supplier_id) REFERENCES suppliers(id)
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
        balance_deducted REAL,
        returned_cogs REAL,
        return_date TEXT NOT NULL,
        reason TEXT,
        items_json TEXT,
        FOREIGN KEY (sale_id) REFERENCES sales(id)
      )
    ''');

    // App Settings Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings(
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');

    debugPrint('Database tables verified/created for schema version $version');
  }

  /// Creates non-destructive indexes for frequently queried foreign keys,
  /// search fields, and date-range reporting columns.
  Future<void> _createIndexes(DatabaseExecutor db) async {
    const indexStatements = <String>[
      // Products & Variants lookups (barcode scanning, SKU, filtering)
      'CREATE INDEX IF NOT EXISTS idx_products_barcode ON products(barcode)',
      'CREATE INDEX IF NOT EXISTS idx_products_sku ON products(sku)',
      'CREATE INDEX IF NOT EXISTS idx_products_category ON products(category)',
      'CREATE INDEX IF NOT EXISTS idx_products_brand ON products(brand)',
      'CREATE INDEX IF NOT EXISTS idx_product_variants_product_id ON product_variants(product_id)',
      'CREATE INDEX IF NOT EXISTS idx_product_variants_barcode ON product_variants(barcode)',
      'CREATE INDEX IF NOT EXISTS idx_product_variants_sku ON product_variants(sku)',
      // Compatibility lookups
      'CREATE INDEX IF NOT EXISTS idx_device_models_brand_id ON device_models(brand_id)',
      'CREATE INDEX IF NOT EXISTS idx_product_compatibility_model_id ON product_compatibility(device_model_id)',
      // Sales & Returns reporting / filtering
      'CREATE INDEX IF NOT EXISTS idx_sales_sale_date ON sales(sale_date)',
      'CREATE INDEX IF NOT EXISTS idx_sales_customer_id ON sales(customer_id)',
      'CREATE INDEX IF NOT EXISTS idx_sales_product_id ON sales(product_id)',
      'CREATE INDEX IF NOT EXISTS idx_sales_invoice_no ON sales(invoice_no)',
      'CREATE INDEX IF NOT EXISTS idx_sales_is_returned ON sales(is_returned)',
      'CREATE INDEX IF NOT EXISTS idx_sale_returns_sale_id ON sale_returns(sale_id)',
      'CREATE INDEX IF NOT EXISTS idx_sale_returns_return_date ON sale_returns(return_date)',
      // Customer payments
      'CREATE INDEX IF NOT EXISTS idx_customer_payments_customer_id ON customer_payments(customer_id)',
      'CREATE INDEX IF NOT EXISTS idx_customer_payments_date ON customer_payments(payment_date)',
      // Purchases & Purchase Returns
      'CREATE INDEX IF NOT EXISTS idx_purchases_supplier_id ON purchases(supplier_id)',
      'CREATE INDEX IF NOT EXISTS idx_purchases_date ON purchases(purchase_date)',
      'CREATE INDEX IF NOT EXISTS idx_purchase_returns_purchase_id ON purchase_returns(purchase_id)',
      'CREATE INDEX IF NOT EXISTS idx_purchase_returns_supplier_id ON purchase_returns(supplier_id)',
      'CREATE INDEX IF NOT EXISTS idx_purchase_returns_date ON purchase_returns(return_date)',
      // Investments & Operating Expenses
      'CREATE INDEX IF NOT EXISTS idx_investments_date ON investments(date)',
      'CREATE INDEX IF NOT EXISTS idx_investments_type ON investments(type)',
      'CREATE INDEX IF NOT EXISTS idx_investments_product_id ON investments(product_id)',
    ];

    for (final sql in indexStatements) {
      await db.execute(sql);
    }
  }

  /// Returns the existing lowercase column names for [tableName] using
  /// `PRAGMA table_info`, avoiding blind `ALTER TABLE` error swallowing.
  Future<Set<String>> _getTableColumns(
    DatabaseExecutor db,
    String tableName,
  ) async {
    final rows = await db.rawQuery('PRAGMA table_info("$tableName")');
    return rows
        .map((r) => (r['name'] ?? '').toString().toLowerCase())
        .where((name) => name.isNotEmpty)
        .toSet();
  }

  /// Safely adds [columnName] with [columnDefinition] to [tableName] only if
  /// it does not already exist in `PRAGMA table_info`.
  Future<void> _addColumnIfMissing(
    DatabaseExecutor db, {
    required String tableName,
    required Set<String> existingColumns,
    required String columnName,
    required String columnDefinition,
  }) async {
    if (existingColumns.contains(columnName.toLowerCase())) return;
    await db.execute(
      'ALTER TABLE "$tableName" ADD COLUMN "$columnName" $columnDefinition',
    );
    existingColumns.add(columnName.toLowerCase());
  }

  /// Incremental, non-destructive migration path.
  /// Preserves all existing user data and never rebuilds or alters existing
  /// financial rows.
  Future<void> _upgradeDatabase(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    debugPrint('Upgrading database from version $oldVersion to $newVersion');

    // Incremental, idempotent migration for databases older than v7:
    // - Runs PRAGMA-checked table & column verification once (also repairs any
    //   legacy v6 DB where earlier double-quoted DEFAULT ALTERs silently failed)
    // - Adds all 26 non-destructive performance/FK indexes
    // - Seeds default reference data only if reference tables are empty
    // Note: Existing v6 tables are NOT rebuilt to avoid any risk to existing
    // user data. New installs receive full FK definitions in _createTables.
    if (oldVersion < 7) {
      await _ensureLegacyV6Schema(db);
      await _createIndexes(db);
      await _seedDefaultReferenceData(db);
    }

    // Additive v7 -> v8 migration:
    // - Adds `buying_price REAL NOT NULL DEFAULT 0` to `product_variants` and
    //   backfills existing variants from their parent product's `buying_price`.
    // - Adds `payable_reduced` and `pending_refund_amount` to `purchase_returns`
    //   so paid return portions stay explicitly tracked as pending supplier credit.
    if (oldVersion < 8) {
      final variantCols = await _getTableColumns(db, 'product_variants');
      final addedVariantBuyingPrice = !variantCols.contains('buying_price');
      await _addColumnIfMissing(
        db,
        tableName: 'product_variants',
        existingColumns: variantCols,
        columnName: 'buying_price',
        columnDefinition: 'REAL NOT NULL DEFAULT 0',
      );
      if (addedVariantBuyingPrice) {
        await db.execute('''
          UPDATE product_variants
          SET buying_price = COALESCE(
            (SELECT buying_price FROM products WHERE products.id = product_variants.product_id),
            0
          )
        ''');
      }

      final returnCols = await _getTableColumns(db, 'purchase_returns');
      await _addColumnIfMissing(
        db,
        tableName: 'purchase_returns',
        existingColumns: returnCols,
        columnName: 'payable_reduced',
        columnDefinition: 'REAL NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        tableName: 'purchase_returns',
        existingColumns: returnCols,
        columnName: 'pending_refund_amount',
        columnDefinition: 'REAL NOT NULL DEFAULT 0',
      );
    }

    // Additive v8 -> v9 migration:
    // - Adds nullable `balance_deducted REAL` and `returned_cogs REAL` to
    //   `sale_returns`. Existing pre-v9 rows remain NULL so unknown historical
    //   deductions and COGS stay distinguishable from explicit 0.0 values.
    if (oldVersion < 9) {
      final saleReturnCols = await _getTableColumns(db, 'sale_returns');
      await _addColumnIfMissing(
        db,
        tableName: 'sale_returns',
        existingColumns: saleReturnCols,
        columnName: 'balance_deducted',
        columnDefinition: 'REAL',
      );
      await _addColumnIfMissing(
        db,
        tableName: 'sale_returns',
        existingColumns: saleReturnCols,
        columnName: 'returned_cogs',
        columnDefinition: 'REAL',
      );
    }
  }

  Future<void> _ensureLegacyV6Schema(DatabaseExecutor db) async {
    // 1. Ensure all required tables exist (non-destructive IF NOT EXISTS)
    await _createTables(db, schemaVersion);

    // 2. Safely add any missing columns to products using PRAGMA table_info
    final productCols = await _getTableColumns(db, 'products');
    const expectedProductCols = <String, String>{
      'sku': 'TEXT',
      'brand': 'TEXT',
      'unit': "TEXT DEFAULT 'Pcs'",
      'image_path': 'TEXT',
      'variants_json': 'TEXT',
      'device_type': "TEXT DEFAULT 'universal'",
      'specifications_json': 'TEXT',
    };
    for (final entry in expectedProductCols.entries) {
      await _addColumnIfMissing(
        db,
        tableName: 'products',
        existingColumns: productCols,
        columnName: entry.key,
        columnDefinition: entry.value,
      );
    }

    // 3. Safely add any missing columns to sales using PRAGMA table_info
    final salesCols = await _getTableColumns(db, 'sales');
    const expectedSalesCols = <String, String>{
      'invoice_no': 'TEXT',
      'customer_id': 'INTEGER',
      'buying_price': 'REAL DEFAULT 0',
      'subtotal': 'REAL DEFAULT 0',
      'discount': 'REAL DEFAULT 0',
      'tax': 'REAL DEFAULT 0',
      'paid_amount': 'REAL DEFAULT 0',
      'due_amount': 'REAL DEFAULT 0',
      'payment_method': "TEXT DEFAULT 'Cash'",
      'payment_status': "TEXT DEFAULT 'Paid'",
      'customer_phone': 'TEXT',
      'customer_address': 'TEXT',
      'items_json': 'TEXT',
      'is_returned': 'INTEGER DEFAULT 0',
    };
    for (final entry in expectedSalesCols.entries) {
      await _addColumnIfMissing(
        db,
        tableName: 'sales',
        existingColumns: salesCols,
        columnName: entry.key,
        columnDefinition: entry.value,
      );
    }
  }

  Future<void> _seedDefaultReferenceData(DatabaseExecutor db) async {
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
  /// and compatibility lists atomically in a single transaction.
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
      await _seedDefaultReferenceData(txn);
    });
  }
}
