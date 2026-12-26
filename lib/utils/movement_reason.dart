/// Stok hareketinin nedeni. Veritabanında [code] saklanır, ekranda [labelKey]
/// çevirisi gösterilir; dil değişse de kayıtlar ve raporlar tutarlı kalır.
enum MovementReason {
  purchase('purchase', 'reason_purchase', ['Satın alma', 'Purchase']),
  customerReturn('return', 'reason_return', ['Müşteri iadesi', 'Customer return']),
  count('count', 'reason_count', ['Sayım farkı', 'Count correction']),
  sale('sale', 'reason_sale', ['Satış', 'Sale']),
  waste('waste', 'reason_waste', ['Fire / hasar', 'Waste / damage']),
  supplierReturn(
    'supplier_return',
    'reason_supplier_return',
    ['Tedarikçiye iade', 'Return to supplier'],
  ),
  opening(
    'opening',
    'initial_stock',
    ['Açılış stoğu', 'Opening stock', 'Initial stock'],
  ),
  adjustment(
    'adjustment',
    'stock_adjustment',
    ['Stok Düzeltme', 'Stock Adjustment'],
  );

  const MovementReason(this.code, this.labelKey, this._oldNotes);

  final String code;
  final String labelKey;

  /// Eski sürümlerin nota yazdığı metinler. Eski kayıtları tanımak içindir;
  /// çeviriler değişse bile bunlar değiştirilmez.
  final List<String> _oldNotes;

  static MovementReason? fromCode(Object? code) =>
      values.where((r) => r.code == code).firstOrNull;

  /// Eski notu nedene ve kullanıcının yazdığı kısma ayırır:
  /// "Satış – fuar" → (sale, "fuar").
  static (MovementReason?, String?) fromOldNote(String? note) {
    if (note == null) return (null, null);
    for (final reason in values) {
      for (final text in reason._oldNotes) {
        if (note == text) return (reason, null);
        final prefix = '$text – ';
        if (note.startsWith(prefix)) {
          return (reason, note.substring(prefix.length));
        }
      }
    }
    return (null, note);
  }
}
