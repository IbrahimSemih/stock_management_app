import '../models/product.dart';
import '../utils/stock_stats.dart';
import 'xlsx_reader.dart';

/// Dosyadan eklenecek ürün; kategori ve markası henüz adlarıyla bellidir.
class ImportItem {
  final Product product;
  final String? category;
  final String? brand;
  const ImportItem(this.product, {this.category, this.brand});
}

/// Eklenmeyecek satır ve nedeni ([reasonKey], çeviri anahtarı).
class ImportIssue {
  final int row;
  final String? name;
  final String reasonKey;
  const ImportIssue(this.row, this.name, this.reasonKey);
}

enum ImportColumn {
  name(['ürün adı', 'ürün', 'ad', 'adı', 'product name', 'product', 'name']),
  barcode(['barkod', 'barkod no', 'barcode', 'ean', 'gtin']),
  category(['kategori', 'category']),
  brand(['marka', 'brand']),
  model(['model']),
  stock([
    'stok', 'stok miktarı', 'stok adedi', 'miktar', 'adet', 'açılış stoğu', //
    'stock', 'quantity', 'qty', 'opening stock',
  ]),
  minStock([
    'düşük stok eşiği', 'eşik', 'minimum stok', 'kritik stok', //
    'low stock threshold', 'threshold', 'minimum stock',
  ]),
  purchasePrice([
    'alış fiyatı', 'alış', 'maliyet', 'purchase price', 'cost', 'cost price', //
  ]),
  salePrice([
    'satış fiyatı', 'satış', 'fiyat', 'sale price', 'price', 'selling price', //
  ]),
  description(['açıklama', 'description']);

  const ImportColumn(this.titles);

  /// Bu sütun için kabul edilen başlıklar.
  final List<String> titles;

  /// "Alış Fiyatı (₺) *" → satın alma fiyatı. Büyük/küçük harf, parantez içi
  /// ve işaretler sayılmaz.
  static ImportColumn? fromTitle(Object? title) {
    if (title is! String) return null;
    final key = _titleKey(title);
    return values
        .where((c) => c.titles.any((t) => _titleKey(t) == key))
        .firstOrNull;
  }

  static String _titleKey(String title) => searchKey(title)
      .replaceAll(RegExp(r'\(.*?\)'), '')
      .replaceAll(RegExp(r'[*:₺$€£%_\-]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Dosyadaki satırların ne olacağı; onaylanana kadar hiçbir şey kaydedilmez.
class ImportPlan {
  final List<ImportItem> items;

  /// Zaten kayıtlı olduğu ya da dosyada yinelendiği için atlananlar.
  final List<ImportIssue> skipped;

  /// Okunamayan satırlar.
  final List<ImportIssue> invalid;

  const ImportPlan(this.items, this.skipped, this.invalid);

  static const maxRows = 5000;

  /// Başlıkları okunamayan dosyada [FormatException] fırlatır. Mesaj, çeviri
  /// anahtarıdır.
  ///
  /// Yalnızca yeni ürünler eklenir, kayıtlı ürünler değiştirilmez. Aynı ürün
  /// barkodundan, iki taraftan birinde barkod yoksa adından tanınır.
  static ImportPlan read(List<int> bytes, List<Product> existing) {
    final Map<int, Map<int, Object>> rows;
    try {
      rows = readXlsx(bytes);
    } on FormatException {
      throw const FormatException('import_not_xlsx');
    }

    // Başlığın üstünde birkaç satırlık açıklama olabilir.
    Map<ImportColumn, int>? columns;
    var headerRow = 0;
    for (final MapEntry(key: number, value: cells) in rows.entries.take(10)) {
      final found = <ImportColumn, int>{};
      for (final MapEntry(key: index, value: title) in cells.entries) {
        final column = ImportColumn.fromTitle(title);
        if (column != null) found.putIfAbsent(column, () => index);
      }
      if (found.containsKey(ImportColumn.name)) {
        columns = found;
        headerRow = number;
        break;
      }
    }
    if (columns == null) throw const FormatException('import_no_header');

    final data = rows.entries.where((r) => r.key > headerRow).toList();
    if (data.length > maxRows) {
      throw const FormatException('import_too_many');
    }

    final items = <ImportItem>[];
    final skipped = <ImportIssue>[], invalid = <ImportIssue>[];
    final known = _Known()..addAll(existing);
    final inFile = _Known();
    final now = DateTime.now().toIso8601String();

    for (final MapEntry(key: number, value: cells) in data) {
      Object? cell(ImportColumn c) => cells[columns![c]];
      String? text(ImportColumn c) => _textOf(cell(c));
      if (columns.values.every((i) => cells[i] == null)) continue;

      final name = text(ImportColumn.name);
      void reject(String key) => invalid.add(ImportIssue(number, name, key));
      if (name == null) {
        reject('import_row_no_name');
        continue;
      }
      final stock = _countOf(cell(ImportColumn.stock));
      final minStock = _countOf(cell(ImportColumn.minStock));
      final purchase = _priceOf(cell(ImportColumn.purchasePrice));
      final sale = _priceOf(cell(ImportColumn.salePrice));
      if (!stock.ok || !minStock.ok) {
        reject('import_row_bad_count');
        continue;
      }
      if (!purchase.ok || !sale.ok) {
        reject('import_row_bad_price');
        continue;
      }

      final product = Product(
        name: name,
        barcode: text(ImportColumn.barcode),
        categoryId: 0,
        model: text(ImportColumn.model),
        stock: stock.value ?? 0,
        minStock: minStock.value,
        purchasePrice: purchase.value ?? 0,
        salePrice: sale.value ?? 0,
        description: text(ImportColumn.description),
        createdAt: now,
        updatedAt: now,
      );
      if (known.contains(product)) {
        skipped.add(ImportIssue(number, name, 'import_row_exists'));
      } else if (inFile.contains(product)) {
        skipped.add(ImportIssue(number, name, 'import_row_repeated'));
      } else {
        inFile.add(product);
        items.add(
          ImportItem(
            product,
            category: _named(text(ImportColumn.category)),
            brand: text(ImportColumn.brand),
          ),
        );
      }
    }
    if (items.isEmpty && skipped.isEmpty && invalid.isEmpty) {
      throw const FormatException('import_empty');
    }
    return ImportPlan(items, skipped, invalid);
  }

  /// Dışa aktarılan dosyada kategorisi olmayan ürün "Kategorisiz" yazar.
  static String? _named(String? category) =>
      category != null &&
              (sameName(category, 'Kategorisiz') ||
                  sameName(category, 'Uncategorized'))
          ? null
          : category;

  /// Barkod gibi sayı olarak yazılmış metinler "8,69E+12" değil, tam okunur.
  static String? _textOf(Object? cell) {
    final text = switch (cell) {
      null => '',
      final num n when n == n.roundToDouble() && n.abs() < 1e18 =>
        n.toStringAsFixed(0),
      _ => '$cell'.trim(),
    };
    return text.isEmpty ? null : text;
  }

  static const _limit = 1e9;

  static ({bool ok, double? value}) _priceOf(Object? cell) {
    if (cell == null) return (ok: true, value: null);
    final value = cell is num
        ? cell.toDouble()
        : parseDecimal(
            '$cell'.replaceAll(RegExp(r'[₺$€£¥₹₽\s\u00A0]|TL|TRY'), ''),
          );
    return value == null || !value.isFinite || value < 0 || value > _limit
        ? (ok: false, value: null)
        : (ok: true, value: value);
  }

  static ({bool ok, int? value}) _countOf(Object? cell) {
    final (:ok, :value) = _priceOf(cell);
    if (!ok || (value != null && value != value.roundToDouble())) {
      return (ok: false, value: null);
    }
    return (ok: true, value: value?.round());
  }
}

/// Ürünleri barkodundan ya da adından tanır.
class _Known {
  final _barcodes = <String>{};

  /// Ad → bu adla barkodsuz kayıt var mı.
  final _names = <String, bool>{};

  void add(Product p) {
    final code = p.barcode ?? '';
    if (code.isNotEmpty) _barcodes.add(code);
    final name = searchKey(p.name.trim());
    _names[name] = (_names[name] ?? false) || code.isEmpty;
  }

  void addAll(Iterable<Product> products) => products.forEach(add);

  bool contains(Product p) {
    final code = p.barcode ?? '';
    if (code.isNotEmpty && _barcodes.contains(code)) return true;
    final withoutCode = _names[searchKey(p.name.trim())];
    return withoutCode != null && (withoutCode || code.isEmpty);
  }
}
