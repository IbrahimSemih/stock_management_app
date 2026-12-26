import 'package:flutter/foundation.dart';
import '../../models/product.dart';
import '../../services/inventory_repository.dart';
import '../../services/product_import.dart';
import '../../utils/movement_reason.dart';
import '../../utils/stock_stats.dart';

class ProductProvider with ChangeNotifier {
  ProductProvider([InventoryRepository? repository])
      : _repository = repository ?? InventoryRepository();

  final InventoryRepository _repository;
  List<Product> _products = [];
  List<Product> _deleted = [];
  bool _isLoading = false;

  /// Ada göre sıralı, silinmemiş ürünler.
  List<Product> get products => _products;
  bool get isLoading => _isLoading;

  /// Açık hesabın ürünleri okundu; boş liste "ürün yok" demektir.
  bool get isLoaded => _isLoaded;
  bool _isLoaded = false;

  /// Hafızadaki verileri temizler (kullanıcı değişiminde çağrılır)
  void clearData() {
    _show(const [], loaded: false);
  }

  void _show(List<Product> all, {bool loaded = true}) {
    _isLoaded = loaded;
    _products = all.where((p) => !p.isDeleted).toList();
    _deleted = all.where((p) => p.isDeleted).toList();
    notifyListeners();
  }

  Future<void> loadAllProducts() async {
    _isLoading = true;
    notifyListeners();
    try {
      final all = await _repository.products();
      _isLoading = false;
      _show(sortedByName(all, (p) => p.name));
    } finally {
      _isLoading = false;
    }
  }

  /// Yalnızca değişen ürünü okur; bütün listeyi yeniden okumaz.
  Future<void> _refresh(int id) async {
    final fresh = await _repository.product(id);
    final old = findAny(id);
    final all = [..._products, ..._deleted];
    if (fresh != null && old?.name == fresh.name) {
      // Ad aynıysa sıra da aynıdır.
      return _show([for (final p in all) p.id == id ? fresh : p]);
    }
    _show(
      sortedByName(
        [...all.where((p) => p.id != id), ?fresh],
        (p) => p.name,
      ),
    );
  }

  Future<int> addProduct(Product product) async {
    final id = await _repository.addProduct(product);
    await _refresh(id);
    return id;
  }

  Future<void> importProducts(List<ImportItem> items) async {
    await _repository.importProducts(items);
    await loadAllProducts();
  }

  Future<void> updateProduct(Product product) async {
    await _repository.updateProduct(product);
    await _refresh(product.id!);
  }

  Future<void> deleteProduct(int id) async {
    await _repository.deleteProduct(id);
    await _refresh(id);
  }

  /// [type]: "IN" ya da "OUT". Hareketin numarasını döner.
  Future<int> changeStock(
    int productId,
    int amount,
    String type, {
    MovementReason? reason,
    String? note,
    DateTime? date,
  }) async {
    final movement = await _repository.changeStock(
      productId,
      amount,
      type,
      reason: reason,
      note: note,
      date: date,
    );
    await _refresh(productId);
    return movement;
  }

  /// Hareketi geri alır; stok eksiye düşeceği için alınamıyorsa false.
  Future<bool> undoMovement(int movementId) async {
    final productId = await _repository.undoMovement(movementId);
    if (productId == null) return false;
    await _refresh(productId);
    return true;
  }

  /// Listedeki ürün; silinmişse null.
  Product? findById(int? id) =>
      _products.where((p) => p.id == id).firstOrNull;

  /// Geçmiş kayıtlar için: silinmiş ürünleri de bulur.
  Product? findAny(int? id) =>
      findById(id) ?? _deleted.where((p) => p.id == id).firstOrNull;
}
