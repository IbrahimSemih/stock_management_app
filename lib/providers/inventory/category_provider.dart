import 'package:flutter/material.dart';
import '../../models/category.dart';
import '../../services/inventory_repository.dart';
import '../../utils/stock_stats.dart';

class CategoryProvider with ChangeNotifier {
  CategoryProvider([InventoryRepository? repository])
      : _repository = repository ?? InventoryRepository();

  final InventoryRepository _repository;
  List<Category> _categories = [];

  List<Category> get categories => _categories;

  /// Hafızadaki verileri temizler (kullanıcı değişiminde çağrılır)
  void clearData() {
    _categories = [];
    notifyListeners();
  }

  Future<void> loadCategories() async {
    _categories = sortedByName(await _repository.categories(), (x) => x.name);
    notifyListeners();
  }

  /// Aynı adlı kayıt; büyük/küçük harf farkı sayılmaz.
  Category? findByName(String name) =>
      categories.where((x) => sameName(x.name, name)).firstOrNull;

  Future<int> addCategory(Category category) async {
    final id = await _repository.saveCategory(category);
    await loadCategories();
    return id;
  }

  Future<void> updateCategory(Category category) => addCategory(category);

  Future<void> deleteCategory(int id) async {
    await _repository.deleteCategory(id);
    await loadCategories();
  }
}
