import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:excel/excel.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';
import '../services/db_helper.dart';
import '../utils/constants.dart';

class ExportService {
  static final DBHelper _db = DBHelper.instance;

  // Excel Export
  static Future<String> exportToExcel() async {
    final excel = Excel.createExcel();
    excel.rename(excel.getDefaultSheet()!, 'Ürünler');
    final sheet = excel['Ürünler'];

    // Headers
    sheet.appendRow([
      TextCellValue('ID'),
      TextCellValue('Ürün Adı'),
      TextCellValue('Barkod'),
      TextCellValue('Kategori'),
      TextCellValue('Stok'),
      TextCellValue('Alış Fiyatı'),
      TextCellValue('Satış Fiyatı'),
      TextCellValue('Açıklama'),
      TextCellValue('Oluşturulma Tarihi'),
    ]);

    // Get products
    final productRows = await _db.query('products', orderBy: 'name');
    final categoryRows = await _db.query('categories');

    final categories = <int, String>{};
    for (var row in categoryRows) {
      categories[row['id'] as int] = row['name'] as String;
    }

    // Add products
    for (var row in productRows) {
      final categoryId = row['category_id'] as int?;
      final categoryName = categoryId != null
          ? categories[categoryId] ?? 'N/A'
          : 'N/A';

      sheet.appendRow([
        IntCellValue(row['id'] as int),
        TextCellValue(row['name'] as String),
        TextCellValue(row['barcode'] as String? ?? ''),
        TextCellValue(categoryName),
        IntCellValue(row['stock'] as int),
        DoubleCellValue((row['purchase_price'] as num).toDouble()),
        DoubleCellValue((row['sale_price'] as num).toDouble()),
        TextCellValue(row['description'] as String? ?? ''),
        TextCellValue(row['created_at'] as String),
      ]);
    }

    // Save file
    final directory = await getApplicationDocumentsDirectory();
    final fileName =
        'smartstock_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.xlsx';
    final filePath = '${directory.path}/$fileName';
    final file = File(filePath);
    await file.writeAsBytes(excel.encode()!);

    return filePath;
  }

  // PDF Export
  static Future<String> exportToPDF({String currencySymbol = '₺'}) async {
    // Türkçe karakter desteği için Google Fonts yükle
    final regularFont = await PdfGoogleFonts.notoSansRegular();
    final boldFont = await PdfGoogleFonts.notoSansBold();
    
    final pdf = pw.Document();

    // Get products
    final productRows = await _db.query('products', orderBy: 'name');
    final categoryRows = await _db.query('categories');

    final categories = <int, String>{};
    for (var row in categoryRows) {
      categories[row['id'] as int] = row['name'] as String;
    }

    final products = productRows.map((row) {
      final categoryId = row['category_id'] as int?;
      final categoryName = categoryId != null
          ? categories[categoryId] ?? 'N/A'
          : 'N/A';

      return {
        'id': row['id'],
        'name': row['name'] as String,
        'barcode': row['barcode'] as String? ?? '',
        'category': categoryName,
        'stock': row['stock'] as int,
        'purchasePrice': (row['purchase_price'] as num).toDouble(),
        'salePrice': (row['sale_price'] as num).toDouble(),
      };
    }).toList();

    final money = NumberFormat.decimalPatternDigits(
      locale: 'tr',
      decimalDigits: 2,
    );
    String price(double value) => '$currencySymbol${money.format(value)}';
    double valueOf(Map<String, Object?> p) =>
        (p['stock'] as int) * (p['purchasePrice'] as double);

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
                'Stok Raporu',
                style: pw.TextStyle(font: boldFont, fontSize: 20),
              ),
              pw.Text(
                '${AppConstants.appName} · '
                '${DateFormat('dd.MM.yyyy').format(DateTime.now())}',
                style: const pw.TextStyle(fontSize: 10, color: muted),
              ),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Row(
            children: [
              figure('Ürün', '${products.length}'),
              figure(
                'Toplam adet',
                '${products.fold<int>(0, (s, p) => s + (p['stock'] as int))}',
              ),
              figure(
                'Stok değeri (alış fiyatıyla)',
                price(products.fold<double>(0, (s, p) => s + valueOf(p))),
              ),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.TableHelper.fromTextArray(
            headers: ['Ürün', 'Kategori', 'Stok', 'Alış', 'Satış', 'Değer'],
            data: [
              for (final p in products)
                [
                  p['name'],
                  p['category'],
                  '${p['stock']}',
                  price(p['purchasePrice'] as double),
                  price(p['salePrice'] as double),
                  price(valueOf(p)),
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

    // Save file
    final directory = await getApplicationDocumentsDirectory();
    final fileName =
        'smartstock_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.pdf';
    final filePath = '${directory.path}/$fileName';
    final file = File(filePath);
    await file.writeAsBytes(await pdf.save());

    return filePath;
  }

  // Share file
  static Future<void> shareFile(String filePath) async {
    await Share.shareXFiles([XFile(filePath)]);
  }

  // Database Backup
  static Future<String> backupDatabase() async {
    final directory = await getApplicationDocumentsDirectory();
    final dbPath = '${directory.path}/${AppConstants.dbName}';
    final sourceFile = File(dbPath);

    if (!await sourceFile.exists()) {
      throw Exception('Veritabanı dosyası bulunamadı');
    }

    final backupFileName =
        'smartstock_backup_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.db';
    final backupPath = '${directory.path}/$backupFileName';

    await sourceFile.copy(backupPath);

    return backupPath;
  }

  /// Dosya SQLite imzasını taşıyor mu? Mevcut veriler silinmeden önce bakılır.
  static bool isDatabase(Uint8List? bytes) {
    const signature = 'SQLite format 3';
    return bytes != null &&
        bytes.length > signature.length &&
        String.fromCharCodes(bytes, 0, signature.length) == signature;
  }

  // Database Restore (bytes ile - FilePicker withData:true için)
  static Future<void> restoreDatabaseFromBytes(Uint8List backupBytes) async {
    if (!isDatabase(backupBytes)) {
      throw const FormatException('Geçerli bir yedek dosyası değil');
    }
    
    debugPrint('Yedek dosyası boyutu: ${backupBytes.length} bytes');
    
    final directory = await getApplicationDocumentsDirectory();
    final dbPath = '${directory.path}/${AppConstants.dbName}';
    final targetFile = File(dbPath);

    // Veritabanı bağlantısını kapat
    try {
      await _db.closeDatabase();
      // Bağlantının tamamen kapanması için bekle
      await Future.delayed(const Duration(milliseconds: 300));
    } catch (e) {
      debugPrint('Veritabanı kapatma hatası (devam ediliyor): $e');
    }

    // Mevcut veritabanı dosyasını sil (varsa)
    if (await targetFile.exists()) {
      try {
        await targetFile.delete();
        await Future.delayed(const Duration(milliseconds: 100));
      } catch (e) {
        debugPrint('Mevcut veritabanı silme hatası: $e');
        // Dosya kullanımda olabilir, tekrar dene
        await Future.delayed(const Duration(milliseconds: 500));
        if (await targetFile.exists()) {
          try {
            await targetFile.delete();
          } catch (e2) {
            debugPrint('İkinci silme denemesi hatası: $e2');
            throw Exception('Mevcut veritabanı silinemedi. Uygulamayı yeniden başlatıp tekrar deneyin.');
          }
        }
      }
    }

    // Yedek dosyasını yaz
    try {
      await targetFile.writeAsBytes(backupBytes);
      debugPrint('Veritabanı geri yüklendi: $dbPath');
    } catch (e) {
      debugPrint('Veritabanı yazma hatası: $e');
      throw Exception('Veritabanı yazılamadı: $e');
    }
  }
}
