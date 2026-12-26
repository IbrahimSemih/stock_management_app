import 'package:flutter/material.dart';
import '../../models/brand.dart';
import '../../services/inventory_repository.dart';
import '../../utils/stock_stats.dart';

class BrandProvider with ChangeNotifier {
  BrandProvider([InventoryRepository? repository])
      : _repository = repository ?? InventoryRepository();

  final InventoryRepository _repository;
  List<Brand> _brands = [];

  List<Brand> get brands => _brands;

  /// Hafızadaki verileri temizler (kullanıcı değişiminde çağrılır)
  void clearData() {
    _brands = [];
    notifyListeners();
  }

  Future<void> loadBrands() async {
    _brands = sortedByName(await _repository.brands(), (x) => x.name);
    notifyListeners();
  }

  /// Aynı adlı kayıt; büyük/küçük harf farkı sayılmaz.
  Brand? findByName(String name) =>
      brands.where((x) => sameName(x.name, name)).firstOrNull;

  Brand? findById(int? id) => brands.where((b) => b.id == id).firstOrNull;

  Future<int> addBrand(Brand brand) async {
    final id = await _repository.saveBrand(brand);
    await loadBrands();
    return id;
  }

  Future<void> updateBrand(Brand brand) => addBrand(brand);

  /// Kullanımdaki marka silinmez; [StateError] fırlatır.
  Future<void> deleteBrand(int id) async {
    await _repository.deleteBrand(id);
    await loadBrands();
  }
}
