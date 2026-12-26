import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Excel (.xlsx) dosyasının ilk sayfasını okur: satır numarası → sütun → değer.
/// Değer [num] ya da [String] olur, boş hücreler yer almaz.
///
/// Yalnızca hücre değerlerine bakar; biçimleri yorumlamadığı için Excel,
/// Google E-Tablolar ve LibreOffice'in yazdığı dosyalar aynı şekilde okunur.
/// Dosya .xlsx değilse [FormatException] fırlatır.
Map<int, Map<int, Object>> readXlsx(List<int> bytes) {
  try {
    return _read(ZipDecoder().decodeBytes(bytes));
  } on FormatException {
    rethrow;
  } catch (e) {
    throw FormatException('Not a readable xlsx file: $e');
  }
}

/// Açılınca çok büyüyen dosyalar belleği doldurmasın.
const _maxPartSize = 60 * 1024 * 1024;

XmlDocument? _part(Archive zip, String name) {
  final file = zip.files
      .where((f) => f.name.toLowerCase() == name.toLowerCase())
      .firstOrNull;
  if (file == null) return null;
  if (file.size > _maxPartSize) throw const FormatException('File too large');
  return XmlDocument.parse(utf8.decode(file.content as List<int>));
}

Iterable<XmlElement> _all(XmlNode node, String name) =>
    node.descendantElements.where((e) => e.name.local == name);

Map<int, Map<int, Object>> _read(Archive zip) {
  final sheet = _part(zip, _firstSheet(zip));
  if (sheet == null) throw const FormatException('No worksheet');

  final shared = [
    if (_part(zip, 'xl/sharedStrings.xml') case final strings?)
      for (final item in _all(strings, 'si')) _text(item),
  ];

  final rows = <int, Map<int, Object>>{};
  var rowNumber = 0;
  for (final row in _all(sheet, 'row')) {
    rowNumber = int.tryParse(row.getAttribute('r') ?? '') ?? rowNumber + 1;
    final cells = <int, Object>{};
    var column = -1;
    for (final cell in row.childElements.where((e) => e.name.local == 'c')) {
      column = _columnOf(cell.getAttribute('r')) ?? column + 1;
      final raw = cell.childElements
          .where((e) => e.name.local == 'v')
          .firstOrNull
          ?.innerText;
      final Object? value = switch (cell.getAttribute('t')) {
        's' => shared.elementAtOrNull(int.tryParse(raw ?? '') ?? -1),
        'inlineStr' => _text(cell),
        'str' => raw,
        // Hatalı formül ve doğru/yanlış hücreleri metin olarak kalır.
        'e' || 'b' || 'd' => raw,
        _ => num.tryParse(raw ?? '') ?? raw,
      };
      if (value is String && value.trim().isEmpty || value == null) continue;
      cells[column] = value;
    }
    if (cells.isNotEmpty) rows[rowNumber] = cells;
  }
  return rows;
}

/// Çalışma kitabındaki sıraya göre ilk sayfanın dosyası.
String _firstSheet(Archive zip) {
  final book = _part(zip, 'xl/workbook.xml');
  final links = _part(zip, 'xl/_rels/workbook.xml.rels');
  if (book == null) throw const FormatException('No workbook');
  final id = _all(book, 'sheet')
      .firstOrNull
      ?.attributes
      .where((a) => a.name.local == 'id')
      .firstOrNull
      ?.value;
  final target = links == null || id == null
      ? null
      : _all(links, 'Relationship')
          .where((r) => r.getAttribute('Id') == id)
          .firstOrNull
          ?.getAttribute('Target');
  if (target == null) return 'xl/worksheets/sheet1.xml';
  return target.startsWith('/') ? target.substring(1) : 'xl/$target';
}

/// Biçimlendirilmiş metnin parçalarını birleştirir; okunuş yardımları (rPh)
/// metne dahil değildir.
String _text(XmlElement item) => _all(item, 't')
    .where((t) => t.parentElement?.name.local != 'rPh')
    .map((t) => t.innerText)
    .join();

/// "C12" → 2
int? _columnOf(String? reference) {
  final letters = RegExp('^[A-Z]+').stringMatch(reference ?? '');
  if (letters == null) return null;
  return letters.codeUnits.fold(0, (n, c) => n * 26 + c - 64) - 1;
}
