import 'dart:async';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../utils/movement_reason.dart';
import 'user_data.dart';

/// Veritabanını açar, kurar ve eski sürümleri yükseltir.
///
/// Kurulum ve yükseltme sqflite'ın tek bir işleminde çalışır: bir adım
/// başarısız olursa veritabanı eski halinde kalır ve hata gizlenmez.
class DBHelper {
  static const _dbName = 'smartstock.db';
  static const _dbVersion = 6;
  static Future<Database>? _opening;
  DBHelper._privateConstructor();
  static final DBHelper instance = DBHelper._privateConstructor();

  /// Aynı anda gelen istekler tek bir açılışı bekler.
  Future<Database> get database => _opening ??= _open();

  Future<Database> _open() async {
    try {
      final documentsDirectory = await getApplicationDocumentsDirectory();
      return await openDatabase(
        join(documentsDirectory.path, _dbName),
        version: _dbVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      );
    } catch (_) {
      _opening = null; // Sonraki istek yeniden dener.
      rethrow;
    }
  }

  static const _brands = '''
    CREATE TABLE brands (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      user_id TEXT
    )''';

  static const _priceHistory = '''
    CREATE TABLE IF NOT EXISTS price_history (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL,
      old_purchase_price REAL,
      new_purchase_price REAL,
      old_sale_price REAL,
      new_sale_price REAL,
      date TEXT,
      user_id TEXT
    )''';

  /// Bulut kopyasına en son yüklenen kayıtların özetleri; sonraki yüklemede
  /// yalnızca değişenler gönderilir.
  static const _cloudRows = '''
    CREATE TABLE cloud_rows (
      user_id TEXT NOT NULL,
      kind TEXT NOT NULL,
      row_id TEXT NOT NULL,
      hash TEXT NOT NULL,
      PRIMARY KEY (user_id, kind, row_id)
    )''';

  static const _indexes = [
    'CREATE INDEX IF NOT EXISTS products_user ON products(user_id)',
    'CREATE INDEX IF NOT EXISTS categories_user ON categories(user_id)',
    'CREATE INDEX IF NOT EXISTS stock_history_user ON stock_history(user_id)',
    'CREATE INDEX IF NOT EXISTS stock_history_product ON stock_history(product_id)',
    'CREATE INDEX IF NOT EXISTS price_history_product ON price_history(product_id)',
  ];

  // Marka adı hesap içinde benzersizdir; iki hesap aynı adı kullanabilir.
  static const _brandNameIndex =
      'CREATE UNIQUE INDEX brands_user_name ON brands(user_id, name)';

  static Future<void> _onCreate(Database db, int version) async {
    for (final sql in [
      '''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        user_id TEXT
      )''',
      '''
      CREATE TABLE products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        barcode TEXT,
        category_id INTEGER,
        brand_id INTEGER,
        model TEXT,
        stock INTEGER NOT NULL DEFAULT 0,
        min_stock INTEGER,
        purchase_price REAL NOT NULL DEFAULT 0,
        sale_price REAL NOT NULL DEFAULT 0,
        image_path TEXT,
        description TEXT,
        created_at TEXT,
        updated_at TEXT,
        deleted_at TEXT,
        user_id TEXT
      )''',
      '''
      CREATE TABLE stock_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        type TEXT NOT NULL,
        amount INTEGER NOT NULL,
        date TEXT,
        reason TEXT,
        note TEXT,
        user_id TEXT
      )''',
      _brands,
      _brandNameIndex,
      _priceHistory,
      _cloudRows,
      ..._indexes,
    ]) {
      await db.execute(sql);
    }
  }

  static Future<void> _onUpgrade(Database db, int from, int to) async {
    if (from < 2) {
      await db.execute(
        _brands.replaceFirst('CREATE TABLE', 'CREATE TABLE IF NOT EXISTS'),
      );
      await db.execute(_priceHistory);
    }
    if (from < 5) {
      // Eski sürümler sütun ekleyemediğinde hatayı gizleyip devam ediyordu;
      // bu yüzden sürüm numarasına güvenilmez, eksik olanlar eklenir.
      await _addMissing(db, 'products', const [
        'brand_id INTEGER',
        'model TEXT',
        'deleted_at TEXT',
        'user_id TEXT',
      ]);
      await _addMissing(db, 'stock_history', const [
        'reason TEXT',
        'user_id TEXT',
      ]);
      for (final table in ['categories', 'brands', 'price_history']) {
        await _addMissing(db, table, const ['user_id TEXT']);
      }
    }
    if (from < 4) {
      // Marka adındaki hesaplar arası benzersizlik kaldırılır.
      await db.execute('ALTER TABLE brands RENAME TO brands_old');
      await db.execute(_brands);
      await db.execute(
        'INSERT INTO brands (id, name, user_id) '
        'SELECT id, name, user_id FROM brands_old',
      );
      await db.execute('DROP TABLE brands_old');
      await db.execute(_brandNameIndex);
      // Eski sürümler fiyat geçmişine hesap bilgisi yazmıyordu.
      await db.execute(
        'UPDATE price_history SET user_id = (SELECT user_id FROM products '
        'WHERE products.id = price_history.product_id) WHERE user_id IS NULL',
      );
    }
    if (from < 5) {
      await _separateReasons(db);
      // Eski sürüm bu veritabanını bir kez açtıysa tablo ve dizinler durur,
      // ama özetler artık güncel değildir.
      await db.execute('DROP TABLE IF EXISTS cloud_rows');
      await db.execute(_cloudRows);
      for (final sql in _indexes) {
        await db.execute(sql);
      }
    }
    if (from < 6) {
      await _addMissing(db, 'products', const ['min_stock INTEGER']);
    }
  }

  static Future<void> _addMissing(
    Database db,
    String table,
    List<String> columns,
  ) async {
    final existing = await UserData.columnsOf(db, table);
    for (final column in columns) {
      if (!existing.contains(column.split(' ').first)) {
        await db.execute('ALTER TABLE $table ADD COLUMN $column');
      }
    }
  }

  /// Hareket nedeni önceden kaydedildiği dilde notun içinde duruyordu.
  static Future<void> _separateReasons(Database db) async {
    final notes = await db.rawQuery(
      'SELECT DISTINCT note FROM stock_history WHERE note IS NOT NULL',
    );
    for (final row in notes) {
      final (reason, rest) =
          MovementReason.fromOldNote(row['note'] as String?);
      if (reason == null) continue;
      await db.update(
        'stock_history',
        {'reason': reason.code, 'note': rest},
        where: 'note = ? AND reason IS NULL',
        whereArgs: [row['note']],
      );
    }
  }

  Future<int> insert(String table, Map<String, dynamic> values) async =>
      (await database).insert(table, values);

  Future<int> update(
    String table,
    Map<String, dynamic> values,
    String where,
    List<dynamic> whereArgs,
  ) async =>
      (await database).update(table, values, where: where, whereArgs: whereArgs);

  Future<int> delete(
    String table,
    String where,
    List<dynamic> whereArgs,
  ) async =>
      (await database).delete(table, where: where, whereArgs: whereArgs);

  Future<List<Map<String, dynamic>>> query(
    String table, {
    String? where,
    List<dynamic>? whereArgs,
    String? orderBy,
  }) async =>
      (await database).query(
        table,
        where: where,
        whereArgs: whereArgs,
        orderBy: orderBy,
      );

  Future<void> execute(String sql) async => (await database).execute(sql);

  /// Bağlantıyı kapatır; sonraki kullanımda yeniden açılır.
  Future<void> closeDatabase() async {
    final opening = _opening;
    _opening = null;
    await (await opening)?.close();
  }

  /// Bir hesabın bütün kayıtlarını siler; null, sahipsiz kayıtlardır.
  Future<void> clearUserData(String? userId) async =>
      (await database).transaction((txn) => UserData.deleteFor(txn, userId));
}
