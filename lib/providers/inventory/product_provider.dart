import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../../models/price_history.dart';
import '../../models/product.dart';
import '../../models/stock_history.dart';
import '../../services/db_helper.dart';
import '../../utils/constants.dart';

class ProductProvider with ChangeNotifier {
  ProductProvider({FirebaseAuth? auth}) : _givenAuth = auth;

  final FirebaseAuth? _givenAuth;
  final DBHelper _db = DBHelper.instance;
  List<Product> _products = [];
  List<Product> _deleted = [];
  bool _isLoading = false;

  List<Product> get products => _products;
  bool get isLoading => _isLoading;

  /// Hafızadaki verileri temizler (kullanıcı değişiminde çağrılır)
  void clearData() {
    _products = [];
    _deleted = [];
    notifyListeners();
  }

  String? get _currentUserId =>
      (_givenAuth ?? FirebaseAuth.instance).currentUser?.uid;

  Future<void> loadAllProducts() async {
    _isLoading = true;
    notifyListeners();

    final userId = _currentUserId;
    // Sadece mevcut kullanıcının verilerini göster (user_id NULL olanları gösterme)
    final rows = await _db.query(
      'products',
      where: userId != null
          ? 'user_id = ?'
          : '1 = 0', // Kullanıcı yoksa hiçbir şey gösterme
      whereArgs: userId != null ? [userId] : null,
      orderBy: 'name COLLATE NOCASE',
    );
    final all = rows.map(Product.fromMap).toList();
    _products = all.where((p) => !p.isDeleted).toList();
    _deleted = all.where((p) => p.isDeleted).toList();
    _isLoading = false;
    notifyListeners();
  }

  String get _requireUser {
    final uid = _currentUserId;
    // Sahipsiz kayıt hiçbir hesapta görünmez.
    if (uid == null) throw StateError('No signed-in user');
    return uid;
  }

  /// Ürünü ve varsa başlangıç stoğunun hareketini birlikte kaydeder.
  Future<int> addProduct(Product product, {String? initialStockNote}) async {
    final uid = _requireUser;
    final db = await _db.database;
    final id = await db.transaction((txn) async {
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
          initialStockNote,
        );
      }
      return id;
    });
    await loadAllProducts();
    return id;
  }

  /// Ürün bilgilerini, stok farkının hareketini ve fiyat değişikliğini tek
  /// işlemde kaydeder; biri yazılamazsa hiçbiri yazılmaz.
  Future<void> updateProduct(Product product, {String? stockNote}) async {
    final uid = _requireUser;
    final id = product.id!;
    final now = DateTime.now().toIso8601String();
    final db = await _db.database;
    final oldPhoto = await db.transaction((txn) async {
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
        where: 'id = ?',
        whereArgs: [id],
      );
      final diff = product.stock - old.stock;
      if (diff != 0) await _addMovement(txn, uid, id, diff, now, stockNote);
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
    await loadAllProducts();
  }

  /// Ürünü listeden kaldırır. Kaydı "silindi" olarak kalır; böylece geçmiş
  /// hareketler ürünün adıyla birlikte raporlarda görünmeye devam eder.
  Future<void> deleteProduct(int id) async {
    final uid = _requireUser;
    final now = DateTime.now().toIso8601String();
    final db = await _db.database;
    final photo = await db.transaction((txn) async {
      final rows = await txn.query(
        'products',
        where: _activeProduct,
        whereArgs: [id, uid],
      );
      if (rows.isEmpty) return null;
      await txn.update(
        'products',
        {'deleted_at': now, 'updated_at': now, 'image_path': null},
        where: 'id = ?',
        whereArgs: [id],
      );
      return rows.first['image_path'] as String?;
    });
    if (photo != null) await _deletePhoto(photo);
    await loadAllProducts();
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

  /// Stoğu değiştirir ve hareketi kaydeder; ikisi tek işlemdir.
  /// [type]: "IN" ya da "OUT".
  Future<void> changeStock(
    int productId,
    int amount,
    String type, {
    String? note,
    DateTime? date,
  }) async {
    final uid = _requireUser;
    final now = DateTime.now().toIso8601String();
    final change = type == AppConstants.stockTypeIn ? amount : -amount;
    final db = await _db.database;
    await db.transaction((txn) async {
      final changed = await txn.rawUpdate(
        'UPDATE products SET stock = stock + ?, updated_at = ? '
        'WHERE $_activeProduct',
        [change, now, productId, uid],
      );
      if (changed == 0) throw StateError('Product not found');
      await _addMovement(
        txn,
        uid,
        productId,
        change,
        date?.toIso8601String() ?? now,
        note,
      );
    });
    await loadAllProducts();
  }

  static const _activeProduct = 'id = ? AND user_id = ? AND deleted_at IS NULL';

  Future<void> _addMovement(
    Transaction txn,
    String uid,
    int productId,
    int change,
    String date,
    String? note,
  ) =>
      txn.insert('stock_history', {
        ...StockHistory(
          productId: productId,
          type: change > 0
              ? AppConstants.stockTypeIn
              : AppConstants.stockTypeOut,
          amount: change.abs(),
          date: date,
          note: note,
        ).toMap(),
        'user_id': uid,
      });

  /// Listedeki ürün; silinmişse null.
  Product? findById(int? id) =>
      _products.where((p) => p.id == id).firstOrNull;

  /// Geçmiş kayıtlar için: silinmiş ürünleri de bulur.
  Product? findAny(int? id) =>
      findById(id) ?? _deleted.where((p) => p.id == id).firstOrNull;
}
