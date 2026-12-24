import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  static Future<void> forgetCopy(String uid) async =>
      (await SharedPreferences.getInstance()).remove(_linkKey(uid));

  static Future<void> _remember(String uid, String id) async =>
      (await SharedPreferences.getInstance()).setString(_linkKey(uid), id);

  Future<QuerySnapshot<Map<String, dynamic>>> _all(String collection) =>
      _user.collection(collection).get(_server).timeout(_timeout);

  Future<void> _commit(List<void Function(WriteBatch)> writes) async {
    for (var i = 0; i < writes.length; i += _batchSize) {
      final batch = _store.batch();
      for (final write in writes.skip(i).take(_batchSize)) {
        write(batch);
      }
      await batch.commit().timeout(_timeout);
    }
  }

  /// Buluttaki kopyanın özeti; kopya yoksa null.
  Future<CloudCopy?> peek() async {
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
  /// silinir. Kopyayı bu cihaz yazmadıysa ve [overwrite] verilmediyse
  /// [CloudConflict] fırlatır.
  Future<void> upload(UserData data, {bool overwrite = false}) async {
    final uid = _uid;
    final prefs = await SharedPreferences.getInstance();
    final copy = await peek();
    final known = copy == null ||
        (copy.id != null && copy.id == prefs.getString(_linkKey(uid)));
    if (!known && !overwrite) throw CloudConflict(copy);

    final rows = {
      'categories': data.categories,
      'brands': data.brands,
      'products': data.products,
      'stock_history': data.stockHistory,
      'price_history': data.priceHistory,
    };
    final sets = <void Function(WriteBatch)>[];
    final deletes = <void Function(WriteBatch)>[];
    for (final MapEntry(key: name, value: fields) in _fields.entries) {
      final target = _user.collection(name);
      final kept = <String>{};
      for (final row in rows[name]!) {
        final id = '${row['id']}';
        kept.add(id);
        sets.add(
          (b) => b.set(target.doc(id), {
            for (final f in fields.entries) f.value: row[f.key],
            'syncedAt': FieldValue.serverTimestamp(),
          }),
        );
      }
      for (final doc in (await _all(name)).docs) {
        if (!kept.contains(doc.id)) deletes.add((b) => b.delete(doc.reference));
      }
    }
    // Önce yeni kayıtlar yazılır; yarıda kalırsa bulutta eksik değil fazla olur.
    await _commit(sets);
    await _commit(deletes);

    final random = Random.secure();
    final id = [
      for (var i = 0; i < 4; i++) random.nextInt(1 << 32).toRadixString(16),
    ].join('-');
    await _commit([
      (b) => b
        ..set(
          _user,
          {'lastSyncTime': FieldValue.serverTimestamp()},
          SetOptions(merge: true),
        )
        ..set(_metadata, {
          'copyId': id,
          'products': data.productCount,
          'lastSyncTime': FieldValue.serverTimestamp(),
        }),
    ]);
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
    // Eski sürümlerin kopyasında kimlik yoktur; sonraki yükleme sorar.
    copy.id == null ? await forgetCopy(uid) : await _remember(uid, copy.id!);
    return true;
  }

  /// Hesabın buluttaki bütün kayıtlarını siler.
  Future<void> deleteAll() async {
    final uid = _uid;
    final writes = <void Function(WriteBatch)>[];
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
