import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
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
import 'package:stock_management/l10n/app_tr.dart';
import 'package:stock_management/models/product.dart';
import 'package:stock_management/models/stock_history.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/inventory/brand_provider.dart';
import 'package:stock_management/providers/inventory/category_provider.dart';
import 'package:stock_management/providers/inventory/product_provider.dart';
import 'package:stock_management/providers/reminder_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock/stock_history_provider.dart';
import 'package:stock_management/screens/products/product_import_screen.dart';
import 'package:stock_management/screens/profile/profile_screen.dart';
import 'package:stock_management/screens/stock/stock_history_screen.dart';
import 'package:stock_management/services/db_helper.dart';
import 'package:stock_management/services/export_service.dart';
import 'package:stock_management/services/inventory_repository.dart';
import 'package:stock_management/services/product_import.dart';
import 'package:stock_management/services/stock_reminder.dart';
import 'package:stock_management/services/sync_service.dart';
import 'package:stock_management/utils/app_theme.dart';
import 'package:stock_management/utils/stock_stats.dart';

class _Reminder extends StockReminder {
  final log = <String>[];
  bool allowed = true;
  bool fails = false;
  @override
  Future<bool> launchedApp() async => false;
  @override
  Future<bool> askPermission() async => allowed;
  @override
  Future<void> cancel() async => log.add('iptal');
  @override
  Future<void> schedule({
    required int minutes,
    required String title,
    required String body,
    required String channelName,
  }) async {
    if (fails) throw PlatformException(code: 'x');
    log.add('$minutes|$title|$body');
  }
}

/// Bellekteki ürün ve hareketler; ekran testleri veritabanı beklemez.
class _Products extends ProductProvider {
  _Products(this.list);
  List<Product> list;
  bool enough = true;
  final undone = <int>[];
  List<ImportItem>? imported;
  @override
  List<Product> get products => list;
  @override
  Product? findById(int? id) => list.where((p) => p.id == id).firstOrNull;
  @override
  Future<bool> undoMovement(int movementId) async {
    if (enough) undone.add(movementId);
    return enough;
  }

  @override
  Future<void> importProducts(List<ImportItem> items) async =>
      imported = items;
}

class _History extends StockHistoryProvider {
  _History(this.list);
  List<StockHistory> list;
  @override
  List<StockHistory> get history => list;
  @override
  Future<void> loadNew() async {}
  @override
  void remove(int id) {
    list = list.where((h) => h.id != id).toList();
    notifyListeners();
  }
}

class _Categories extends CategoryProvider {
  @override
  Future<void> loadCategories() async {}
}

class _Brands extends BrandProvider {
  @override
  Future<void> loadBrands() async {}
}

class _RenamedUser extends Fake implements User {
  bool offline = false;
  @override
  String uid = 'u1';
  @override
  String? displayName = 'Ada';
  @override
  String? email = 'a@example.com';
  @override
  bool emailVerified = true;
  @override
  UserMetadata metadata = UserMetadata(0, 0);
  @override
  Future<void> updateDisplayName(String? name) async {
    if (offline) throw FirebaseAuthException(code: 'network-request-failed');
    displayName = name;
  }

  @override
  Future<void> reload() async {}
}

class _RenamedAuth extends Fake implements FirebaseAuth {
  _RenamedAuth(this.currentUser);
  @override
  final User currentUser;
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
}

/// Excel paketinin okuyamadığı türden bir dosya: LibreOffice gibi kendi sayı
/// biçimini tanımlar, metinleri hücrenin içine ya da parçalı yazar.
List<int> _foreignXlsx(String rows, {String shared = ''}) {
  final zip = Archive();
  void add(String name, String xml) {
    final bytes = utf8.encode(xml);
    zip.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  add(
    'xl/workbook.xml',
    '<x:workbook xmlns:x="$main" xmlns:r="urn:r"><x:sheets>'
        '<x:sheet name="A" sheetId="2" r:id="r7"/>'
        '<x:sheet name="B" sheetId="1" r:id="r1"/></x:sheets></x:workbook>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '<Relationships><Relationship Id="r1" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="r7" Target="/xl/worksheets/other.xml"/>'
        '</Relationships>',
  );
  add(
    'xl/styles.xml',
    '<styleSheet><numFmts><numFmt numFmtId="42" formatCode="0.0"/></numFmts>'
        '</styleSheet>',
  );
  add('xl/worksheets/sheet1.xml', '<worksheet><sheetData/></worksheet>');
  add('xl/sharedStrings.xml', '<sst xmlns="$main">$shared</sst>');
  add(
    'xl/worksheets/other.xml',
    '<worksheet xmlns="$main"><sheetData>$rows</sheetData></worksheet>',
  );
  return ZipEncoder().encode(zip)!;
}

String _row(int number, List<Object?> cells) => [
      '<row r="$number">',
      for (final (i, c) in cells.indexed)
        if (c != null)
          c is num
              ? '<c r="${String.fromCharCode(65 + i)}$number" s="1"><v>$c</v></c>'
              : '<c r="${String.fromCharCode(65 + i)}$number" t="inlineStr">'
                  '<is><t>$c</t></is></c>',
      '</row>',
    ].join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final db = DBHelper.instance;
  final auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1'));
  late Directory root;
  late InventoryRepository repository;
  late ProductProvider products;
  late StockHistoryProvider history;
  var account = 'u1';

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
    products = ProductProvider(repository);
    history = StockHistoryProvider(repository);
  });
  tearDown(() async {
    await db.closeDatabase();
    root.deleteSync(recursive: true);
  });

  Product make(
    String name, {
    int? id,
    int stock = 5,
    int? min,
    String? barcode,
  }) =>
      Product(
        id: id,
        name: name,
        barcode: barcode,
        categoryId: 0,
        stock: stock,
        minStock: min,
        purchasePrice: 1,
        salePrice: 2,
        createdAt: '2026-01-01T10:00:00',
        updatedAt: '2026-01-01T10:00:00',
      );

  Future<void> show(
    WidgetTester tester,
    Widget screen, {
    ProductProvider? products,
    StockHistoryProvider? history,
    AuthProvider? auth,
  }) async {
    tester.view
      ..physicalSize = const Size(360, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider.value(value: products ?? _Products([])),
          ChangeNotifierProvider.value(value: history ?? _History([])),
          ChangeNotifierProvider<CategoryProvider>(
            create: (_) => _Categories(),
          ),
          ChangeNotifierProvider<BrandProvider>(create: (_) => _Brands()),
          if (auth != null) ChangeNotifierProvider.value(value: auth),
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
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => screen),
                ),
                child: const Text('aç'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
  }

  group('ürüne özel eşik', () {
    test('genel eşiğin yerine geçer', () {
      final list = [
        make('A', stock: 8),
        make('B', stock: 8, min: 5),
        make('C', stock: 40, min: 50),
        make('D', stock: 1, min: 0),
        make('E', stock: 0, min: 0),
      ];
      expect(
        productsNeedingStock(list, 10).map((p) => p.name),
        ['E', 'A', 'C'],
      );
    });

    test('kaydedilir, silinebilir; bulut kopyasında ve yedekte korunur',
        () async {
      final id = await products.addProduct(make('Kalem', min: 3));
      final cloud = SyncService(
        firestore: FakeFirebaseFirestore(),
        auth: auth,
      );
      await cloud.upload(await repository.snapshot());
      await products.updateProduct(products.findById(id)!..minStock = null);
      expect((await repository.product(id))!.minStock, isNull);
      await cloud.download(repository.replaceAll);
      expect((await repository.products()).single.minStock, 3);
    });

    test('önceki sürümün veritabanına eklenir', () async {
      await products.addProduct(make('Kalem'));
      await db.execute('ALTER TABLE products DROP COLUMN min_stock');
      await db.execute('PRAGMA user_version = 5');
      await db.closeDatabase();
      expect((await repository.products()).single.minStock, isNull);
      expect((await repository.products()).single.name, 'Kalem');
    });
  });

  group('hareketi geri alma', () {
    test('kaydı siler, stoğu düzeltir', () async {
      final id = await products.addProduct(make('Kalem'));
      final sale = await products.changeStock(id, 2, 'OUT');
      final entry = await products.changeStock(id, 4, 'IN');
      await history.loadHistory();
      expect(products.findById(id)!.stock, 7);

      expect(await products.undoMovement(sale), isTrue);
      history.remove(sale);
      expect(products.findById(id)!.stock, 9);
      expect(history.history.map((h) => h.id), isNot(contains(sale)));

      expect(await products.undoMovement(entry), isTrue);
      expect(products.findById(id)!.stock, 5);
      await expectLater(products.undoMovement(entry), throwsStateError);
      expect(await db.query('stock_history'), hasLength(1));
    });

    test('stok eksiye düşecekse hiçbir şey değişmez', () async {
      final id = await products.addProduct(make('Kalem', stock: 0));
      final entry = await products.changeStock(id, 5, 'IN');
      await products.changeStock(id, 3, 'OUT');
      expect(await products.undoMovement(entry), isFalse);
      expect((await repository.product(id))!.stock, 2);
      expect(await db.query('stock_history'), hasLength(2));
    });

    test('başka hesabın hareketine dokunmaz', () async {
      final id = await products.addProduct(make('Kalem'));
      final sale = await products.changeStock(id, 2, 'OUT');
      account = 'u2';
      await expectLater(products.undoMovement(sale), throwsStateError);
      account = 'u1';
      expect((await repository.product(id))!.stock, 3);
    });

    testWidgets('geçmişten sorarak geri alınır', (tester) async {
      final moves = _History([
        StockHistory(
          id: 9,
          productId: 1,
          type: 'OUT',
          amount: 2,
          date: '2026-01-02T10:00:00',
          note: 'fuar',
        ),
      ]);
      final list = _Products([make('Kalem', id: 1)])..enough = false;
      await show(
        tester,
        const StockHistoryScreen(),
        products: list,
        history: moves,
      );
      Future<void> undo() async {
        await tester.tap(find.text('Kalem'));
        await tester.pumpAndSettle();
        expect(find.textContaining('fuar', findRichText: true), findsWidgets);
        await tester.tap(find.text(appTr['undo_movement']!));
        await tester.pumpAndSettle();
        await tester.tap(find.text(appTr['undo']!));
        await tester.pumpAndSettle();
      }

      await undo();
      expect(find.text(appTr['undo_not_enough_stock']!), findsOneWidget);
      expect(moves.list, hasLength(1));

      list.enough = true;
      await undo();
      expect(list.undone, [9]);
      expect(find.text('Kalem'), findsNothing);
    });
  });

  group("Excel'den ekleme", () {
    test('dışa aktarılan dosya başka hesaba eksiksiz eklenir', () async {
      for (final lang in ['tr', 'en']) {
        await repository.clear();
        await repository.importProducts([
          ImportItem(
            make('Şişe', stock: 1250, min: 7, barcode: '0869'),
            category: 'Mutfak',
            brand: 'İnci',
          ),
          ImportItem(make('Kalem', stock: 0)),
        ]);
        final l10n = AppLocalizations(Locale(lang));
        final path = await ExportService.exportToExcel('u1', l10n);
        final bytes = File(path).readAsBytesSync();

        // Aynı hesapta hepsi zaten kayıtlıdır.
        final again = ImportPlan.read(bytes, await repository.products());
        expect(again.items, isEmpty);
        expect(again.skipped, hasLength(2));

        final plan = ImportPlan.read(bytes, const []);
        expect(plan.invalid, isEmpty);
        await repository.clear();
        await repository.importProducts(plan.items);
        final fresh = {for (final p in await repository.products()) p.name: p};
        final bottle = fresh['Şişe']!;
        expect(
          [bottle.stock, bottle.minStock, bottle.barcode, bottle.salePrice],
          [1250, 7, '0869', 2.0],
        );
        final category = (await repository.categories()).single;
        expect([category.id, category.name], [bottle.categoryId, 'Mutfak']);
        expect((await repository.brands()).single.id, bottle.brandId);
        expect(fresh['Kalem']!.categoryId, 0);
        // Açılış hareketi yalnızca stoğu olan ürüne yazılır.
        final moves = await repository.movements();
        expect(moves.single.amount, 1250);
        expect(moves.single.productId, bottle.id);
      }
    });

    test('örnek dosya olduğu gibi okunur', () async {
      final path =
          await ExportService.importTemplate(AppLocalizations(const Locale('tr')));
      final plan = ImportPlan.read(File(path).readAsBytesSync(), const []);
      expect(plan.items.single.product.stock, 24);
      expect(plan.items.single.product.minStock, 5);
    });

    test('başka programın dosyası, serbest başlıklar ve hatalı satırlar', () {
      final bytes = _foreignXlsx(
        [
          _row(1, ['Depo listesi']),
          '<row r="3"><c r="A3" t="s"><v>0</v></c>'
              '<c r="B3" t="s"><v>1</v></c><c r="D3" t="s"><v>2</v></c></row>',
          _row(4, ['Defter', 8690000000001, 'x', '₺1.249,50']),
          _row(5, ['Silgi', null, null, 1.249]),
          _row(6, ['defter', 8690000000001]),
          _row(7, [null, 555]),
          _row(8, ['Cetvel', null, null, 'sorunuz']),
          _row(9, [null, null, 'yalnız ilgisiz sütun']),
          _row(10, ['KALEM', 777]),
        ].join(),
        shared: '<si><r><t>ÜRÜN </t></r><r><t>ADI *</t></r>'
            '<rPh><t>okunuş</t></rPh></si>'
            '<si><t>Barkod No</t></si><si><t>Satış Fiyatı (₺)</t></si>',
      );
      final plan = ImportPlan.read(bytes, [make('Kalem')]);
      expect(
        [
          for (final i in plan.items)
            (i.product.name, i.product.barcode, i.product.salePrice),
        ],
        [('Defter', '8690000000001', 1249.5), ('Silgi', null, 1.249)],
      );
      expect(
        [for (final i in plan.invalid) (i.row, i.reasonKey)],
        [(7, 'import_row_no_name'), (8, 'import_row_bad_price')],
      );
      expect(
        [for (final i in plan.skipped) (i.row, i.reasonKey)],
        [(6, 'import_row_repeated'), (10, 'import_row_exists')],
      );
    });

    test('stok tam sayı ve eksi olmayan sayı olmalıdır', () {
      final plan = ImportPlan.read(
        _foreignXlsx(
          [
            _row(1, ['Ad', 'Stok', 'Eşik']),
            _row(2, ['A', 2.5]),
            _row(3, ['B', -1]),
            _row(4, ['C', 3, 'çok']),
            _row(5, ['D', '1.250', 4]),
          ].join(),
        ),
        const [],
      );
      expect(plan.invalid.map((i) => i.name), ['A', 'B', 'C']);
      expect(plan.items.single.product.stock, 1250);
    });

    test('uygun olmayan dosyalar nedeniyle birlikte reddedilir', () {
      void rejects(List<int> bytes, String key) => expect(
            () => ImportPlan.read(bytes, const []),
            throwsA(
              isA<FormatException>().having((e) => e.message, 'message', key),
            ),
          );
      rejects(utf8.encode('ad;stok\nKalem;5'), 'import_not_xlsx');
      rejects(const [], 'import_not_xlsx');
      rejects(ZipEncoder().encode(Archive())!, 'import_not_xlsx');
      rejects(_foreignXlsx(_row(1, ['Kalem', 5])), 'import_no_header');
      rejects(_foreignXlsx(_row(1, ['Ürün adı'])), 'import_empty');
      for (final key in [
        'import_not_xlsx',
        'import_no_header',
        'import_empty',
        'import_too_many',
      ]) {
        expect(appTr, contains(key));
      }
    });

    test('5.000 ürün kısa sürede ve tek işlemde eklenir', () async {
      final rows = StringBuffer(_row(1, ['Ürün adı', 'Stok', 'Kategori']));
      for (var i = 0; i < ImportPlan.maxRows; i++) {
        rows.write(_row(i + 2, ['Ürün $i', 1, 'K${i % 20}']));
      }
      final watch = Stopwatch()..start();
      final plan = ImportPlan.read(_foreignXlsx('$rows'), const []);
      await db.execute(
        'CREATE TRIGGER broken BEFORE INSERT ON stock_history '
        "BEGIN SELECT RAISE(ABORT, 'disk'); END",
      );
      await expectLater(
        repository.importProducts(plan.items),
        throwsException,
      );
      expect(await repository.products(), isEmpty);
      expect(await repository.categories(), isEmpty);
      await db.execute('DROP TRIGGER broken');
      await repository.importProducts(plan.items);
      expect(await repository.products(), hasLength(5000));
      expect(await repository.categories(), hasLength(20));
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    });

    testWidgets('önizleme onaylanınca ekler', (tester) async {
      final list = _Products([]);
      await show(
        tester,
        ProductImportScreen(
          plan: ImportPlan(
            [ImportItem(make('Defter'), category: 'Kırtasiye')],
            const [ImportIssue(3, 'Kalem', 'import_row_exists')],
            const [ImportIssue(4, null, 'import_row_no_name')],
          ),
        ),
        products: list,
      );
      expect(find.text('Defter'), findsOneWidget);
      expect(find.text(appTr['import_row_exists']!), findsOneWidget);
      expect(find.text('4. satır'), findsOneWidget);
      expect(list.imported, isNull);
      await tester.tap(find.text('1 ürünü ekle'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(list.imported, hasLength(1));
      expect(find.text('1 ürün eklendi'), findsOneWidget);
      expect(find.text('aç'), findsOneWidget);
    });

    testWidgets('dosya seçmeden önce sütunlar açıklanır', (tester) async {
      await show(tester, const ProductImportScreen());
      expect(find.text(appTr['import_template']!), findsOneWidget);
      expect(find.textContaining('Düşük Stok Eşiği'), findsOneWidget);
    });
  });

  group('günlük hatırlatma', () {
    late SettingsProvider settings;
    late _Reminder phone;
    late ReminderProvider reminder;
    late AuthProvider session;
    late MockFirebaseAuth login;

    setUp(() async {
      login = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1'));
      session = AuthProvider(auth: login);
      await pumpEventQueue();
      settings = SettingsProvider();
      phone = _Reminder();
      reminder = ReminderProvider(
        auth: session,
        products: products,
        settings: settings,
        reminder: phone,
      );
    });
    tearDown(() => reminder.dispose());

    Future<List<String>> log() async {
      await reminder.idle;
      final result = [...phone.log];
      phone.log.clear();
      return result;
    }

    test('kayıtlar ve ayarlar değiştikçe güncel kalır', () async {
      await settings.loadSettings();
      expect(await log(), ['iptal']);

      phone.allowed = false;
      expect(await reminder.enable(), isFalse);
      expect(settings.reminderEnabled, isFalse);
      phone.allowed = true;
      expect(await reminder.enable(), isTrue);
      // Ürünler okunmadan önceki bildirime dokunulmaz.
      expect(await log(), isEmpty);

      final id = await products.addProduct(make('Kalem', stock: 3));
      expect(await log(), ['540|Stoğu azalan ürün: 1|Kalem']);
      for (final (i, name) in ['Ayraç', 'Bant', 'Cetvel'].indexed) {
        await products.addProduct(make(name, stock: 4 + i));
      }
      expect(
        (await log()).last,
        '540|Stoğu azalan ürün: 4|Kalem, Ayraç, Bant ve 1 ürün daha',
      );
      // Metni değiştirmeyen değişiklik yeniden kurdurmaz.
      await products.addProduct(make('Silgi', stock: 900));
      expect(await log(), isEmpty);
      await settings.setReminderMinutes(1110);
      expect((await log()).single, startsWith('1110|'));

      await settings.setLowStockThreshold(0);
      expect(await log(), ['iptal']);
      await products.updateProduct(products.findById(id)!..minStock = 3);
      expect(await log(), ['1110|Stoğu azalan ürün: 1|Kalem']);
      await settings.setReminderEnabled(false);
      expect(await log(), ['iptal']);
    });

    test('oturum kapanınca gösterilmez, hata sonra yeniden denenir', () async {
      SharedPreferences.setMockInitialValues({'reminder_enabled': true});
      phone.fails = true;
      await products.addProduct(make('Kalem', stock: 3));
      await settings.loadSettings();
      expect(await log(), isEmpty);
      phone.fails = false;
      await settings.setNotificationsEnabled(false);
      expect(await log(), hasLength(1));
      await login.signOut();
      await pumpEventQueue();
      expect(await log(), ['iptal']);
    });

    test('sıradaki saat bugün geçtiyse yarındır', () {
      final now = DateTime(2026, 12, 31, 9);
      expect(StockReminder.next(541, now), DateTime(2026, 12, 31, 9, 1));
      expect(StockReminder.next(540, now), DateTime(2027, 1, 1, 9));
    });
  });

  testWidgets('profilde ad değiştirilir, bağlantı yoksa söylenir', (
    tester,
  ) async {
    final user = _RenamedUser();
    await show(
      tester,
      const ProfileScreen(),
      auth: AuthProvider(auth: _RenamedAuth(user)),
    );
    Future<void> rename(String name) async {
      await tester.tap(find.text(appTr['full_name']!));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), name);
      await tester.tap(find.text(appTr['save']!));
      await tester.pumpAndSettle();
    }

    await rename('Ada Yılmaz');
    expect(find.text('Ada Yılmaz'), findsWidgets);
    expect(find.text(appTr['name_changed']!), findsOneWidget);
    user.offline = true;
    await rename('Ece');
    expect(find.text(appTr['name_change_failed']!), findsOneWidget);
    expect(user.displayName, 'Ada Yılmaz');
  });

  test('bildirim simgesi ve alıcıları Android projesinde durur', () {
    const res = 'android/app/src/main';
    expect(File('$res/res/drawable/ic_stat_stock.xml').existsSync(), isTrue);
    expect(
      File('$res/res/raw/keep.xml').readAsStringSync(),
      contains('@drawable/ic_stat_stock'),
    );
    final manifest =
        File(p.join(res, 'AndroidManifest.xml')).readAsStringSync();
    expect(manifest, contains('RECEIVE_BOOT_COMPLETED'));
    expect(manifest, contains('ScheduledNotificationBootReceiver'));
  });
}
