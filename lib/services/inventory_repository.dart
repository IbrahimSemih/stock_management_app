import 'dart:async';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../models/brand.dart';
import '../models/category.dart';
import '../models/price_history.dart';
import '../models/product.dart';
import '../models/stock_history.dart';
import '../utils/constants.dart';
import '../utils/movement_reason.dart';
import '../utils/stock_stats.dart';
import 'db_helper.dart';
import 'product_import.dart';
import 'user_data.dart';

/// Açık hesabın kayıtlarını okur ve yazar. Ekran durumunu tutan sağlayıcılar
/// veritabanını ve hesabı yalnızca buradan bilir.
///
/// Hesap yokken okumalar boş döner, yazmalar hata verir: sahipsiz kayıt hiçbir
/// hesapta görünmez.
class InventoryRepository {
  InventoryRepository({String? Function()? account})
      : _account =
            account ?? (() => FirebaseAuth.instance.currentUser?.uid);

  final String? Function() _account;
  final _changes = StreamController<void>.broadcast();

  /// Kullanıcının yaptığı her kayıt değişikliğinden sonra haber verir.
  Stream<void> get changes => _changes.stream;

  Future<Database> get _db => DBHelper.instance.database;

  String get _owner {
    final uid = _account();
    if (uid == null) throw StateError('No signed-in user');
    return uid;
  }

  Future<T> _write<T>(Future<T> Function(Transaction txn, String uid) job) async {
    final uid = _owner;
    final result = await (await _db).transaction((txn) => job(txn, uid));
    _changes.add(null);
    return result;
  }

  Future<List<Map<String, Object?>>> _read(
    String table, {
    String? where,
    List<Object?> args = const [],
    String? orderBy,
  }) async {
    final uid = _account();
    if (uid == null) return const [];
    return (await _db).query(
      table,
      where: ['user_id = ?', ?where].join(' AND '),
      whereArgs: [uid, ...args],
      orderBy: orderBy,
    );
  }

  // Kategori ve markalar

  Future<List<Category>> categories() async =>
      (await _read('categories')).map(Category.fromMap).toList();

  Future<List<Brand>> brands() async =>
      (await _read('brands')).map(Brand.fromMap).toList();

  Future<int> saveCategory(Category category) =>
      _saveNamed('categories', category.id, category.name);

  Future<int> saveBrand(Brand brand) =>
      _saveNamed('brands', brand.id, brand.name);

  Future<int> _saveNamed(String table, int? id, String name) =>
      _write((txn, uid) async {
        if (id == null) {
          return txn.insert(table, {'name': name, 'user_id': uid});
        }
        await txn.update(
          table,
          {'name': name},
          where: _mine,
          whereArgs: [id, uid],
        );
        return id;
      });

  /// Kategorideki ürünler kategorisiz kalır.
  Future<void> deleteCategory(int id) => _write(
        (txn, uid) =>
            txn.delete('categories', where: _mine, whereArgs: [id, uid]),
      );

  /// Kullanımdaki marka silinmez; [StateError] fırlatır.
  Future<void> deleteBrand(int id) => _write((txn, uid) async {
        final used = await txn.query(
          'products',
          columns: ['id'],
          where: 'brand_id = ? AND user_id = ? AND deleted_at IS NULL',
          whereArgs: [id, uid],
          limit: 1,
        );
        if (used.isNotEmpty) throw StateError('Brand in use');
        await txn.delete('brands', where: _mine, whereArgs: [id, uid]);
      });

  // Ürünler

  /// Silinmiş olarak saklananlar dahil bütün ürünler.
  Future<List<Product>> products() async =>
      (await _read('products')).map(Product.fromMap).toList();

  Future<Product?> product(int id) async =>
      (await _read('products', where: 'id = ?', args: [id]))
          .map(Product.fromMap)
          .firstOrNull;

  /// Ürünü ve varsa açılış stoğunun hareketini birlikte kaydeder.
  Future<int> addProduct(Product product) => _write((txn, uid) async {
        final id = await txn.insert('products', {
          ...product.toMap(),
          'user_id': uid,
        });
        if (product.stock > 0) {
          await _addMovement(
            txn,
            uid,
            id,
            product.stock,
            product.createdAt,
            MovementReason.opening,
          );
        }
        return id;
      });

  /// Dosyadan gelen ürünleri açılış hareketleriyle birlikte tek işlemde ekler;
  /// eksik kategori ve markaları oluşturur.
  Future<void> importProducts(List<ImportItem> items) => _write((
        txn,
        uid,
      ) async {
        /// Ad → numara; büyük/küçük harf farkı sayılmaz.
        Future<Map<String, int>> named(
          String table,
          Iterable<String?> names,
        ) async {
          final ids = {
            for (final row in await txn.query(
              table,
              where: 'user_id = ?',
              whereArgs: [uid],
            ))
              searchKey((row['name'] as String).trim()): row['id'] as int,
          };
          for (final name in names.nonNulls) {
            ids[searchKey(name)] ??=
                await txn.insert(table, {'name': name, 'user_id': uid});
          }
          return ids;
        }

        final categories =
            await named('categories', items.map((i) => i.category));
        final brands = await named('brands', items.map((i) => i.brand));
        final products = txn.batch();
        for (final item in items) {
          products.insert('products', {
            ...item.product.toMap(),
            'category_id': categories[searchKey(item.category ?? '')] ?? 0,
            'brand_id': brands[searchKey(item.brand ?? '')],
            'user_id': uid,
          });
        }
        final ids = (await products.commit()).cast<int>();
        final movements = txn.batch();
        for (final (i, item) in items.indexed) {
          if (item.product.stock == 0) continue;
          movements.insert('stock_history', {
            ...StockHistory(
              productId: ids[i],
              type: AppConstants.stockTypeIn,
              amount: item.product.stock,
              date: item.product.createdAt,
              reason: MovementReason.opening,
            ).toMap(),
            'user_id': uid,
          });
        }
        await movements.commit(noResult: true);
      });

  /// Ürün bilgilerini, stok farkının hareketini ve fiyat değişikliğini tek
  /// işlemde kaydeder; biri yazılamazsa hiçbiri yazılmaz.
  Future<void> updateProduct(Product product) async {
    final id = product.id!;
    final now = DateTime.now().toIso8601String();
    final oldPhoto = await _write((txn, uid) async {
      final rows = await txn.query(
        'products',
        where: _activeProduct,
        whereArgs: [id, uid],
      );
      if (rows.isEmpty) throw StateError('Product not found');
      final old = Product.fromMap(rows.first);
      await txn.update(
        'products',
        {...product.toMap()..remove('id'), 'updated_at': now},
        where: _mine,
        whereArgs: [id, uid],
      );
      final diff = product.stock - old.stock;
      if (diff != 0) {
        await _addMovement(
          txn,
          uid,
          id,
          diff,
          now,
          MovementReason.adjustment,
        );
      }
      if (old.purchasePrice != product.purchasePrice ||
          old.salePrice != product.salePrice) {
        final change = PriceHistory(
          productId: id,
          oldPurchasePrice: old.purchasePrice,
          newPurchasePrice: product.purchasePrice,
          oldSalePrice: old.salePrice,
          newSalePrice: product.salePrice,
          date: now,
        );
        await txn.insert('price_history', {...change.toMap(), 'user_id': uid});
      }
      return old.imagePath == product.imagePath ? null : old.imagePath;
    });
    if (oldPhoto != null) await _deletePhoto(oldPhoto);
  }

  /// Ürünü listeden kaldırır. Kaydı "silindi" olarak kalır; böylece geçmiş
  /// hareketler ürünün adıyla birlikte raporlarda görünmeye devam eder.
  Future<void> deleteProduct(int id) async {
    final now = DateTime.now().toIso8601String();
    final photo = await _write((txn, uid) async {
      final rows = await txn.query(
        'products',
        where: _activeProduct,
        whereArgs: [id, uid],
      );
      if (rows.isEmpty) return null;
      await txn.update(
        'products',
        {'deleted_at': now, 'updated_at': now, 'image_path': null},
        where: _mine,
        whereArgs: [id, uid],
      );
      return rows.first['image_path'] as String?;
    });
    if (photo != null) await _deletePhoto(photo);
  }

  /// Yalnızca uygulamanın kendi klasöründeki kopyayı siler.
  Future<void> _deletePhoto(String path) async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final file = File(path);
      if (p.isWithin(docs.path, path) && await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('Photo cleanup error: $e');
    }
  }

  // Stok hareketleri

  /// Hareketler, en yenisi önce. [after] verilirse yalnızca numarası ondan
  /// büyük olanlar, yani sonradan eklenenler okunur.
  Future<List<StockHistory>> movements({int after = 0}) async => (await _read(
        'stock_history',
        where: 'id > ?',
        args: [after],
        orderBy: 'date DESC, id DESC',
      ))
          .map(StockHistory.fromMap)
          .toList();

  /// Stoğu değiştirir ve hareketi kaydeder; ikisi tek işlemdir.
  /// [type]: "IN" ya da "OUT". Hareketin numarasını döner.
  Future<int> changeStock(
    int productId,
    int amount,
    String type, {
    MovementReason? reason,
    String? note,
    DateTime? date,
  }) {
    final now = DateTime.now().toIso8601String();
    final change = type == AppConstants.stockTypeIn ? amount : -amount;
    return _write((txn, uid) async {
      final changed = await txn.rawUpdate(
        'UPDATE products SET stock = stock + ?, updated_at = ? '
        'WHERE $_activeProduct',
        [change, now, productId, uid],
      );
      if (changed == 0) throw StateError('Product not found');
      return _addMovement(
        txn,
        uid,
        productId,
        change,
        date?.toIso8601String() ?? now,
        reason,
        note,
      );
    });
  }

  /// Hareketi siler ve stoğu hareketten önceki duruma göre düzeltir; ikisi tek
  /// işlemdir. Stok eksiye düşecekse hiçbir şey değişmez ve null döner, yoksa
  /// ürünün numarası.
  Future<int?> undoMovement(int id) async {
    final now = DateTime.now().toIso8601String();
    return _write((txn, uid) async {
      final rows = await txn.query(
        'stock_history',
        where: _mine,
        whereArgs: [id, uid],
      );
      if (rows.isEmpty) throw StateError('Movement not found');
      final movement = StockHistory.fromMap(rows.first);
      final products = await txn.query(
        'products',
        columns: ['stock'],
        where: _activeProduct,
        whereArgs: [movement.productId, uid],
      );
      if (products.isEmpty) throw StateError('Product not found');
      final isIn = movement.type == AppConstants.stockTypeIn;
      final stock = products.first['stock'] as int;
      if (isIn && stock < movement.amount) return null;
      await txn.update(
        'products',
        {
          'stock': stock + (isIn ? -movement.amount : movement.amount),
          'updated_at': now,
        },
        where: _mine,
        whereArgs: [movement.productId, uid],
      );
      await txn.delete('stock_history', where: _mine, whereArgs: [id, uid]);
      return movement.productId;
    });
  }

  static const _mine = 'id = ? AND user_id = ?';
  static const _activeProduct = '$_mine AND deleted_at IS NULL';

  Future<int> _addMovement(
    Transaction txn,
    String uid,
    int productId,
    int change,
    String date,
    MovementReason? reason, [
    String? note,
  ]) =>
      txn.insert('stock_history', {
        ...StockHistory(
          productId: productId,
          type: change > 0
              ? AppConstants.stockTypeIn
              : AppConstants.stockTypeOut,
          amount: change.abs(),
          date: date,
          reason: reason,
          note: note,
        ).toMap(),
        'user_id': uid,
      });

  /// Bir ürünün fiyat değişiklikleri, en yenisi önce.
  Future<List<PriceHistory>> priceHistory(int productId) async => (await _read(
        'price_history',
        where: 'product_id = ?',
        args: [productId],
        orderBy: 'date DESC, id DESC',
      ))
          .map(PriceHistory.fromMap)
          .toList();

  // Toplu işlemler; [changes] haber vermez.

  /// Hesabın bütün kayıtları (bulut kopyası için).
  Future<UserData> snapshot() async => UserData.read(await _db, _owner);

  /// Hesabın bütün kayıtlarını [data] ile değiştirir.
  Future<void> replaceAll(UserData data) async =>
      data.replaceFor(await _db, _owner);

  /// Hesabın bütün kayıtlarını siler.
  Future<void> clear() => DBHelper.instance.clearUserData(_owner);
}
