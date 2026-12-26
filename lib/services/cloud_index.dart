import 'dart:convert';
import 'db_helper.dart';
import 'user_data.dart';

/// Buluta en son yüklenen kayıtların özetleri (tablo → numara → özet).
/// Cihazdaki kayıtlarla karşılaştırılınca yalnızca değişenler bulunur.
typedef CloudIndex = Map<String, Map<String, String>>;

class CloudIndexStore {
  static Future<CloudIndex> read(String uid) async {
    final index = <String, Map<String, String>>{};
    for (final row in await DBHelper.instance.query(
      'cloud_rows',
      where: 'user_id = ?',
      whereArgs: [uid],
    )) {
      (index[row['kind'] as String] ??= {})[row['row_id'] as String] =
          row['hash'] as String;
    }
    return index;
  }

  static Future<void> write(String uid, CloudIndex index) async {
    final db = await DBHelper.instance.database;
    await db.transaction((txn) async {
      await txn.delete('cloud_rows', where: 'user_id = ?', whereArgs: [uid]);
      final batch = txn.batch();
      for (final MapEntry(key: kind, value: rows) in index.entries) {
        for (final MapEntry(key: id, value: hash) in rows.entries) {
          batch.insert('cloud_rows', {
            'user_id': uid,
            'kind': kind,
            'row_id': id,
            'hash': hash,
          });
        }
      }
      await batch.commit(noResult: true);
    });
  }

  static Future<void> clear(String uid) =>
      DBHelper.instance.delete('cloud_rows', 'user_id = ?', [uid]);

  /// Kaydın içeriğinin 64 bitlik özeti (FNV-1a). Uygulama kapanıp açılınca da
  /// aynı kalmalıdır; Dart'ın `hashCode` değeri bunu garanti etmez.
  static String hash(Row row) {
    var h = 0xcbf29ce484222325;
    for (final byte in utf8.encode(jsonEncode(row))) {
      h = (h ^ byte) * 0x100000001b3;
    }
    return h.toRadixString(16);
  }
}
