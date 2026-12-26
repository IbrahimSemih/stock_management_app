import '../models/product.dart';
import '../models/stock_history.dart';

/// Ürünün eşiğe göre stok durumu.
enum StockLevel { out, low, ok }

StockLevel stockLevel(int stock, int threshold) {
  if (stock <= 0) return StockLevel.out;
  return stock <= threshold ? StockLevel.low : StockLevel.ok;
}

/// Ürünün eşiği; kendisine özel eşiği yoksa [general].
int thresholdOf(Product product, int general) => product.minStock ?? general;

StockLevel levelOf(Product product, int general) =>
    stockLevel(product.stock, thresholdOf(product, general));

/// Eşiğine inen ve tükenen ürünler; stoğu en az olan önce. [general], özel
/// eşiği olmayan ürünlerin eşiğidir.
List<Product> productsNeedingStock(List<Product> products, int general) =>
    products.where((p) => levelOf(p, general) != StockLevel.ok).toList()
      ..sort((a, b) => a.stock.compareTo(b.stock));

double stockCost(Iterable<Product> products) =>
    products.fold(0, (sum, p) => sum + p.stock * p.purchasePrice);

double stockSaleValue(Iterable<Product> products) =>
    products.fold(0, (sum, p) => sum + p.stock * p.salePrice);

/// Satış fiyatı üzerinden kâr marjı (%). Satış fiyatı yoksa null.
double? profitMargin(double purchase, double sale) =>
    sale <= 0 ? null : (sale - purchase) / sale * 100;

/// Arama için büyük/küçük harf ve Türkçe I/İ/ı farkını yok sayar.
String searchKey(String text) =>
    text.replaceAll(RegExp('[İIı]'), 'i').toLowerCase();

/// Yalnızca büyük/küçük harfi farklı olan adlar aynı sayılır.
bool sameName(String a, String b) => searchKey(a.trim()) == searchKey(b.trim());

const _alphabet = 'abcçdefgğhıijklmnoöpqrsştuüvwxyz';

/// Türk alfabesine göre sıralama anahtarı; rakam ve işaretler harflerden önce,
/// başka alfabeler sonra gelir. SQLite Ç, Ş ve İ'yi Z'den sonraya koyar.
String _sortKey(String text) {
  final lower = text
      .replaceAll('İ', 'i')
      .replaceAll('I', 'ı')
      .toLowerCase()
      .replaceAll('â', 'a')
      .replaceAll('î', 'i')
      .replaceAll('û', 'u');
  return String.fromCharCodes([
    for (final unit in lower.codeUnits)
      switch (_alphabet.indexOf(String.fromCharCode(unit))) {
        >= 0 && final place => 0x80 + place,
        _ => unit < 0x80 ? unit : 0x100 + (unit >> 1),
      },
  ]);
}

/// [items] listesini ada göre alfabetik sıralar.
List<T> sortedByName<T>(Iterable<T> items, String Function(T) nameOf) {
  final keyed = [for (final item in items) (key: _sortKey(nameOf(item)), item: item)]
    ..sort((a, b) {
      final order = a.key.compareTo(b.key);
      return order != 0 ? order : nameOf(a.item).compareTo(nameOf(b.item));
    });
  return [for (final e in keyed) e.item];
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// [start] ve [end] günleri dahil aradaki hareketler.
List<StockHistory> movementsBetween(
  List<StockHistory> history,
  DateTime start,
  DateTime end,
) {
  final from = dayOf(start);
  final until = DateTime(end.year, end.month, end.day + 1);
  return history.where((h) {
    final d = DateTime.tryParse(h.date);
    return d != null && !d.isBefore(from) && d.isBefore(until);
  }).toList();
}

class MovementBucket {
  final DateTime start;
  final DateTime end;
  int stockIn = 0;
  int stockOut = 0;
  MovementBucket(this.start, this.end);
}

/// Aralığı en fazla [maxBuckets] eşit dilime bölüp giriş/çıkışları toplar.
List<MovementBucket> bucketMovements(
  List<StockHistory> history,
  DateTime start,
  DateTime end, {
  int maxBuckets = 10,
}) {
  final from = dayOf(start);
  // Yaz saati geçişlerinden etkilenmemek için gün farkı UTC ile hesaplanır.
  int daysFrom(DateTime d) => DateTime.utc(d.year, d.month, d.day)
      .difference(DateTime.utc(from.year, from.month, from.day))
      .inDays;
  final total = daysFrom(end) + 1;
  final span = (total / maxBuckets).ceil();
  final buckets = [
    for (var i = 0; i < total; i += span)
      MovementBucket(
        DateTime(from.year, from.month, from.day + i),
        DateTime(
          from.year,
          from.month,
          from.day + (i + span > total ? total : i + span) - 1,
        ),
      ),
  ];
  for (final h in movementsBetween(history, start, end)) {
    final b = buckets[daysFrom(DateTime.parse(h.date)) ~/ span];
    h.type == 'IN' ? b.stockIn += h.amount : b.stockOut += h.amount;
  }
  return buckets;
}

({int stockIn, int stockOut}) movementTotals(Iterable<StockHistory> history) {
  var i = 0, o = 0;
  for (final h in history) {
    h.type == 'IN' ? i += h.amount : o += h.amount;
  }
  return (stockIn: i, stockOut: o);
}

/// "1.249,50", "1249,5", "1,249.50", "1249.50" ve "1.249" yazımlarını kabul eder.
double? parseDecimal(String input) {
  var s = input.trim().replaceAll(' ', '');
  if (s.isEmpty) return null;
  // "1.249" / "12,500": üçlü gruplar binlik ayırıcıdır.
  if (RegExp(r'^[1-9]\d{0,2}([.,]\d{3})+$').hasMatch(s)) {
    final marks = s.replaceAll(RegExp(r'\d'), '');
    if (!(marks.contains('.') && marks.contains(','))) {
      return double.parse(s.replaceAll(RegExp('[.,]'), ''));
    }
  }
  final comma = s.lastIndexOf(','), dot = s.lastIndexOf('.');
  if (comma >= 0 && dot >= 0) {
    // Sonda gelen işaret ondalık ayırıcıdır.
    s = comma > dot
        ? s.replaceAll('.', '').replaceAll(',', '.')
        : s.replaceAll(',', '');
  } else if (comma >= 0) {
    s = s.replaceAll(',', '.');
  }
  return double.tryParse(s);
}
