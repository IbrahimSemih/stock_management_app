import 'dart:io';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' show TtfParser;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stock_management/l10n/app_localizations.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/services/db_helper.dart';
import 'package:stock_management/services/export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final db = DBHelper.instance;
  late Directory root;

  setUp(() async {
    await initializeDateFormatting();
    root = Directory.systemTemp.createTempSync('smartstock_test');
    for (final dir in ['docs', 'temp']) {
      Directory(p.join(root.path, dir)).createSync();
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => p.join(
        root.path,
        call.method == 'getTemporaryDirectory' ? 'temp' : 'docs',
      ),
    );
    final category =
        await db.insert('categories', {'name': 'Kırtasiye', 'user_id': 'u1'});
    for (final (i, (name, uid, deleted)) in const [
      ('Çığ Öğütücü Şişe İğne', 'u1', null),
      ('Defter A4 çizgili, sert kapak, 120 yaprak, geri dönüşümlü', 'u1', null),
      ('Kalem 😀', 'u1', null),
      ('Silinen', 'u1', '2026-01-02'),
      ('Yabancı', 'u2', null),
    ].indexed) {
      await db.insert('products', {
        'name': name,
        'category_id': i == 1 ? 0 : category,
        'stock': 1250,
        'purchase_price': 1234.5,
        'sale_price': 2000,
        'created_at': '2026-01-05T10:00:00',
        'updated_at': '2026-01-05T10:00:00',
        'user_id': uid,
        'deleted_at': deleted,
      });
    }
  });
  tearDown(() async {
    await db.closeDatabase();
    root.deleteSync(recursive: true);
  });

  for (final (lang, headers, uncategorized) in const [
    ('tr', ['Ürün adı', 'Barkod', 'Kategori'], 'Kategorisiz'),
    ('en', ['Product Name', 'Barcode', 'Category'], 'Uncategorized'),
  ]) {
    final l10n = AppLocalizations(Locale(lang));

    test('Excel ($lang) uygulama dilindedir', () async {
      final path = await ExportService.exportToExcel('u1', l10n);
      final sheet =
          Excel.decodeBytes(File(path).readAsBytesSync()).tables.values.single;
      String cell(int row, int column) =>
          '${sheet.rows[row][column]?.value ?? ''}';
      expect([for (var i = 0; i < 3; i++) cell(0, i)], headers);
      // Silinen ürün ve başka hesap dosyaya girmez.
      expect(sheet.maxRows, 4);
      expect(
        [for (var i = 1; i < 4; i++) cell(i, 2)],
        contains(uncategorized),
      );
      expect(cell(1, 10), startsWith('2026-01-05'));
    });

    test('PDF ($lang) internetsiz oluşur, öncekiler birikmez', () async {
      // Test ortamında ağ istekleri zaten kapalıdır.
      await ExportService.exportToExcel('u1', l10n);
      final path = await ExportService.exportToPDF(
        'u1',
        l10n,
        currency: lang == 'tr' ? 'TRY' : 'EUR',
        currencySymbol: lang == 'tr' ? '₺' : '€',
      );
      final bytes = File(path).readAsBytesSync();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(Directory(p.dirname(path)).listSync(), hasLength(1));
      if (Platform.environment['PDF_OUT'] case final String out) {
        File(path).copySync(p.join(out, 'report_$lang.pdf'));
      }
    });
  }

  test('her para birimi PDF yazı tipiyle yazılabilir', () async {
    for (final name in ['Roboto-Regular', 'Roboto-Bold']) {
      final font = TtfParser(await rootBundle.load('assets/fonts/$name.ttf'));
      for (final c in SettingsProvider.availableCurrencies) {
        final unit = ExportService.pdfCurrency(c['code']!, c['symbol']!);
        expect(
          unit.runes.where((r) => !font.charToGlyphIndexMap.containsKey(r)),
          isEmpty,
          reason: c['code'],
        );
      }
    }
  });
}
