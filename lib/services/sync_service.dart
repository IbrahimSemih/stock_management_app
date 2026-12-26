import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';
import 'cloud_index.dart';
import 'user_data.dart';

/// Hesabın buluttaki kopyası.
class CloudCopy {
  /// Her yüklemede değişir; kopyayı en son hangi cihazın yazdığını belli eder.
  final String? id;
  final DateTime? time;
  final int products;
  const CloudCopy({this.id, this.time, required this.products});
}

/// Buluttaki kopya bu cihazdan yüklenmemiş; üzerine yazmak veri kaybettirir.
class CloudConflict implements Exception {
  final CloudCopy copy;
  const CloudConflict(this.copy);
}

/// Kayıtların Firestore'daki kopyasını yükler, indirir ve siler. Fotoğraflar
/// kopyaya dahil değildir.
class SyncService {
  SyncService({FirebaseFirestore? firestore, FirebaseAuth? auth})
      : _givenStore = firestore,
        _givenAuth = auth;

  final FirebaseFirestore? _givenStore;
  final FirebaseAuth? _givenAuth;

  /// İnternet yokken Firestore yanıtı süresiz bekler; bu süre sınırdır.
  static const _timeout = Duration(seconds: 20);

  /// Firestore'un toplu yazmada her sürümde kabul ettiği güvenli boyut.
  static const _batchSize = 400;

  static const _server = GetOptions(source: Source.server);

  /// Koleksiyon → (veritabanı sütunu → buluttaki alan).
  static const _fields = {
    'categories': {'id': 'id', 'name': 'name'},
    'brands': {'id': 'id', 'name': 'name'},
    'products': {
      'id': 'id',
      'name': 'name',
      'barcode': 'barcode',
      'category_id': 'categoryId',
      'brand_id': 'brandId',
      'model': 'model',
      'stock': 'stock',
      'min_stock': 'minStock',
      'purchase_price': 'purchasePrice',
      'sale_price': 'salePrice',
      'image_path': 'imagePath',
      'description': 'description',
      'created_at': 'createdAt',
      'updated_at': 'updatedAt',
      'deleted_at': 'deletedAt',
    },
    'stock_history': {
      'id': 'id',
      'product_id': 'productId',
      'type': 'type',
      'amount': 'amount',
      'date': 'date',
      'reason': 'reason',
      'note': 'note',
    },
    'price_history': {
      'id': 'id',
      'product_id': 'productId',
      'old_purchase_price': 'oldPurchasePrice',
      'new_purchase_price': 'newPurchasePrice',
      'old_sale_price': 'oldSalePrice',
      'new_sale_price': 'newSalePrice',
      'date': 'date',
    },
  };

  FirebaseFirestore get _store => _givenStore ?? FirebaseFirestore.instance;

  static Future<void>? _prepared;

  /// Firestore'un telefonda tuttuğu kopyayı kapatır ve öncekini siler. Hep
  /// sunucudan okunduğu için gereksizdir; eski kayıtları tutar, işlemle
  /// yazılanları bilmediğinden sonraki okumayı dakikalarca bekletebilir.
  Future<void> _prepare() => _givenStore != null
      ? Future.value()
      : _prepared ??= () async {
          try {
            _store.settings = const Settings(persistenceEnabled: false);
            await _store.clearPersistence();
          } catch (e) {
            debugPrint('Firestore cache error: $e');
          }
        }();

  String get _uid {
    final user = (_givenAuth ?? FirebaseAuth.instance).currentUser;
    if (user == null) throw StateError('User not authenticated');
    return user.uid;
  }

  DocumentReference<Map<String, dynamic>> get _user =>
      _store.collection('users').doc(_uid);
  DocumentReference<Map<String, dynamic>> get _metadata =>
      _user.collection('data').doc('metadata');

  static String _linkKey(String uid) => 'cloud_copy_$uid';

  /// Cihazdaki kayıtlar toptan değiştiğinde ya da silindiğinde çağrılır;
  /// sonraki yükleme buluttaki kopyanın üzerine sormadan yazmaz.
  ///
  /// Kayıtlara dokunmadan ÖNCE çağrılmalıdır; o sırada süren bir yükleme de
  /// bittiğinde kopyayı bu cihazınki saymaz.
  static Future<void> forgetCopy(String uid) async {
    _forgotten++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_linkKey(uid));
    await prefs.remove(_attemptKey(uid));
  }

  static int _forgotten = 0;

  /// Hesap silinirken yükleme başlamaz; silinen kopya yeniden oluşmasın.
  static bool paused = false;

  /// Süren yükleme; hatası burada taşınmaz.
  static Future<void>? _active;

  static Future<void> _remember(String uid, String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_linkKey(uid), id);
    await prefs.remove(_attemptKey(uid));
  }

  /// Başlamış ama bittiği öğrenilememiş yüklemenin kimliği.
  static String _attemptKey(String uid) => 'cloud_attempt_$uid';

  Future<QuerySnapshot<Map<String, dynamic>>> _all(String collection) async {
    await _prepare();
    return _user.collection(collection).get(_server).timeout(_timeout);
  }

  /// İşlem (transaction) kullanılır: toplu yazma bağlantı kesilince sıraya
  /// girer ve kullanıcıya hata gösterildikten sonra kendiliğinden tamamlanırdı.
  Future<void> _commit(List<void Function(Transaction)> writes) async {
    for (var i = 0; i < writes.length; i += _batchSize) {
      await _store.runTransaction(
        (txn) async {
          for (final write in writes.skip(i).take(_batchSize)) {
            write(txn);
          }
        },
        timeout: _timeout,
      ).timeout(_timeout);
    }
  }

  /// Buluttaki kopyanın özeti; kopya yoksa null.
  Future<CloudCopy?> peek() async {
    await _prepare();
    final meta = await _metadata.get(_server).timeout(_timeout);
    final data = meta.data();
    if (data == null) return null;
    final products = data['products'] as int? ??
        (await _user.collection('products').count().get().timeout(_timeout))
            .count;
    return CloudCopy(
      id: data['copyId'] as String?,
      time: (data['lastSyncTime'] as Timestamp?)?.toDate(),
      products: products ?? 0,
    );
  }

  /// Bulutu [data] ile bire bir eşitler; cihazda silinenler buluttan da
  /// silinir. Son yüklemeden sonra yalnızca değişen kayıtlar gönderilir.
  /// Kopyayı bu cihaz yazmadıysa ve [overwrite] verilmediyse [CloudConflict]
  /// fırlatır.
  Future<void> upload(UserData data, {bool overwrite = false}) {
    if (paused) return Future.error(StateError('Uploads are paused'));
    final run = _upload(data, overwrite);
    _active = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _upload(UserData data, bool overwrite) async {
    final uid = _uid;
    final forgotten = _forgotten;
    final prefs = await SharedPreferences.getInstance();
    final copy = await peek();
    final attempt = prefs.getString(_attemptKey(uid));
    final last = prefs.getString(_linkKey(uid));
    final ours = copy == null ||
        (copy.id != null && (copy.id == last || copy.id == attempt));
    if (!ours && !overwrite) throw CloudConflict(copy);

    // Bulut son yüklediğimiz haldeyse farkı cihazda biliriz. Yarım kalmış bir
    // yükleme varsa ya da kopya bizim değilse buluttaki kayıtlara bakılır.
    final intact = copy?.id != null && copy!.id == last && attempt == null;
    final before = intact ? await CloudIndexStore.read(uid) : const {};
    final known = before.isNotEmpty;

    final rows = {
      'categories': data.categories,
      'brands': data.brands,
      'products': data.products,
      'stock_history': data.stockHistory,
      'price_history': data.priceHistory,
    };
    final after = <String, Map<String, String>>{};
    final sets = <void Function(Transaction)>[];
    final deletes = <void Function(Transaction)>[];
    for (final MapEntry(key: name, value: fields) in _fields.entries) {
      final target = _user.collection(name);
      final hashes = after[name] = {};
      final previous = before[name] ?? const {};
      for (final row in rows[name]!) {
        final id = '${row['id']}';
        final values = {for (final f in fields.entries) f.value: row[f.key]};
        hashes[id] = CloudIndexStore.hash(values);
        if (previous[id] == hashes[id]) continue;
        sets.add(
          (t) => t.set(
            target.doc(id),
            {...values, 'syncedAt': FieldValue.serverTimestamp()},
          ),
        );
      }
      final stored = known
          ? previous.keys
          : [for (final doc in (await _all(name)).docs) doc.id];
      for (final id in stored) {
        if (!hashes.containsKey(id)) deletes.add((t) => t.delete(target.doc(id)));
      }
    }
    if (known && sets.isEmpty && deletes.isEmpty) return;

    final random = Random.secure();
    final id = [
      for (var i = 0; i < 4; i++) random.nextInt(1 << 32).toRadixString(16),
    ].join('-');
    if (forgotten != _forgotten) throw StateError('Records were replaced');
    await prefs.setString(_attemptKey(uid), id);
    // Önce yeni kayıtlar yazılır; yarıda kalırsa bulutta eksik değil fazla
    // olur. Kopyanın kimliği en son, küçük yüklemelerde aynı işlemde yazılır.
    await _commit([
      ...sets,
      ...deletes,
      (t) => t.set(
            _user,
            {'lastSyncTime': FieldValue.serverTimestamp()},
            SetOptions(merge: true),
          ),
      (t) => t.set(_metadata, {
            'copyId': id,
            'products': data.productCount,
            'lastSyncTime': FieldValue.serverTimestamp(),
          }),
    ]);
    if (forgotten != _forgotten) return;
    await CloudIndexStore.write(uid, after);
    await _remember(uid, id);
  }

  /// Buluttaki kopyayı indirip [apply] ile yerine koyar. Kopya yoksa ya da
  /// boşsa hiçbir şeye dokunmadan false döner.
  Future<bool> download(Future<void> Function(UserData) apply) async {
    final uid = _uid;
    final copy = await peek();
    if (copy == null) return false;
    Future<List<Row>> rows(String name) async => [
          for (final doc in (await _all(name)).docs)
            {
              for (final f in _fields[name]!.entries) f.key: doc.data()[f.value],
            },
        ];
    final data = UserData(
      categories: await rows('categories'),
      brands: await rows('brands'),
      products: await rows('products'),
      stockHistory: await rows('stock_history'),
      priceHistory: await rows('price_history'),
    );
    if (data.isEmpty) return false;
    await apply(data);
    await CloudIndexStore.clear(uid);
    // Eski sürümlerin kopyasında kimlik yoktur; sonraki yükleme sorar.
    copy.id == null ? await forgetCopy(uid) : await _remember(uid, copy.id!);
    return true;
  }

  /// Hesabın buluttaki bütün kayıtlarını siler.
  Future<void> deleteAll() async {
    final uid = _uid;
    await _active;
    final writes = <void Function(Transaction)>[];
    for (final name in [..._fields.keys, 'data']) {
      for (final doc in (await _all(name)).docs) {
        writes.add((b) => b.delete(doc.reference));
      }
    }
    writes.add((b) => b.delete(_user));
    await _commit(writes);
    await forgetCopy(uid);
  }
}
