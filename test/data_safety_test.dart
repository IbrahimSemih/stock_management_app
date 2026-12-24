import 'dart:io';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/inventory/brand_provider.dart';
import 'package:stock_management/providers/inventory/category_provider.dart';
import 'package:stock_management/providers/inventory/product_provider.dart';
import 'package:stock_management/providers/stock/stock_history_provider.dart';
import 'package:stock_management/services/backup_service.dart';
import 'package:stock_management/services/db_helper.dart';
import 'package:stock_management/services/sync_service.dart';
import 'package:stock_management/services/user_data.dart';
import 'package:stock_management/utils/constants.dart';
import 'package:stock_management/widgets/session_guard.dart';

class OfflineSync extends SyncService {
  @override
  Future<void> deleteAll() async => throw Exception('offline');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final db = DBHelper.instance;
  late Directory root, docs, temp;

  setUp(() {
    root = Directory.systemTemp.createTempSync('smartstock_test');
    docs = Directory(p.join(root.path, 'docs'))..createSync();
    temp = Directory(p.join(root.path, 'temp'))..createSync();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async =>
          call.method == 'getTemporaryDirectory' ? temp.path : docs.path,
    );
  });
  tearDown(() async {
    await db.closeDatabase();
    root.deleteSync(recursive: true);
  });

  /// Kategori, marka, ürün, stok hareketi ve fiyat değişikliği olan bir hesap.
  Future<int> seed(String uid, {String name = 'Kalem', String? photo}) async {
    final category =
        await db.insert('categories', {'name': 'Ofis', 'user_id': uid});
    final brand = await db.insert('brands', {'name': 'Nova', 'user_id': uid});
    final id = await db.insert('products', {
      'name': name,
      'category_id': category,
      'brand_id': brand,
      'stock': 5,
      'purchase_price': 1.5,
      'sale_price': 2.0,
      'image_path': photo,
      'created_at': '2026-01-01',
      'updated_at': '2026-01-01',
      'user_id': uid,
    });
    await db.insert('stock_history', {
      'product_id': id,
      'type': 'IN',
      'amount': 5,
      'date': '2026-01-01',
      'user_id': uid,
    });
    await db.insert('price_history', {
      'product_id': id,
      'old_purchase_price': 1.0,
      'new_purchase_price': 1.5,
      'old_sale_price': 2.0,
      'new_sale_price': 2.0,
      'date': '2026-01-02',
      'user_id': uid,
    });
    return id;
  }

  Future<UserData> dataOf(String uid) async =>
      UserData.read(await db.database, uid);

  /// Hesabın kayıtları eksiksiz ve birbirine doğru bağlı mı?
  Future<void> expectSeeded(String uid, {String name = 'Kalem'}) async {
    final d = await dataOf(uid);
    final product = d.products.single;
    expect(product['name'], name);
    expect(product['purchase_price'], 1.5);
    expect(d.categories.single['id'], product['category_id']);
    expect(d.brands.single['id'], product['brand_id']);
    expect(d.stockHistory.single['product_id'], product['id']);
    expect(d.priceHistory.single['new_purchase_price'], 1.5);
  }

  Future<List<int>> counts(String uid) async {
    final d = await dataOf(uid);
    return [
      d.categories.length,
      d.brands.length,
      d.products.length,
      d.stockHistory.length,
      d.priceHistory.length,
    ];
  }

  Future<void> restoreFile(String path, String uid) async {
    final backup = await BackupService.open(path, uid);
    await BackupService.restore(backup, uid);
    await backup.dispose();
  }

  group('veritabanı', () {
    test('silme fiyat geçmişini de siler, başka hesaba dokunmaz', () async {
      await seed('u1');
      await seed('u2');
      await db.clearUserData('u1');
      expect(await counts('u1'), [0, 0, 0, 0, 0]);
      expect(await db.query('price_history'), hasLength(1));
      await expectSeeded('u2');
    });

    test('3. sürüm veritabanı kayıp olmadan yükseltilir', () async {
      final old = await databaseFactory.openDatabase(
        p.join(docs.path, 'smartstock.db'),
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (d, _) async {
            for (final sql in [
              'CREATE TABLE categories(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, user_id TEXT)',
              'CREATE TABLE brands(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE, user_id TEXT)',
              'CREATE TABLE products(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, barcode TEXT, category_id INTEGER, stock INTEGER NOT NULL DEFAULT 0, purchase_price REAL NOT NULL DEFAULT 0, sale_price REAL NOT NULL DEFAULT 0, image_path TEXT, description TEXT, created_at TEXT, updated_at TEXT, brand_id INTEGER, model TEXT, user_id TEXT)',
              'CREATE TABLE stock_history(id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER NOT NULL, type TEXT NOT NULL, amount INTEGER NOT NULL, date TEXT, note TEXT, user_id TEXT)',
              'CREATE TABLE price_history(id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER NOT NULL, old_purchase_price REAL, new_purchase_price REAL, old_sale_price REAL, new_sale_price REAL, date TEXT, user_id TEXT)',
              "INSERT INTO categories VALUES(4,'Ofis','u1')",
              "INSERT INTO brands VALUES(7,'Nova','u1')",
              "INSERT INTO products(id,name,category_id,brand_id,stock,purchase_price,sale_price,created_at,updated_at,user_id) VALUES(9,'Kalem',4,7,5,1.5,2,'x','x','u1')",
              "INSERT INTO stock_history VALUES(1,9,'IN',5,'x',NULL,'u1')",
              "INSERT INTO price_history VALUES(1,9,1,1.5,2,2,'x',NULL)",
            ]) {
              await d.execute(sql);
            }
          },
        ),
      );
      await old.close();
      await expectSeeded('u1');
      expect((await dataOf('u1')).brands.single['id'], 7);
      expect((await db.query('price_history')).single['user_id'], 'u1');
      // Marka adı artık yalnızca aynı hesapta benzersizdir.
      await db.insert('brands', {'name': 'Nova', 'user_id': 'u2'});
      await expectLater(
        db.insert('brands', {'name': 'Nova', 'user_id': 'u1'}),
        throwsA(anything),
      );
    });
  });

  group('yedek', () {
    test('fotoğraflarla birlikte geri gelir, başka hesabı taşımaz', () async {
      final photo = File(p.join(docs.path, 'product_1.jpg'))
        ..writeAsBytesSync([1, 2, 3, 4]);
      await seed('u1', photo: photo.path);
      await seed('u2', name: 'Gizli');
      final path = await BackupService.create('u1');

      final opened = await BackupService.open(path, 'u2');
      expect(opened.data.products.single['name'], 'Kalem');
      expect(opened.fromOtherAccount, isTrue);
      await opened.dispose();

      // Yeni telefon: kayıtlar ve fotoğraf yok.
      await db.clearUserData('u1');
      photo.deleteSync();
      await restoreFile(path, 'u1');
      await expectSeeded('u1');
      await expectSeeded('u2', name: 'Gizli');
      final restored = (await dataOf('u1')).products.single['image_path'];
      expect(File(restored as String).readAsBytesSync(), [1, 2, 3, 4]);
    });

    test('başka hesapta geri yüklenince kayıtlar görünür', () async {
      await seed('u1');
      final path = await BackupService.create('u1');
      await db.clearUserData('u1');
      await restoreFile(path, 'yeni');
      await expectSeeded('yeni');
    });

    test('eski sürümün .db yedeği okunur', () async {
      await seed('u1');
      final path = p.join(root.path, 'eski.db');
      File((await db.database).path).copySync(path);
      await db.clearUserData('u1');
      await restoreFile(path, 'u1');
      await expectSeeded('u1');
    });

    test('ilgisiz ya da bozuk dosya reddedilir, kayıtlar kalır', () async {
      await seed('u1');
      final other = p.join(root.path, 'other.db');
      final o = await databaseFactory.openDatabase(
        other,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await o.execute('CREATE TABLE chats(id INTEGER)');
      await o.close();
      final backup = File(await BackupService.create('u1')).readAsBytesSync();
      final files = {
        'text.txt': 'merhaba'.codeUnits,
        'empty.db': <int>[],
        'half.zip': backup.sublist(0, backup.length ~/ 2),
        'half.db': File((await db.database).path).readAsBytesSync().sublist(0, 5000),
      };
      final paths = [other];
      for (final MapEntry(key: name, value: bytes) in files.entries) {
        final file = File(p.join(root.path, name))..writeAsBytesSync(bytes);
        paths.add(file.path);
      }
      for (final path in paths) {
        await expectLater(
          BackupService.open(path, 'u1'),
          throwsFormatException,
          reason: path,
        );
      }
      await expectSeeded('u1');
      expect(
        temp.listSync().where((d) => d.path.contains('ss_restore_')),
        isEmpty,
      );
    });

    test('yükleme yarıda hata verirse eski kayıtlar kalır', () async {
      await seed('u1');
      const broken = UserData(
        categories: [
          {'id': 1, 'name': 'Yeni'},
        ],
        products: [
          {'id': 1, 'name': null, 'category_id': 1},
        ],
      );
      await expectLater(
        broken.replaceFor(await db.database, 'u1'),
        throwsA(anything),
      );
      await expectSeeded('u1');
    });
  });

  group('bulut', () {
    late FakeFirebaseFirestore store;
    late SyncService sync;
    setUp(() {
      store = FakeFirebaseFirestore();
      sync = SyncService(
        firestore: store,
        auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
      );
    });
    Future<int> cloudCount(String name) async =>
        (await store.collection('users/u1/$name').get()).docs.length;
    Future<bool> download() async {
      final live = await db.database;
      return sync.download((data) => data.replaceFor(live, 'u1'));
    }

    test('kopya eksiksiz geri gelir ve yeniden yüklenebilir', () async {
      await seed('u1');
      await sync.upload(await dataOf('u1'));
      await db.clearUserData('u1');
      expect(await download(), isTrue);
      await expectSeeded('u1');
      await sync.upload(await dataOf('u1'));
      expect(await cloudCount('products'), 1);
    });

    test('cihazda silinen buluttan da silinir', () async {
      final id = await seed('u1');
      await sync.upload(await dataOf('u1'));
      await db.delete('stock_history', 'product_id = ?', [id]);
      await db.delete('products', 'id = ?', [id]);
      await sync.upload(await dataOf('u1'));
      expect(await cloudCount('products'), 0);
      expect(await cloudCount('stock_history'), 0);
      expect(await cloudCount('categories'), 1);
    });

    test('boş cihaz buluttaki kopyayı sormadan ezmez', () async {
      await seed('u1');
      await sync.upload(await dataOf('u1'));
      await db.clearUserData('u1');
      await SyncService.forgetCopy('u1');
      await expectLater(
        sync.upload(await dataOf('u1')),
        throwsA(isA<CloudConflict>().having((e) => e.copy.products, 'ürün', 1)),
      );
      expect(await cloudCount('products'), 1);
      await sync.upload(await dataOf('u1'), overwrite: true);
      expect(await cloudCount('products'), 0);
    });

    test('kopya yoksa indirme kayıtlara dokunmaz', () async {
      await seed('u1');
      expect(await download(), isFalse);
      await expectSeeded('u1');
    });

    test('400 kayıttan büyük kopya eksiksiz yüklenir', () async {
      final id = await seed('u1');
      final live = await db.database;
      final batch = live.batch();
      for (var i = 0; i < 950; i++) {
        batch.insert('stock_history', {
          'product_id': id,
          'type': 'IN',
          'amount': 1,
          'date': 'x',
          'user_id': 'u1',
        });
      }
      await batch.commit(noResult: true);
      await sync.upload(await dataOf('u1'));
      expect(await cloudCount('stock_history'), 951);
    });

    test('tamamen silinir, başka hesaba dokunmaz', () async {
      await seed('u1');
      await sync.upload(await dataOf('u1'));
      await store.doc('users/u2/products/1').set({'name': 'x'});
      await sync.deleteAll();
      for (final name in [
        'categories',
        'brands',
        'products',
        'stock_history',
        'price_history',
        'data',
      ]) {
        expect(await cloudCount(name), 0, reason: name);
      }
      expect((await store.doc('users/u1').get()).exists, isFalse);
      expect((await store.doc('users/u2/products/1').get()).exists, isTrue);
    });
  });

  group('hesap', () {
    MockFirebaseAuth signedIn() => MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: 'u1', email: 'a@example.com'),
        );

    test('silinince bulut, cihaz ve fotoğraflar temizlenir', () async {
      final photo = File(p.join(docs.path, 'product_1.jpg'))
        ..writeAsBytesSync([1]);
      final report = File(p.join(docs.path, 'smartstock_20260101_101010.pdf'))
        ..writeAsBytesSync([1]);
      await seed('u1', photo: photo.path);
      final store = FakeFirebaseFirestore();
      final auth = signedIn();
      final sync = SyncService(firestore: store, auth: auth);
      await sync.upload(await dataOf('u1'));

      final provider = AuthProvider(auth: auth, sync: sync);
      expect(await provider.deleteAccount('123456'), isTrue);
      expect(provider.user, isNull);
      expect(provider.takeSessionLost(), isFalse);
      expect((await store.collection('users/u1/products').get()).docs, isEmpty);
      expect(await counts('u1'), [0, 0, 0, 0, 0]);
      expect(photo.existsSync() || report.existsSync(), isFalse);
      expect(File((await db.database).path).existsSync(), isTrue);
    });

    test('bulut silinemezse hesap ve kayıtlar kalır', () async {
      await seed('u1');
      final auth = signedIn();
      final provider = AuthProvider(auth: auth, sync: OfflineSync());
      expect(await provider.deleteAccount('123456'), isFalse);
      expect(provider.errorMessage, 'cloud_delete_failed');
      expect(auth.currentUser, isNotNull);
      await expectSeeded('u1');
    });

    test('oturum kendiliğinden kapanınca kayıtlar silinmez', () async {
      await seed('u1');
      final auth = signedIn();
      final provider = AuthProvider(auth: auth);
      await auth.signOut(); // Uygulamanın çıkış düğmesinden değil.
      await pumpEventQueue();
      expect(provider.user, isNull);
      expect(provider.takeSessionLost(), isTrue);
      expect(provider.takeSessionLost(), isFalse);
      await expectSeeded('u1');
    });

    test('kullanıcı çıkınca bu cihazdaki kayıtları silinir', () async {
      await seed('u1');
      await seed('u2');
      final provider = AuthProvider(auth: signedIn());
      expect(await provider.signOut(), isTrue);
      await pumpEventQueue();
      expect(provider.takeSessionLost(), isFalse);
      expect(await counts('u1'), [0, 0, 0, 0, 0]);
      await expectSeeded('u2');
    });

    testWidgets('oturum kapanınca giriş ekranına dönülür', (tester) async {
      final auth = signedIn();
      final navigator = GlobalKey<NavigatorState>();
      Object? args;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider(auth: auth)),
            ChangeNotifierProvider(create: (_) => ProductProvider()),
            ChangeNotifierProvider(create: (_) => CategoryProvider()),
            ChangeNotifierProvider(create: (_) => BrandProvider()),
            ChangeNotifierProvider(create: (_) => StockHistoryProvider()),
          ],
          child: MaterialApp(
            navigatorKey: navigator,
            builder: (_, child) =>
                SessionGuard(navigator: navigator, child: child!),
            onGenerateRoute: (s) => MaterialPageRoute(
              builder: (_) {
                if (s.name != AppConstants.routeLogin) return const Text('ana');
                args = s.arguments;
                return const Text('giriş');
              },
            ),
          ),
        ),
      );
      expect(find.text('ana'), findsOneWidget);
      await tester.runAsync(auth.signOut);
      await tester.pumpAndSettle();
      expect(find.text('giriş'), findsOneWidget);
      expect(args, {'sessionEnded': true});
    });
  });
}
