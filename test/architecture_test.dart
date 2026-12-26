import 'dart:async';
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
import 'package:stock_management/models/category.dart';
import 'package:stock_management/models/product.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/inventory/brand_provider.dart';
import 'package:stock_management/providers/inventory/category_provider.dart';
import 'package:stock_management/providers/inventory/product_provider.dart';
import 'package:stock_management/providers/stock/stock_history_provider.dart';
import 'package:stock_management/providers/sync_provider.dart';
import 'package:stock_management/screens/auth/splash_screen.dart';
import 'package:stock_management/services/db_helper.dart';
import 'package:stock_management/services/inventory_repository.dart';
import 'package:stock_management/services/sync_service.dart';
import 'package:stock_management/services/user_data.dart';
import 'package:stock_management/utils/constants.dart';
import 'package:stock_management/utils/movement_reason.dart';

/// Yüklemeleri sayan, istenince hata veren bulut.
class _Cloud extends SyncService {
  final uploads = <int>[];
  Object? error;
  Completer<void>? hold;
  @override
  Future<void> upload(UserData data, {bool overwrite = false}) async {
    if (error != null && !overwrite) throw error!;
    uploads.add(data.productCount);
    await hold?.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final db = DBHelper.instance;
  late Directory root;
  late InventoryRepository repository;
  String? account;

  setUp(() {
    databaseFactory = databaseFactoryFfiNoIsolate;
    root = Directory.systemTemp.createTempSync('smartstock_test');
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => root.path,
    );
    account = 'u1';
    repository = InventoryRepository(account: () => account);
  });
  tearDown(() async {
    await db.closeDatabase();
    root.deleteSync(recursive: true);
  });

  Product product(String name, {int stock = 5}) => Product(
        name: name,
        categoryId: 0,
        stock: stock,
        purchasePrice: 1,
        salePrice: 2,
        createdAt: '2026-01-01T10:00:00',
        updatedAt: '2026-01-01T10:00:00',
      );

  group('veritabanı yükseltme', () {
    Future<Map<String, Set<String>>> schema() async {
      final live = await db.database;
      return {
        for (final t in await live.rawQuery(
          "SELECT name FROM sqlite_master WHERE type IN ('table', 'index') "
          "AND name NOT LIKE 'sqlite_%'",
        ))
          t['name'] as String:
              await UserData.columnsOf(live, t['name'] as String),
      };
    }

    Future<void> old(int version, List<String> statements) async {
      final live = await databaseFactory.openDatabase(
        p.join(root.path, 'smartstock.db'),
        options: OpenDatabaseOptions(
          version: version,
          onCreate: (d, _) async {
            for (final sql in statements) {
              await d.execute(sql);
            }
          },
        ),
      );
      await live.close();
    }

    const first = [
      'CREATE TABLE categories(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)',
      'CREATE TABLE products(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, barcode TEXT, category_id INTEGER, stock INTEGER NOT NULL DEFAULT 0, purchase_price REAL NOT NULL DEFAULT 0, sale_price REAL NOT NULL DEFAULT 0, image_path TEXT, description TEXT, created_at TEXT, updated_at TEXT)',
      'CREATE TABLE stock_history(id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER NOT NULL, type TEXT NOT NULL, amount INTEGER NOT NULL, date TEXT, note TEXT)',
    ];

    test('her eski sürüm yeni kurulumla aynı yapıya ulaşır', () async {
      final fresh = await schema();
      const second = [
        'CREATE TABLE brands(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE)',
        'CREATE TABLE price_history(id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER NOT NULL, old_purchase_price REAL, new_purchase_price REAL, old_sale_price REAL, new_sale_price REAL, date TEXT)',
      ];
      final third = [
        'ALTER TABLE products ADD COLUMN brand_id INTEGER',
        'ALTER TABLE products ADD COLUMN model TEXT',
        for (final t in ['products', 'categories', 'brands', 'stock_history'])
          'ALTER TABLE $t ADD COLUMN user_id TEXT',
      ];
      const fourth = [
        'ALTER TABLE products ADD COLUMN deleted_at TEXT',
        'ALTER TABLE price_history ADD COLUMN user_id TEXT',
        'CREATE UNIQUE INDEX brands_user_name ON brands(user_id, name)',
      ];
      for (final (version, statements) in [
        (1, first),
        (2, [...first, ...second]),
        // Eski kod sütun ekleyemese de sürümü yükseltiyordu.
        (3, [...first, ...second]),
        (3, [...first, ...second, ...third]),
        (4, [...first, ...second, ...third, ...fourth]),
      ]) {
        await db.closeDatabase();
        File(p.join(root.path, 'smartstock.db')).deleteSync();
        await old(version, statements);
        expect(await schema(), fresh, reason: 'sürüm $version');
      }
    });

    test('eski sürümün bir kez açtığı yeni veritabanı da yükseltilir',
        () async {
      final fresh = await schema();
      await repository.addProduct(product('A'));
      await db.insert('cloud_rows', {
        'user_id': 'u1',
        'kind': 'products',
        'row_id': '1',
        'hash': 'x',
      });
      await db.execute('PRAGMA user_version = 4');
      await db.closeDatabase();
      expect(await schema(), fresh);
      expect(await db.query('products'), hasLength(1));
      expect(await db.query('cloud_rows'), isEmpty);
    });

    test('nottaki neden iki dilde de ayrılır, kullanıcı notu kalır', () async {
      const notes = [
        'Satış',
        'Sale – fair',
        'Tedarikçiye iade – kırık – 2 koli',
        'Initial stock',
        'Stok Düzeltme',
        'Satışa hazır',
        'elle yazılmış',
      ];
      await old(1, [
        ...first,
        "INSERT INTO products(id, name) VALUES(1, 'Kalem')",
        for (final n in notes)
          "INSERT INTO stock_history(product_id, type, amount, date, note) VALUES(1, 'OUT', 1, 'x', '$n')",
        "INSERT INTO stock_history(product_id, type, amount, date) VALUES(1, 'IN', 9, 'x')",
      ]);
      const expected = [
        ('sale', null),
        ('sale', 'fair'),
        ('supplier_return', 'kırık – 2 koli'),
        ('opening', null),
        ('adjustment', null),
        (null, 'Satışa hazır'),
        (null, 'elle yazılmış'),
        (null, null),
      ];
      Future<List<(Object?, Object?)>> read() async => [
            for (final r in await db.query('stock_history', orderBy: 'id'))
              (r['reason'], r['note']),
          ];
      expect(await read(), expected);

      // Eski bir yedek ya da bulut kopyası da aynı sonucu verir.
      await UserData(
        products: const [
          {'id': 1, 'name': 'Kalem'},
        ],
        stockHistory: [
          for (final n in [...notes, null])
            {'product_id': 1, 'type': 'OUT', 'amount': 1, 'note': n},
        ],
      ).replaceFor(await db.database, 'u1');
      expect((await read()).skip(8), expected);
    });
  });

  test('değişen kayıtlar okununca listeler baştan okunmuş gibi olur',
      () async {
    final products = ProductProvider(repository);
    final history = StockHistoryProvider(repository);
    final kalem = await products.addProduct(product('Kalem'));
    final defter = await products.addProduct(product('Şerit'));
    await products.addProduct(product('Çanta', stock: 0));
    await history.loadHistory();
    await products.changeStock(
      kalem,
      2,
      'OUT',
      reason: MovementReason.sale,
      date: DateTime(2026, 1, 1),
    );
    await Future.wait([history.loadNew(), history.loadNew()]);
    await products.changeStock(defter, 4, 'IN');
    await products.updateProduct(products.findById(kalem)!..name = 'Zımba');
    await products.deleteProduct(defter);
    await history.loadNew();

    final fresh = ProductProvider(repository);
    final freshHistory = StockHistoryProvider(repository);
    await fresh.loadAllProducts();
    await freshHistory.loadHistory();
    expect(products.products.map((p) => p.name), ['Çanta', 'Zımba']);
    expect(
      [for (final p in products.products) p.toMap()],
      [for (final p in fresh.products) p.toMap()],
    );
    expect(products.findAny(defter)?.isDeleted, isTrue);
    expect(
      [for (final h in history.history) h.toMap()],
      [for (final h in freshHistory.history) h.toMap()],
    );
  });

  test('hesap yokken okuma boş döner, yazma hata verir', () async {
    await repository.saveCategory(Category(name: 'Ofis'));
    account = null;
    expect(await repository.categories(), isEmpty);
    await expectLater(
      repository.saveCategory(Category(name: 'Ev')),
      throwsStateError,
    );
    expect(await db.query('categories'), hasLength(1));
  });

  group('kısmi bulut yüklemesi', () {
    late FakeFirebaseFirestore store;
    late SyncService sync;
    setUp(() {
      store = FakeFirebaseFirestore();
      sync = SyncService(
        firestore: store,
        auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
      );
    });
    Future<void> upload() async => sync.upload(await repository.snapshot());
    Future<Map<String, Object?>> cloud(String name) async => {
          for (final d in (await store.collection('users/u1/$name').get()).docs)
            d.id: d.data(),
        };

    test('yalnızca değişen kayıt yazılır, silinen silinir', () async {
      final a = await repository.addProduct(product('A'));
      final b = await repository.addProduct(product('B'));
      await repository.saveCategory(Category(name: 'Ofis'));
      await upload();
      // Buluttaki işaret, belgeye yeniden yazılıp yazılmadığını gösterir.
      for (final id in [a, b]) {
        await store.doc('users/u1/products/$id').update({'isaret': 1});
      }
      await repository.changeStock(a, 1, 'IN');
      final category = (await repository.categories()).single.id!;
      await repository.deleteCategory(category);
      await upload();
      final products = await cloud('products');
      expect((products['$a']! as Map)['stock'], 6);
      expect((products['$a']! as Map).containsKey('isaret'), isFalse);
      expect((products['$b']! as Map).containsKey('isaret'), isTrue);
      expect(await cloud('stock_history'), hasLength(3));
      expect(await cloud('categories'), isEmpty);

      final copy = (await sync.peek())!.id;
      await upload();
      expect((await sync.peek())!.id, copy, reason: 'değişiklik yoktu');
    });

    test('yarıda kalan yüklemenin artığı sonrakinde temizlenir', () async {
      await repository.addProduct(product('A'));
      await upload();
      // Yükleme kayıtları yazmış ama bitmeden kesilmiş.
      await store.doc('users/u1/products/99').set({'id': 99, 'name': 'X'});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cloud_attempt_u1', 'yarim');
      await upload();
      expect(await cloud('products'), hasLength(1));
      expect(prefs.getString('cloud_attempt_u1'), isNull);
    });

    test('yükleme sürerken silinen kayıtlar bulut kopyasını boşaltamaz',
        () async {
      await repository.addProduct(product('A'));
      await upload();
      await repository.addProduct(product('B'));
      final running = upload().catchError((_) {});
      await SyncService.forgetCopy('u1');
      await repository.clear();
      await running;
      await repository.addProduct(product('C'));
      await expectLater(upload(), throwsA(isA<CloudConflict>()));
      expect((await cloud('products')).length, greaterThanOrEqualTo(1));
    });

    test('hesap silinirken süren yükleme kopyayı geri getirmez', () async {
      await repository.addProduct(product('A'));
      final running = sync.upload(await repository.snapshot());
      SyncService.paused = true;
      addTearDown(() => SyncService.paused = false);
      await expectLater(upload(), throwsStateError);
      await sync.deleteAll();
      await running;
      expect(await cloud('products'), isEmpty);
      expect(await sync.peek(), isNull);
    });

    test('yanıtı kaybolan yükleme başka cihazın kopyası sanılmaz', () async {
      await repository.addProduct(product('A'));
      await upload();
      final prefs = await SharedPreferences.getInstance();
      final id = (await sync.peek())!.id!;
      await prefs.setString('cloud_copy_u1', 'önceki');
      await prefs.setString('cloud_attempt_u1', id);
      await upload();
      expect(prefs.getString('cloud_copy_u1'), (await sync.peek())!.id);
    });
  });

  group('otomatik bulut kopyası', () {
    late _Cloud cloud;
    late SyncProvider sync;
    Future<void> wait([int ms = 60]) =>
        Future<void>.delayed(Duration(milliseconds: ms));
    SyncProvider create() => SyncProvider(
          service: cloud,
          repository: repository,
          auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
          delay: const Duration(milliseconds: 20),
        );
    setUp(() async {
      cloud = _Cloud();
      sync = create();
      await wait();
    });
    tearDown(() => sync.dispose());

    test('kapalıyken yüklemez, açıkken art arda değişiklikler birleşir',
        () async {
      await repository.addProduct(product('A'));
      await wait();
      expect(cloud.uploads, isEmpty);
      await sync.setEnabled(true);
      await repository.addProduct(product('B'));
      await repository.addProduct(product('C'));
      expect(sync.hasPending, isTrue);
      await wait();
      expect(cloud.uploads, [3]);
      expect(sync.hasPending, isFalse);
    });

    test('bağlantı yoksa değişiklik bekler, uygulama yeniden açılınca gider',
        () async {
      await sync.setEnabled(true);
      cloud.error = Exception('offline');
      await repository.addProduct(product('A'));
      await wait();
      expect(sync.hasPending, isTrue);
      sync.dispose();
      cloud.error = null;
      sync = create();
      await wait(120);
      expect(cloud.uploads, [1]);
      expect(sync.hasPending, isFalse);
    });

    test('çevrimdışı açılan kopya sonradan yüklenir', () async {
      await repository.addProduct(product('A'));
      cloud.error = Exception('offline');
      await sync.setEnabled(true);
      await wait();
      expect(sync.hasPending, isTrue);
      cloud.error = null;
      await sync.flush();
      expect(cloud.uploads, [1]);
    });

    test('yükleme sürerken gelen değişiklik de yüklenir', () async {
      await sync.setEnabled(true);
      cloud.hold = Completer();
      await repository.addProduct(product('A'));
      await wait();
      expect(cloud.uploads, [1]);
      await repository.addProduct(product('B'));
      await wait();
      cloud.hold!.complete();
      await wait(120);
      expect(cloud.uploads, [1, 2]);
      expect(sync.hasPending, isFalse);
    });

    test('başka cihazın kopyası ezilmez, seçim beklenir', () async {
      await sync.setEnabled(true);
      cloud.error = const CloudConflict(CloudCopy(products: 9));
      await repository.addProduct(product('A'));
      await wait();
      expect(sync.needsDecision, isTrue);
      await repository.addProduct(product('B'));
      await wait();
      expect(cloud.uploads, isEmpty);
      await sync.upload(overwrite: true);
      expect(cloud.uploads, [2]);
      expect([sync.needsDecision, sync.hasPending], [false, false]);
    });
  });

  testWidgets('açılışta oturumu yalnızca Firebase belirler', (tester) async {
    for (final (signedIn, marker, route, ended) in [
      // Önceden işaret yoksa oturum açıkken de giriş ekranı geliyordu.
      (true, false, AppConstants.routeDashboard, false),
      (true, true, AppConstants.routeDashboard, false),
      (false, true, AppConstants.routeLogin, true),
      (false, false, AppConstants.routeLogin, false),
    ]) {
      SharedPreferences.setMockInitialValues({
        AppConstants.keyOnboardingCompleted: true,
        if (marker) AppConstants.keyIsLoggedIn: true,
      });
      account = null; // Veritabanı bu denemenin konusu değil.
      RouteSettings? opened;
      await tester.pumpWidget(
        MultiProvider(
          key: UniqueKey(),
          providers: [
            ChangeNotifierProvider(
              create: (_) => AuthProvider(
                auth: MockFirebaseAuth(
                  signedIn: signedIn,
                  mockUser: MockUser(uid: 'u1'),
                ),
              ),
            ),
            ChangeNotifierProvider(create: (_) => ProductProvider(repository)),
            ChangeNotifierProvider(create: (_) => CategoryProvider(repository)),
            ChangeNotifierProvider(create: (_) => BrandProvider(repository)),
            ChangeNotifierProvider(
              create: (_) => StockHistoryProvider(repository),
            ),
          ],
          child: MaterialApp(
            home: const SplashScreen(),
            onGenerateRoute: (s) {
              opened = s;
              return MaterialPageRoute(builder: (_) => const SizedBox());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(opened?.name, route);
      expect((opened?.arguments as Map)['sessionEnded'], ended);
    }
  });
}
