import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'db_helper.dart';
import 'user_data.dart';

/// Denetlenmiş, geri yüklenmeye hazır yedek.
class Backup {
  final UserData data;

  /// Yedek, açık olan hesaptan başka bir hesapta alınmış.
  final bool fromOtherAccount;

  /// Fotoğrafların geçici konumu: dosya adı → açılmış dosya.
  final Map<String, File> _photos;
  final Directory _folder;

  Backup._(this.data, this.fromOtherAccount, this._photos, this._folder);

  Future<void> dispose() => BackupService._remove(_folder);
}

/// Yedek dosyası: veritabanı ve ürün fotoğraflarını taşıyan bir zip.
/// Eski sürümlerin yalnızca veritabanından oluşan .db yedekleri de okunur.
class BackupService {
  static const _dbEntry = 'smartstock.db';
  static const _photoFolder = 'photos';

  static Future<void> _remove(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e) {
      debugPrint('Temp cleanup error: $e');
    }
  }

  static Future<Directory> _tempFolder(String prefix) async =>
      (await getTemporaryDirectory()).createTemp(prefix);

  /// Yalnızca [uid] hesabının kayıtlarını ve fotoğraflarını içeren yedeği
  /// oluşturur, dosya yolunu döndürür.
  static Future<String> create(String uid) async {
    // Önceki yedekler telefonda birikmesin.
    final temp = await getTemporaryDirectory();
    await for (final old in temp.list()) {
      if (old is Directory && p.basename(old.path).startsWith('ss_backup_')) {
        await _remove(old);
      }
    }
    final folder = await _tempFolder('ss_backup_');
    final live = await DBHelper.instance.database;
    final copy = File(p.join(folder.path, _dbEntry));
    await File(live.path).copy(copy.path);

    // Cihazda kayıtları duran başka hesaplar dosyaya girmez.
    final db = await databaseFactory.openDatabase(
      copy.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final photos = <String>{};
    try {
      await db.transaction((txn) async {
        for (final table in [
          'stock_history',
          'price_history',
          'products',
          'categories',
          'brands',
        ]) {
          await txn.delete(
            table,
            where: 'user_id IS NULL OR user_id <> ?',
            whereArgs: [uid],
          );
        }
        await txn.delete('cloud_rows');
      });
      await db.execute('VACUUM');
      for (final row in await db.query('products', columns: ['image_path'])) {
        if (row['image_path'] case final String path) photos.add(path);
      }
    } finally {
      await db.close();
    }

    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final target = p.join(folder.path, 'smartstock_yedek_$stamp.zip');
    final zip = ZipFileEncoder()..create(target);
    try {
      await zip.addFile(copy, _dbEntry);
      for (final path in photos) {
        final file = File(path);
        if (!await file.exists()) continue;
        // Fotoğraflar zaten sıkıştırılmıştır.
        await zip.addFile(
          file,
          '$_photoFolder/${p.basename(path)}',
          ZipFileEncoder.STORE,
        );
      }
    } finally {
      await zip.close();
    }
    await copy.delete();
    return target;
  }

  /// Dosyayı mevcut kayıtlara dokunmadan açıp denetler. SmartStock yedeği
  /// değilse [FormatException] fırlatır.
  static Future<Backup> open(String path, String uid) async {
    final folder = await _tempFolder('ss_restore_');
    try {
      final dbFile = File(p.join(folder.path, _dbEntry));
      final photos = <String, File>{};
      if (await _startsWith(path, 'PK')) {
        await _unzip(path, dbFile, photos, folder);
      } else {
        await File(path).copy(dbFile.path);
      }
      if (!await _startsWith(dbFile.path, 'SQLite format 3')) {
        throw const FormatException('Not a SmartStock backup');
      }
      final (data, other) = await _read(dbFile.path, uid);
      return Backup._(data, other, photos, folder);
    } catch (e) {
      await _remove(folder);
      if (e is FormatException) rethrow;
      throw FormatException('Unreadable backup: $e');
    }
  }

  static Future<bool> _startsWith(String path, String signature) async {
    final file = File(path);
    if (!await file.exists()) return false;
    final head = <int>[];
    await for (final part in file.openRead(0, signature.length)) {
      head.addAll(part);
    }
    return String.fromCharCodes(head) == signature;
  }

  static Future<void> _unzip(
    String path,
    File dbFile,
    Map<String, File> photos,
    Directory folder,
  ) async {
    final input = InputFileStream(path);
    try {
      for (final entry in ZipDecoder().decodeBuffer(input).files) {
        if (!entry.isFile) continue;
        // Yalnızca beklenen girişler, kendi verdiğimiz adlarla yazılır.
        final File target;
        if (entry.name == _dbEntry) {
          target = dbFile;
        } else if (p.posix.dirname(entry.name) == _photoFolder) {
          target = File(p.join(folder.path, 'photo_${photos.length}'));
          photos[p.posix.basename(entry.name)] = target;
        } else {
          continue;
        }
        final output = OutputFileStream(target.path);
        entry.writeContent(output);
        await output.close();
      }
    } finally {
      await input.close();
    }
  }

  static Future<(UserData, bool)> _read(String path, String uid) async {
    final db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      const required = {
        'categories': {'id', 'name'},
        'products': {'id', 'name', 'category_id', 'stock', 'purchase_price'},
        'stock_history': {'product_id', 'type', 'amount', 'date'},
      };
      for (final MapEntry(key: table, value: columns) in required.entries) {
        if (!(await UserData.columnsOf(db, table)).containsAll(columns)) {
          throw FormatException('Missing table or columns: $table');
        }
      }
      final check = await db.rawQuery('PRAGMA quick_check');
      if (check.first.values.first != 'ok') {
        throw const FormatException('Damaged database');
      }

      // Açık hesabın kayıtları, yoksa dosyada en çok ürünü olan hesap.
      final counts = <String?, int>{};
      for (final table in ['products', 'categories']) {
        final hasOwner =
            (await UserData.columnsOf(db, table)).contains('user_id');
        for (final row in await db.query(table)) {
          final owner = hasOwner ? row['user_id'] as String? : null;
          counts[owner] =
              (counts[owner] ?? 0) + (table == 'products' ? 1000 : 1);
        }
      }
      String? owner = uid;
      if (!counts.containsKey(uid) && counts.isNotEmpty) {
        owner = counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
      }
      return (
        await UserData.read(db, owner),
        owner != null && owner != uid,
      );
    } finally {
      await db.close();
    }
  }

  /// [uid] hesabının kayıtlarını yedektekilerle değiştirir. Hata olursa
  /// mevcut kayıtlar değişmez.
  static Future<void> restore(Backup backup, String uid) async {
    final docs = await getApplicationDocumentsDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final copied = <String, String>{};
    try {
      for (final (i, MapEntry(key: name, value: file))
          in backup._photos.entries.indexed) {
        final target =
            p.join(docs.path, 'product_${stamp}_$i${p.extension(name)}');
        await file.copy(target);
        copied[name] = target;
      }

      /// Yedekteki fotoğraf; eski .db yedeklerinde cihazda duran dosya.
      String? photo(Object? path) {
        if (path is! String) return null;
        final name = p.basename(path);
        if (copied[name] case final String target) return target;
        for (final local in [path, p.join(docs.path, name)]) {
          if (File(local).existsSync()) return local;
        }
        return null;
      }

      final data = backup.data;
      await UserData(
        categories: data.categories,
        brands: data.brands,
        products: [
          for (final row in data.products)
            {...row, 'image_path': photo(row['image_path'])},
        ],
        stockHistory: data.stockHistory,
        priceHistory: data.priceHistory,
      ).replaceFor(await DBHelper.instance.database, uid);
    } catch (_) {
      for (final path in copied.values) {
        try {
          await File(path).delete();
        } catch (_) {}
      }
      rethrow;
    }
  }
}
