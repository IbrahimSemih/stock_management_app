import 'dart:io';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stock_management/l10n/app_localizations.dart';
import 'package:stock_management/models/product.dart';
import 'package:stock_management/models/stock_history.dart';
import 'package:stock_management/providers/inventory/category_provider.dart';
import 'package:stock_management/providers/inventory/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock/stock_history_provider.dart';
import 'package:stock_management/screens/reports/reports_screen.dart';
import 'package:stock_management/screens/stock/stock_history_screen.dart';
import 'package:stock_management/services/backup_service.dart';
import 'package:stock_management/services/db_helper.dart';
import 'package:stock_management/services/inventory_repository.dart';
import 'package:stock_management/services/sync_service.dart';
import 'package:stock_management/services/user_data.dart';
import 'package:stock_management/utils/app_theme.dart';
import 'package:stock_management/utils/movement_reason.dart';

class FixedHistory extends StockHistoryProvider {
  FixedHistory(this._items);
  final List<StockHistory> _items;
  @override
  List<StockHistory> get history => _items;
}

class FixedProducts extends ProductProvider {
  FixedProducts(this._deletedOne);
  final Product _deletedOne;
  @override
  Product? findAny(int? id) => id == _deletedOne.id ? _deletedOne : null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final db = DBHelper.instance;
  final auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1'));
  late Directory root, docs, temp;
  late ProductProvider products;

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
    products = ProductProvider(
      InventoryRepository(account: () => auth.currentUser?.uid),
    );
  });
  tearDown(() async {
    await db.closeDatabase();
    root.deleteSync(recursive: true);
  });

  Product make({int stock = 5, double price = 1, String? photo}) => Product(
        name: 'Kalem',
        categoryId: 0,
        stock: stock,
        purchasePrice: price,
        salePrice: 2,
        imagePath: photo,
        createdAt: '2026-01-01',
        updatedAt: '2026-01-01',
      );

  Future<List<int>> movements() async => [
        for (final r in await db.query('stock_history', orderBy: 'id'))
          (r['type'] == 'IN' ? 1 : -1) * (r['amount'] as int),
      ];

  /// Verilen tabloya yazmayı bozar.
  Future<void> breakTable(String table) => db.execute(
        'CREATE TRIGGER broken BEFORE INSERT ON $table '
        "BEGIN SELECT RAISE(ABORT, 'disk'); END",
      );

  test('stok her zaman hareketlerin toplamına eşittir', () async {
    final id = await products.addProduct(make());
    await products.changeStock(id, 10, 'IN');
    await products.changeStock(id, 3, 'OUT');
    // Aynı anda gelen iki değişiklik birbirini ezmez.
    await Future.wait([
      products.changeStock(id, 2, 'IN'),
      products.changeStock(id, 4, 'OUT'),
    ]);
    await products.updateProduct(products.findById(id)!..stock = 7);
    expect(products.findById(id)!.stock, 7);
    expect((await movements()).reduce((a, b) => a + b), 7);
  });

  test('hareket yazılamazsa stok da ürün de değişmez', () async {
    final id = await products.addProduct(make());
    await breakTable('stock_history');
    await expectLater(products.changeStock(id, 1, 'IN'), throwsException);
    await expectLater(products.addProduct(make()), throwsException);
    await expectLater(
      products.updateProduct(make(stock: 9, price: 8)..id = id),
      throwsException,
    );
    final row = (await db.query('products')).single;
    expect([row['stock'], row['purchase_price']], [5, 1.0]);
    expect(await movements(), [5]);
  });

  test('fiyat geçmişi yazılamazsa düzenlemenin tamamı geri alınır', () async {
    final id = await products.addProduct(make());
    await breakTable('price_history');
    await expectLater(
      products.updateProduct(make(stock: 9, price: 8)..id = id),
      throwsException,
    );
    final row = (await db.query('products')).single;
    expect([row['stock'], row['purchase_price']], [5, 1.0]);
    expect(await movements(), [5]);
  });

  test('düzenleme fiyat değişikliğini bir kez kaydeder', () async {
    final id = await products.addProduct(make());
    await products.updateProduct(make(price: 8)..id = id);
    await products.updateProduct(make(price: 8)..id = id);
    final row = (await db.query('price_history')).single;
    expect(
      [row['old_purchase_price'], row['new_purchase_price'], row['user_id']],
      [1.0, 8.0, 'u1'],
    );
  });

  test('değiştirilen fotoğrafın eskisi silinir, aynı kalan durur', () async {
    final old = File(p.join(docs.path, 'product_1.jpg'))..writeAsBytesSync([1]);
    final next = File(p.join(docs.path, 'product_2.jpg'))
      ..writeAsBytesSync([2]);
    final id = await products.addProduct(make(photo: old.path));
    await products.updateProduct(make(photo: old.path)..id = id);
    expect(old.existsSync(), isTrue);
    await products.updateProduct(make(photo: next.path)..id = id);
    expect([old.existsSync(), next.existsSync()], [false, true]);
  });

  test('silinen ürün listeden çıkar, geçmişi yedekte ve bulutta kalır',
      () async {
    final photo = File(p.join(docs.path, 'product_1.jpg'))
      ..writeAsBytesSync([1]);
    final outside = File(p.join(root.path, 'album.jpg'))..writeAsBytesSync([1]);
    final id = await products.addProduct(make(photo: photo.path));
    final other = await products.addProduct(make(photo: outside.path));
    await products.changeStock(id, 2, 'OUT');
    await products.deleteProduct(id);
    await products.deleteProduct(other);

    Future<void> check() async {
      await products.loadAllProducts();
      expect(products.products, isEmpty);
      final data = await UserData.read(await db.database, 'u1');
      expect(data.productCount, 0);
      expect(data.stockHistory, hasLength(3));
      for (final h in data.stockHistory) {
        final product = products.findAny(h['product_id'] as int)!;
        expect((product.name, product.isDeleted), ('Kalem', true));
      }
    }

    await check();
    expect(photo.existsSync(), isFalse);
    // Uygulamanın klasörü dışındaki dosyaya dokunulmaz.
    expect(outside.existsSync(), isTrue);
    await expectLater(products.changeStock(id, 1, 'IN'), throwsStateError);

    final sync = SyncService(firestore: FakeFirebaseFirestore(), auth: auth);
    await sync.upload(await UserData.read(await db.database, 'u1'));
    expect((await sync.peek())!.products, 0);

    final backup =
        await BackupService.open(await BackupService.create('u1'), 'u1');
    await db.clearUserData('u1');
    await BackupService.restore(backup, 'u1');
    await backup.dispose();
    await check();

    await db.clearUserData('u1');
    final live = await db.database;
    expect(await sync.download((d) => d.replaceFor(live, 'u1')), isTrue);
    await check();
  });

  testWidgets('silinen ürün geçmişte ve raporda adıyla görünür',
      (tester) async {
    final gone = Product.fromMap({
      ...make().toMap(),
      'id': 9,
      'deleted_at': '2026-01-02',
    });
    final move = StockHistory(
      productId: 9,
      type: 'OUT',
      amount: 3,
      date: DateTime.now().toIso8601String(),
      reason: MovementReason.sale,
      note: 'fuar',
    );
    tester.view
      ..physicalSize = const Size(400, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final screen in const [StockHistoryScreen(), ReportsScreen()]) {
      await tester.pumpWidget(
        MultiProvider(
          key: UniqueKey(),
          providers: [
            ChangeNotifierProvider(create: (_) => SettingsProvider()),
            ChangeNotifierProvider(create: (_) => CategoryProvider()),
            ChangeNotifierProvider<ProductProvider>(
              create: (_) => FixedProducts(gone),
            ),
            ChangeNotifierProvider<StockHistoryProvider>(
              create: (_) => FixedHistory([move]),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            locale: const Locale('tr', 'TR'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: screen,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kalem (silindi)'), findsOneWidget);
      expect(
        find.textContaining(
          screen is ReportsScreen ? 'Çıkış · Satış' : 'Satış – fuar',
        ),
        findsOneWidget,
      );
    }
  });
}
