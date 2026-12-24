import 'package:flutter/material.dart';
import '../../models/price_history.dart';
import '../../services/db_helper.dart';

class PriceHistoryProvider with ChangeNotifier {
  final DBHelper _db = DBHelper.instance;

  Future<List<PriceHistory>> getHistoryByProduct(int productId) async {
    final rows = await _db.query(
      'price_history',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'date DESC',
    );
    return rows.map((r) => PriceHistory.fromMap(r)).toList();
  }
}
