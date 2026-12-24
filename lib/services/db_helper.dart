import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'user_data.dart';

class DBHelper {
  static const _dbName = 'smartstock.db';
  static const _dbVersion = 4;
  static Database? _database;
  DBHelper._privateConstructor();
  static final DBHelper instance = DBHelper._privateConstructor();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final path = join(documentsDirectory.path, _dbName);
    final db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    
    // Migration sonrası kolonları kontrol et ve ekle
    await _ensureColumnsExist(db);
    
    return db;
  }

  Future<void> _ensureColumnsExist(DatabaseExecutor db) async {
    try {
      // products tablosundaki kolonları kontrol et
      final productsTableInfo = await db.rawQuery('PRAGMA table_info(products)');
      final productsColumnNames = productsTableInfo.map((row) => row['name'] as String).toSet();
      
      // brand_id kolonu yoksa ekle
      if (!productsColumnNames.contains('brand_id')) {
        try {
          await db.execute('ALTER TABLE products ADD COLUMN brand_id INTEGER');
          debugPrint('brand_id kolonu eklendi');
        } catch (e) {
          if (e.toString().contains('duplicate column')) {
            debugPrint('brand_id kolonu zaten mevcut');
          } else {
            debugPrint('brand_id kolonu eklenirken hata: $e');
          }
        }
      }
      
      // model kolonu yoksa ekle
      if (!productsColumnNames.contains('model')) {
        try {
          await db.execute('ALTER TABLE products ADD COLUMN model TEXT');
          debugPrint('model kolonu eklendi');
        } catch (e) {
          if (e.toString().contains('duplicate column')) {
            debugPrint('model kolonu zaten mevcut');
          } else {
            debugPrint('model kolonu eklenirken hata: $e');
          }
        }
      }
      
      // Silinen ürünler geçmişleri için işaretlenerek saklanır.
      if (!productsColumnNames.contains('deleted_at')) {
        await db.execute('ALTER TABLE products ADD COLUMN deleted_at TEXT');
      }

      // user_id kolonu yoksa ekle (products)
      if (!productsColumnNames.contains('user_id')) {
        try {
          await db.execute('ALTER TABLE products ADD COLUMN user_id TEXT');
          debugPrint('user_id kolonu products tablosuna eklendi');
        } catch (e) {
          if (e.toString().contains('duplicate column')) {
            debugPrint('user_id kolonu products tablosunda zaten mevcut');
          } else {
            debugPrint('user_id kolonu products tablosuna eklenirken hata: $e');
          }
        }
      }
      
      // categories tablosundaki kolonları kontrol et
      final categoriesTableInfo = await db.rawQuery('PRAGMA table_info(categories)');
      final categoriesColumnNames = categoriesTableInfo.map((row) => row['name'] as String).toSet();
      
      if (!categoriesColumnNames.contains('user_id')) {
        try {
          await db.execute('ALTER TABLE categories ADD COLUMN user_id TEXT');
          debugPrint('user_id kolonu categories tablosuna eklendi');
        } catch (e) {
          if (e.toString().contains('duplicate column')) {
            debugPrint('user_id kolonu categories tablosunda zaten mevcut');
          } else {
            debugPrint('user_id kolonu categories tablosuna eklenirken hata: $e');
          }
        }
      }
      
      // brands tablosundaki kolonları kontrol et
      final brandsTableInfo = await db.rawQuery('PRAGMA table_info(brands)');
      final brandsColumnNames = brandsTableInfo.map((row) => row['name'] as String).toSet();
      
      if (!brandsColumnNames.contains('user_id')) {
        try {
          await db.execute('ALTER TABLE brands ADD COLUMN user_id TEXT');
          debugPrint('user_id kolonu brands tablosuna eklendi');
        } catch (e) {
          if (e.toString().contains('duplicate column')) {
            debugPrint('user_id kolonu brands tablosunda zaten mevcut');
          } else {
            debugPrint('user_id kolonu brands tablosuna eklenirken hata: $e');
          }
        }
      }
      
      // stock_history tablosundaki kolonları kontrol et
      final stockHistoryTableInfo = await db.rawQuery('PRAGMA table_info(stock_history)');
      final stockHistoryColumnNames = stockHistoryTableInfo.map((row) => row['name'] as String).toSet();
      
      if (!stockHistoryColumnNames.contains('user_id')) {
        try {
          await db.execute('ALTER TABLE stock_history ADD COLUMN user_id TEXT');
          debugPrint('user_id kolonu stock_history tablosuna eklendi');
        } catch (e) {
          if (e.toString().contains('duplicate column')) {
            debugPrint('user_id kolonu stock_history tablosunda zaten mevcut');
          } else {
            debugPrint('user_id kolonu stock_history tablosuna eklenirken hata: $e');
          }
        }
      }
      
      // price_history tablosundaki kolonları kontrol et
      try {
        final priceHistoryTableInfo = await db.rawQuery('PRAGMA table_info(price_history)');
        final priceHistoryColumnNames = priceHistoryTableInfo.map((row) => row['name'] as String).toSet();
        
        if (!priceHistoryColumnNames.contains('user_id')) {
          try {
            await db.execute('ALTER TABLE price_history ADD COLUMN user_id TEXT');
            debugPrint('user_id kolonu price_history tablosuna eklendi');
          } catch (e) {
            if (e.toString().contains('duplicate column')) {
              debugPrint('user_id kolonu price_history tablosunda zaten mevcut');
            } else {
              debugPrint('user_id kolonu price_history tablosuna eklenirken hata: $e');
            }
          }
        }
      } catch (e) {
        // price_history tablosu yoksa sessizce devam et
        debugPrint('price_history tablosu kontrol edilemedi: $e');
      }
    } catch (e) {
      debugPrint('Kolon kontrolü hatası: $e');
    }
  }

  // Marka adı hesap içinde benzersizdir; iki hesap aynı adı kullanabilir.
  static const _brandNameIndex =
      'CREATE UNIQUE INDEX brands_user_name ON brands(user_id, name)';

  FutureOr<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL
      );
    ''');

    await db.execute('''
      CREATE TABLE products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        barcode TEXT,
        category_id INTEGER,
        stock INTEGER NOT NULL DEFAULT 0,
        purchase_price REAL NOT NULL DEFAULT 0,
        sale_price REAL NOT NULL DEFAULT 0,
        image_path TEXT,
        description TEXT,
        created_at TEXT,
        updated_at TEXT,
        FOREIGN KEY(category_id) REFERENCES categories(id)
      );
    ''');

    await db.execute('''
      CREATE TABLE stock_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        type TEXT NOT NULL,
        amount INTEGER NOT NULL,
        date TEXT,
        note TEXT,
        FOREIGN KEY(product_id) REFERENCES products(id)
      );
    ''');

    await db.execute('''
      CREATE TABLE brands (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        user_id TEXT
      );
    ''');
    await db.execute(_brandNameIndex);

    await db.execute('''
      CREATE TABLE price_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        old_purchase_price REAL,
        new_purchase_price REAL,
        old_sale_price REAL,
        new_sale_price REAL,
        date TEXT,
        FOREIGN KEY(product_id) REFERENCES products(id)
      );
    ''');

    // Seed default category
    await db.insert('categories', {'name': 'Default'});
  }

  FutureOr<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      try {
        // Add brands table
        await db.execute('''
          CREATE TABLE IF NOT EXISTS brands (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL UNIQUE
          );
        ''');

        // Add price_history table
        await db.execute('''
          CREATE TABLE IF NOT EXISTS price_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            product_id INTEGER NOT NULL,
            old_purchase_price REAL,
            new_purchase_price REAL,
            old_sale_price REAL,
            new_sale_price REAL,
            date TEXT,
            FOREIGN KEY(product_id) REFERENCES products(id)
          );
        ''');

        // Add brand_id and model columns to products table
        final tableInfo = await db.rawQuery('PRAGMA table_info(products)');
        final columnNames = tableInfo.map((row) => row['name'] as String).toSet();
        
        if (!columnNames.contains('brand_id')) {
          try {
            await db.execute('ALTER TABLE products ADD COLUMN brand_id INTEGER');
            debugPrint('brand_id column added in migration');
          } catch (e) {
            debugPrint('brand_id column might already exist: $e');
          }
        }
        
        if (!columnNames.contains('model')) {
          try {
            await db.execute('ALTER TABLE products ADD COLUMN model TEXT');
            debugPrint('model column added in migration');
          } catch (e) {
            debugPrint('model column might already exist: $e');
          }
        }
      } catch (e) {
        debugPrint('Migration error: $e');
      }
    }
    
    if (oldVersion < 3) {
      try {
        // Add user_id columns to all tables
        await db.execute('ALTER TABLE products ADD COLUMN user_id TEXT');
        await db.execute('ALTER TABLE categories ADD COLUMN user_id TEXT');
        await db.execute('ALTER TABLE brands ADD COLUMN user_id TEXT');
        await db.execute('ALTER TABLE stock_history ADD COLUMN user_id TEXT');
        try {
          await db.execute('ALTER TABLE price_history ADD COLUMN user_id TEXT');
        } catch (e) {
          debugPrint('price_history user_id might already exist: $e');
        }
        debugPrint('user_id columns added in migration to version 3');
      } catch (e) {
        debugPrint('Migration to version 3 error: $e');
      }
    }

    if (oldVersion < 4) {
      await _ensureColumnsExist(db);
      // Marka adındaki hesaplar arası benzersizlik kaldırılır.
      await db.execute('''
        CREATE TABLE brands_new (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          user_id TEXT
        );
      ''');
      await db.execute(
        'INSERT INTO brands_new (id, name, user_id) '
        'SELECT id, name, user_id FROM brands',
      );
      await db.execute('DROP TABLE brands');
      await db.execute('ALTER TABLE brands_new RENAME TO brands');
      await db.execute(_brandNameIndex);
      // Eski sürümler fiyat geçmişine hesap bilgisi yazmıyordu.
      await db.execute(
        'UPDATE price_history SET user_id = (SELECT user_id FROM products '
        'WHERE products.id = price_history.product_id) WHERE user_id IS NULL',
      );
    }
  }

  Future<int> insert(String table, Map<String, dynamic> values) async {
    final db = await database;
    return await db.insert(table, values);
  }

  Future<int> update(
    String table,
    Map<String, dynamic> values,
    String where,
    List<dynamic> whereArgs,
  ) async {
    final db = await database;
    return await db.update(table, values, where: where, whereArgs: whereArgs);
  }

  Future<int> delete(
    String table,
    String where,
    List<dynamic> whereArgs,
  ) async {
    final db = await database;
    return await db.delete(table, where: where, whereArgs: whereArgs);
  }

  Future<List<Map<String, dynamic>>> query(
    String table, {
    String? where,
    List<dynamic>? whereArgs,
    String? orderBy,
  }) async {
    final db = await database;
    return await db.query(
      table,
      where: where,
      whereArgs: whereArgs,
      orderBy: orderBy,
    );
  }

  Future<void> execute(String sql) async {
    final db = await database;
    await db.execute(sql);
  }

  /// Bağlantıyı kapatır; sonraki kullanımda yeniden açılır.
  Future<void> closeDatabase() async {
    await _database?.close();
    _database = null;
  }

  /// Bir hesabın bütün kayıtlarını siler; null, sahipsiz kayıtlardır.
  Future<void> clearUserData(String? userId) async =>
      (await database).transaction((txn) => UserData.deleteFor(txn, userId));
}
