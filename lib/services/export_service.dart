import 'dart:io';
import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import '../l10n/app_localizations.dart';
import '../models/product.dart';
import '../utils/constants.dart';
import '../utils/stock_stats.dart';
import 'db_helper.dart';

/// Ürün listesini uygulamanın dilinde Excel ve PDF olarak dışa aktarır.
/// İnternet gerektirmez; yazı tipi uygulamayla birlikte gelir.
class ExportService {
  static const _folder = 'ss_export';

  static Future<List<Product>> _products(String uid) async {
    final rows = await DBHelper.instance.query(
      'products',
      where: 'user_id = ? AND deleted_at IS NULL',
      whereArgs: [uid],
    );
    return sortedByName(rows.map(Product.fromMap), (p) => p.name);
  }

  static Future<Map<int, String>> _categories(String uid) =>
      _names('categories', uid);

  /// Kategori ya da marka numarası → adı.
  static Future<Map<int, String>> _names(String table, String uid) async => {
        for (final row in await DBHelper.instance.query(
          table,
          where: 'user_id = ?',
          whereArgs: [uid],
        ))
          row['id'] as int: row['name'] as String,
      };

  /// Raporu geçici klasöre yazar; önceki raporlar telefonda birikmez.
  static Future<String> _write(List<int> bytes, String extension) async {
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, _folder));
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create();
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final file = File(p.join(dir.path, 'smartstock_$stamp.$extension'));
    await file.writeAsBytes(bytes);
    return file.path;
  }

  /// Ürün dosyasının sütunları (çeviri anahtarları). Dışa aktarılan dosya
  /// aynı başlıklarla yeniden içe aktarılabilir.
  static const importColumns = [
    'product_name',
    'barcode',
    'category',
    'brand',
    'model',
    'stock',
    'low_stock_threshold',
    'purchase_price',
    'sale_price',
    'description',
  ];

  /// Doldurulup içe aktarılacak örnek dosya.
  static Future<String> importTemplate(AppLocalizations l10n) async {
    final excel = Excel.createExcel();
    final name = l10n.tr('products');
    excel.rename(excel.getDefaultSheet()!, name);
    excel[name]
      ..appendRow([for (final key in importColumns) TextCellValue(l10n.tr(key))])
      ..appendRow([
        TextCellValue(l10n.tr('import_sample_name')),
        TextCellValue('8690000000001'),
        TextCellValue(l10n.tr('import_sample_category')),
        TextCellValue(''),
        TextCellValue(''),
        IntCellValue(24),
        IntCellValue(5),
        DoubleCellValue(12.5),
        DoubleCellValue(20),
        TextCellValue(''),
      ]);
    return _write(excel.encode()!, 'xlsx');
  }

  static Future<String> exportToExcel(String uid, AppLocalizations l10n) async {
    final products = await _products(uid);
    final categories = await _categories(uid);
    final brands = await _names('brands', uid);
    final excel = Excel.createExcel();
    final name = l10n.tr('products');
    excel.rename(excel.getDefaultSheet()!, name);
    final sheet = excel[name];

    sheet.appendRow([
      for (final key in const [...importColumns, 'created_at'])
        TextCellValue(l10n.tr(key)),
    ]);
    for (final product in products) {
      final created = DateTime.tryParse(product.createdAt);
      sheet.appendRow([
        TextCellValue(product.name),
        TextCellValue(product.barcode ?? ''),
        TextCellValue(
          categories[product.categoryId] ?? l10n.tr('uncategorized'),
        ),
        TextCellValue(brands[product.brandId] ?? ''),
        TextCellValue(product.model ?? ''),
        IntCellValue(product.stock),
        product.minStock == null ? null : IntCellValue(product.minStock!),
        DoubleCellValue(product.purchasePrice),
        DoubleCellValue(product.salePrice),
        TextCellValue(product.description ?? ''),
        created == null
            ? TextCellValue(product.createdAt)
            : DateCellValue.fromDateTime(created),
      ]);
    }
    return _write(excel.encode()!, 'xlsx');
  }

  /// Fiyatın başına yazılacak simge. PDF yazı tipinde Arapça harf olmadığından
  /// Riyal ve Dirhem'de simge yerine para biriminin kodu yazılır.
  static String pdfCurrency(String code, String symbol) =>
      RegExp('[\u0600-\u06FF]').hasMatch(symbol) ? '$code ' : symbol;

  static Future<String> exportToPDF(
    String uid,
    AppLocalizations l10n, {
    required String currency,
    required String currencySymbol,
  }) async {
    Future<pw.Font> font(String name) async =>
        pw.Font.ttf(await rootBundle.load('assets/fonts/$name.ttf'));
    final regularFont = await font('Roboto-Regular');
    final boldFont = await font('Roboto-Bold');

    final products = await _products(uid);
    final categories = await _categories(uid);
    final lang = l10n.locale.languageCode;
    final whole = NumberFormat.decimalPattern(lang);
    final money = NumberFormat.decimalPatternDigits(
      locale: lang,
      decimalDigits: 2,
    );
    final unit = pdfCurrency(currency, currencySymbol);
    String price(double value) => '$unit${money.format(value)}';
    double valueOf(Product product) => product.stock * product.purchasePrice;

    final title = l10n.tr('stock_report');
    final pdf = pw.Document(title: title, creator: AppConstants.appName);

    const brand = PdfColor.fromInt(0xFF0A5D5A);
    const line = PdfColor.fromInt(0xFFDDE4E2);
    const muted = PdfColor.fromInt(0xFF55655F);

    pw.Widget figure(String label, String value) => pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                label,
                style: const pw.TextStyle(fontSize: 9, color: muted),
              ),
              pw.SizedBox(height: 2),
              pw.Text(value, style: pw.TextStyle(font: boldFont, fontSize: 14)),
            ],
          ),
        );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            '${context.pageNumber} / ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 9, color: muted),
          ),
        ),
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                title,
                style: pw.TextStyle(font: boldFont, fontSize: 20),
              ),
              pw.Text(
                '${AppConstants.appName} · '
                '${DateFormat('d MMMM yyyy', lang).format(DateTime.now())}',
                style: const pw.TextStyle(fontSize: 10, color: muted),
              ),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Row(
            children: [
              figure(l10n.tr('product'), whole.format(products.length)),
              figure(
                l10n.tr('total_units'),
                whole.format(products.fold<int>(0, (s, e) => s + e.stock)),
              ),
              figure(
                l10n.tr('stock_value_cost'),
                price(products.fold<double>(0, (s, e) => s + valueOf(e))),
              ),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.TableHelper.fromTextArray(
            headers: [
              for (final key in const [
                'product',
                'category',
                'stock',
                'purchase_short',
                'sale_short',
                'value_short',
              ])
                l10n.tr(key),
            ],
            data: [
              for (final e in products)
                [
                  e.name,
                  categories[e.categoryId] ?? l10n.tr('uncategorized'),
                  whole.format(e.stock),
                  price(e.purchasePrice),
                  price(e.salePrice),
                  price(valueOf(e)),
                ],
            ],
            border: const pw.TableBorder(
              horizontalInside: pw.BorderSide(color: line, width: .5),
              bottom: pw.BorderSide(color: line, width: .5),
            ),
            headerStyle: pw.TextStyle(
              font: boldFont,
              fontSize: 9,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: brand),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellPadding:
                const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            columnWidths: const {
              0: pw.FlexColumnWidth(3),
              1: pw.FlexColumnWidth(2),
              2: pw.FlexColumnWidth(1),
              3: pw.FlexColumnWidth(1.6),
              4: pw.FlexColumnWidth(1.6),
              5: pw.FlexColumnWidth(1.8),
            },
            cellAlignments: {
              for (var i = 0; i < 6; i++)
                i: i < 2 ? pw.Alignment.centerLeft : pw.Alignment.centerRight,
            },
          ),
        ],
      ),
    );

    return _write(await pdf.save(), 'pdf');
  }

  static Future<void> shareFile(String filePath) async {
    await SharePlus.instance.share(ShareParams(files: [XFile(filePath)]));
  }
}
