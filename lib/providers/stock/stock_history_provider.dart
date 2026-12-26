import 'package:flutter/material.dart';
import '../../models/stock_history.dart';
import '../../services/inventory_repository.dart';

class StockHistoryProvider with ChangeNotifier {
  StockHistoryProvider([InventoryRepository? repository])
      : _repository = repository ?? InventoryRepository();

  final InventoryRepository _repository;
  List<StockHistory> _history = [];
  bool _isLoading = false;

  /// Bütün hareketler, en yenisi önce.
  List<StockHistory> get history => _history;
  bool get isLoading => _isLoading;

  /// Hafızadaki verileri temizler (kullanıcı değişiminde çağrılır)
  void clearData() {
    _history = [];
    notifyListeners();
  }

  Future<void> loadHistory() async {
    _isLoading = true;
    notifyListeners();
    try {
      _history = await _repository.movements();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Geri alınan hareketi listeden çıkarır.
  void remove(int id) {
    _history = _history.where((h) => h.id != id).toList();
    notifyListeners();
  }

  /// Yalnızca son okumadan sonra eklenen hareketleri okur.
  Future<void> loadNew() async {
    final last = _history.fold(0, (m, h) => h.id! > m ? h.id! : m);
    final added = [
      // Aynı anda çalışan başka bir okuma eklemiş olabilir.
      for (final h in await _repository.movements(after: last))
        if (!_history.any((o) => o.id == h.id)) h,
    ];
    if (added.isEmpty) return;
    final merged = [..._history];
    for (final h in added.reversed) {
      // Geçmiş tarihli hareket kendi gününe girer.
      final at = merged.indexWhere((o) => o.date.compareTo(h.date) <= 0);
      merged.insert(at < 0 ? merged.length : at, h);
    }
    _history = merged;
    notifyListeners();
  }
}
