import 'package:sqflite/sqflite.dart';
import '../utils/movement_reason.dart';

typedef Row = Map<String, Object?>;

/// Bir hesabın bütün kayıtları. Yedek dosyası ve bulut kopyası bu yapıyla
/// taşınır; alan adları veritabanındaki sütun adlarıdır.
class UserData {
  final List<Row> categories;
  final List<Row> brands;
  final List<Row> products;
  final List<Row> stockHistory;
  final List<Row> priceHistory;

  const UserData({
    this.categories = const [],
    this.brands = const [],
    this.products = const [],
    this.stockHistory = const [],
    this.priceHistory = const [],
  });

  bool get isEmpty => categories.isEmpty && brands.isEmpty && products.isEmpty;

  /// Silinmiş olarak saklananlar dışındaki ürünlerin sayısı.
  int get productCount =>
      products.where((p) => p['deleted_at'] == null).length;

  static Future<Set<String>> columnsOf(DatabaseExecutor db, String table) async =>
      {
        for (final c in await db.rawQuery('PRAGMA table_info($table)'))
          c['name'] as String,
      };

  /// [owner] hesabının kayıtlarını okur; null, hesap bilgisi taşımayan eski
  /// kayıtlardır. Hareketler ait oldukları ürün üzerinden bulunur.
  static Future<UserData> read(DatabaseExecutor db, String? owner) async {
    Future<List<Row>> owned(String table) async {
      final columns = await columnsOf(db, table);
      if (columns.isEmpty) return const [];
      if (!columns.contains('user_id')) {
        return owner == null ? db.query(table) : const [];
      }
      return db.query(
        table,
        where: owner == null ? 'user_id IS NULL' : 'user_id = ?',
        whereArgs: owner == null ? null : [owner],
      );
    }

    final products = await owned('products');
    final ids = {for (final p in products) p['id']};
    Future<List<Row>> ofProducts(String table) async =>
        (await columnsOf(db, table)).isEmpty
            ? const []
            : (await db.query(table))
                .where((r) => ids.contains(r['product_id']))
                .toList();

    return UserData(
      categories: await owned('categories'),
      brands: await owned('brands'),
      products: products,
      stockHistory: await ofProducts('stock_history'),
      priceHistory: await ofProducts('price_history'),
    );
  }

  /// [uid] hesabının kayıtlarını bunlarla değiştirir. Tek işlemdir: bir adım
  /// başarısız olursa eski kayıtlar olduğu gibi kalır. Cihazdaki başka bir
  /// hesabın numaralarıyla çakışmamak için kayıtlara yeni numara verilir.
  Future<void> replaceFor(Database db, String uid) =>
      db.transaction((txn) async {
        await deleteFor(txn, uid);
        final now = DateTime.now().toIso8601String();

        Future<List<int>> insertAll(String table, List<Row> rows) async {
          final batch = txn.batch();
          for (final row in rows) {
            batch.insert(table, {...row, 'user_id': uid});
          }
          return (await batch.commit()).cast<int>();
        }

        /// Aynı adlı kayıtlar birleşir. Dönen eşleme: eski numara → yeni numara.
        Future<Map<Object?, int>> insertNamed(
          String table,
          List<Row> rows,
        ) async {
          final names = {for (final r in rows) r['name'] as String}.toList();
          final ids = await insertAll(table, [
            for (final name in names) {'name': name},
          ]);
          final byName = Map.fromIterables(names, ids);
          return {for (final r in rows) r['id']: byName[r['name']]!};
        }

        final categoryIds = await insertNamed('categories', categories);
        final brandIds = await insertNamed('brands', brands);
        final productIds = Map<Object?, int>.fromIterables(
          products.map((p) => p['id']),
          await insertAll('products', [
            for (final p in products)
              {
                'name': p['name'],
                'barcode': p['barcode'],
                // Kategorisi silinmiş ürün kategorisiz kalır.
                'category_id': categoryIds[p['category_id']] ?? 0,
                'brand_id': brandIds[p['brand_id']],
                'model': p['model'],
                'stock': p['stock'] ?? 0,
                'min_stock': p['min_stock'],
                'purchase_price': p['purchase_price'] ?? 0,
                'sale_price': p['sale_price'] ?? 0,
                'image_path': p['image_path'],
                'description': p['description'],
                'created_at': p['created_at'] ?? now,
                'updated_at': p['updated_at'] ?? now,
                'deleted_at': p['deleted_at'],
              },
          ]),
        );
        await insertAll('stock_history', [
          for (final h in stockHistory)
            if (productIds[h['product_id']] case final id?)
              {
                'product_id': id,
                'type': h['type'],
                'amount': h['amount'],
                'date': h['date'] ?? now,
                ..._reasonAndNote(h),
              },
        ]);
        await insertAll('price_history', [
          for (final h in priceHistory)
            if (productIds[h['product_id']] case final id?)
              {
                'product_id': id,
                'old_purchase_price': h['old_purchase_price'],
                'new_purchase_price': h['new_purchase_price'],
                'old_sale_price': h['old_sale_price'],
                'new_sale_price': h['new_sale_price'],
                'date': h['date'] ?? now,
              },
        ]);
      });

  /// Eski yedek ve bulut kopyalarında neden, notun içindedir.
  static Row _reasonAndNote(Row h) {
    if (h['reason'] != null) return {'reason': h['reason'], 'note': h['note']};
    final (reason, note) = MovementReason.fromOldNote(h['note'] as String?);
    return {'reason': reason?.code, 'note': note};
  }

  /// [uid] hesabının bütün kayıtlarını siler; null, sahipsiz kayıtlardır.
  static Future<void> deleteFor(Transaction txn, String? uid) async {
    final mine = uid == null ? 'user_id IS NULL' : 'user_id = ?';
    final args = [?uid];
    for (final table in ['stock_history', 'price_history']) {
      await txn.delete(
        table,
        where: '$mine OR product_id IN (SELECT id FROM products WHERE $mine)',
        whereArgs: [...args, ...args],
      );
    }
    for (final table in ['products', 'categories', 'brands']) {
      await txn.delete(table, where: mine, whereArgs: args);
    }
    // Kayıtlar değişince "buluta en son ne yüklendi" bilgisi geçersizdir.
    if (uid != null) {
      await txn.delete('cloud_rows', where: mine, whereArgs: args);
    }
  }
}
