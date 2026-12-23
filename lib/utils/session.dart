import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/inventory/brand_provider.dart';
import '../providers/inventory/category_provider.dart';
import '../providers/inventory/product_provider.dart';
import '../providers/stock/stock_history_provider.dart';

/// Tüm listeleri veritabanından yeniler.
Future<void> loadAllData(BuildContext context) => Future.wait([
      context.read<ProductProvider>().loadAllProducts(),
      context.read<CategoryProvider>().loadCategories(),
      context.read<BrandProvider>().loadBrands(),
      context.read<StockHistoryProvider>().loadHistory(),
    ]);

/// Hafızadaki listeleri boşaltır (oturum değişimi, veri silme).
void clearAllData(BuildContext context) {
  context.read<ProductProvider>().clearData();
  context.read<CategoryProvider>().clearData();
  context.read<BrandProvider>().clearData();
  context.read<StockHistoryProvider>().clearData();
}
